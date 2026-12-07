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

    /// Crea el worktree (la rama si no existe, desde HEAD) y devuelve su carpeta.
    public static func create(repoPath: String, branch rawBranch: String) async -> Result<String, Failure> {
        await background { createSync(repoPath: repoPath, branch: rawBranch) }
    }

    /// Quita el worktree de `path`. Falla si tiene cambios sin confirmar (git lo impide). La
    /// rama se queda.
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
        let exists: Bool
        if case .ok = GitInspector.runGitCapturing(
            ["-C", repoPath, "rev-parse", "--verify", "--quiet", "refs/heads/\(branch)"], timeout: 5
        ).result {
            exists = true
        } else {
            exists = false
        }
        let arguments = exists
            ? ["-C", repoPath, "worktree", "add", destination, branch]
            : ["-C", repoPath, "worktree", "add", "-b", branch, destination]
        let (result, stderr) = GitInspector.runGitCapturing(arguments, timeout: timeout)
        switch result {
        case .ok: return .success(destination)
        case .timedOut: return .failure(.timedOut)
        case .failed: return .failure(.git(stderr))
        }
    }

    private static func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: work())
            }
        }
    }
}
