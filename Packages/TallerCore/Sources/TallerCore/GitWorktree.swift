import Foundation

/// Crear y quitar worktrees de git para tener varias sesiones de Claude Code sobre el mismo
/// repo sin que se pisen. Cada worktree va en una carpeta hermana del repo:
/// `~/Desarrollo/ACME2` + rama `feat/login` → `~/Desarrollo/ACME2-feat-login`.
public enum GitWorktree {
    public enum Failure: Error, Equatable, Sendable {
        case emptyBranch
        case invalidBranch(String)
        case destinationExists(String)
        case git(String)
        case timedOut

        public var message: String {
            switch self {
            case .emptyBranch: "Escribe el nombre de la rama."
            case .invalidBranch(let name): "«\(name)» no es un nombre de rama válido."
            case .destinationExists(let path): "Ya existe la carpeta \(path)."
            case .git(let detail): detail.isEmpty ? "git ha fallado." : detail
            case .timedOut: "git ha tardado demasiado."
            }
        }
    }

    /// Tiempo máximo de `worktree add` (en un repo grande, el checkout tarda).
    static let timeout: TimeInterval = 120

    /// Parte de la carpeta que sale de la rama: letras, números, `.`, `_` y `-`; lo demás, `-`.
    public static func slug(_ branch: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        var result = ""
        for scalar in branch.unicodeScalars {
            let c = allowed.contains(scalar) && scalar.isASCII ? Character(scalar) : "-"
            if c == "-" && result.hasSuffix("-") { continue }
            result.append(c)
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
    }

    /// Carpeta del worktree: hermana del repo, `<repo>-<slug de la rama>`.
    public static func path(forRepo repoPath: String, branch: String) -> String {
        let repo = URL(fileURLWithPath: repoPath).standardizedFileURL
        let name = repo.lastPathComponent + "-" + slug(branch)
        return repo.deletingLastPathComponent().appendingPathComponent(name).path
    }

    /// Crea el worktree y devuelve su carpeta. La rama, si no existe en local, sale de la del
    /// remoto con ese nombre (y la sigue) o, si tampoco está ahí, se crea desde HEAD.
    public static func create(repoPath: String, branch rawBranch: String) async -> Result<String, Failure> {
        await background { createSync(repoPath: repoPath, branch: rawBranch) }
    }

    /// Motivo por el que git se negará a quitar un worktree con estos cambios (los de
    /// `GitChanges.list`, que sí cuenta los ficheros sin seguimiento), o `nil` si no hay ninguno.
    /// Sirve para avisar antes de intentarlo; quien decide de verdad es `remove(path:)`.
    public static func removalBlocker(_ files: [ChangedFile]) -> String? {
        guard !files.isEmpty else { return nil }
        let untracked = files.filter { $0.kind == .untracked }.count
        let what: String
        if untracked == files.count {
            what = untracked == 1
                ? "1 fichero nuevo sin seguimiento (sin `git add`)"
                : "\(untracked) ficheros nuevos sin seguimiento (sin `git add`)"
        } else {
            let total = files.count == 1 ? "1 fichero" : "\(files.count) ficheros"
            let new = untracked == 0 ? "" : untracked == 1
                ? ", 1 de ellos nuevo sin seguimiento"
                : ", \(untracked) de ellos nuevos sin seguimiento"
            what = total + " con cambios sin commitear" + new
        }
        return "El worktree tiene \(what). Haz commit o descártalos antes de eliminarlo."
    }

    /// Quita el worktree de `path`. Falla si tiene cambios sin confirmar o ficheros sin
    /// seguimiento (git lo impide; los ignorados no cuentan y se borran con la carpeta). La rama
    /// se queda. Funciona aunque haya procesos con la carpeta como directorio de trabajo.
    public static func remove(path: String) async -> Result<Void, Failure> {
        await background {
            let (result, stderr) = GitInspector.runGitCapturing(["-C", path, "worktree", "remove", path], timeout: 30)
            switch result {
            case .ok: return .success(())
            case .timedOut: return .failure(.timedOut)
            case .failed: return .failure(.git(stderr))
            }
        }
    }

    static func createSync(repoPath: String, branch rawBranch: String) -> Result<String, Failure> {
        let branch = rawBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !branch.isEmpty else { return .failure(.emptyBranch) }
        guard case .ok = GitInspector.runGitCapturing(["check-ref-format", "--branch", branch], timeout: 5).result,
              !slug(branch).isEmpty else {
            return .failure(.invalidBranch(branch))
        }
        let destination = path(forRepo: repoPath, branch: branch)
        guard !FileManager.default.fileExists(atPath: destination) else {
            return .failure(.destinationExists(destination))
        }
        let arguments: [String]
        if refExists("refs/heads/\(branch)", in: repoPath) {
            arguments = ["-C", repoPath, "worktree", "add", destination, branch]
        } else if let remote = remoteHaving(branch: branch, in: repoPath) {
            // Solo existe en el remoto: rama local que parte de la remota y la sigue.
            arguments = ["-C", repoPath, "worktree", "add", "--track", "-b", branch, destination, "\(remote)/\(branch)"]
        } else {
            arguments = ["-C", repoPath, "worktree", "add", "-b", branch, destination]
        }
        let (result, stderr) = GitInspector.runGitCapturing(arguments, timeout: timeout)
        switch result {
        case .ok: return .success(destination)
        case .timedOut: return .failure(.timedOut)
        case .failed: return .failure(.git(stderr))
        }
    }

    private static func refExists(_ ref: String, in repoPath: String) -> Bool {
        if case .ok = GitInspector.runGitCapturing(
            ["-C", repoPath, "rev-parse", "--verify", "--quiet", ref], timeout: 5
        ).result {
            return true
        }
        return false
    }

    /// Remoto cuya rama de seguimiento `refs/remotes/<remoto>/<rama>` hay que usar para una rama
    /// sin copia local: el único que la tiene o, si son varios, `origin`. `nil` si no la tiene
    /// ninguno o si hay varios y ninguno es `origin` (no se adivina). Solo mira las refs que ya
    /// están en el repo: no hace `fetch`.
    static func remoteHaving(branch: String, in repoPath: String) -> String? {
        guard case .ok(let output) = GitInspector.runGitCapturing(["-C", repoPath, "remote"], timeout: 5).result else {
            return nil
        }
        let remotes = output.split(separator: "\n").map(String.init)
            .filter { !$0.isEmpty && refExists("refs/remotes/\($0)/\(branch)", in: repoPath) }
        if remotes.count == 1 { return remotes[0] }
        return remotes.contains("origin") ? "origin" : nil
    }

    private static func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: work())
            }
        }
    }
}
