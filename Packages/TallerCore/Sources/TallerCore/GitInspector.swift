import Foundation

/// Rama actual y cambios sin confirmar (respecto a HEAD) de un repositorio.
public struct GitInfo: Equatable, Sendable {
    public let branch: String
    public let files: Int
    public let added: Int
    public let deleted: Int
    /// Commits por subir y por bajar respecto a la rama remota; `nil` sin rama remota.
    public let ahead: Int?
    public let behind: Int?
    /// La carpeta es un worktree enlazado (`git worktree add`), no el repo principal.
    public let isLinkedWorktree: Bool

    public init(branch: String, files: Int, added: Int, deleted: Int,
                ahead: Int? = nil, behind: Int? = nil, isLinkedWorktree: Bool = false) {
        self.branch = branch
        self.files = files
        self.added = added
        self.deleted = deleted
        self.ahead = ahead
        self.behind = behind
        self.isLinkedWorktree = isLinkedWorktree
    }
}

/// Resultado de inspeccionar una carpeta con git.
public enum GitInspection: Equatable, Sendable {
    case repo(GitInfo)
    /// git dice que la carpeta no es un repositorio.
    case notRepo
    /// git excedió el tiempo o falló a medias: no se sabe nada nuevo.
    case unavailable

    /// Qué `GitInfo` mostrar tras este resultado: si no hay dato nuevo, se conserva el anterior.
    public func applied(to previous: GitInfo?) -> GitInfo? {
        switch self {
        case .repo(let info): info
        case .notRepo: nil
        case .unavailable: previous
        }
    }
}

public enum GitInspector {
    /// Tiempo máximo por invocación de git.
    static let timeout: TimeInterval = 3

    /// Interpreta la salida de `git diff --shortstat` (en inglés, `LC_ALL=C`).
    public static func parseShortstat(_ s: String) -> (files: Int, added: Int, deleted: Int) {
        func number(before keyword: String) -> Int {
            // Busca "<n> <keyword>" y devuelve n.
            guard let range = s.range(of: keyword) else { return 0 }
            let prefix = s[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let digits = prefix.reversed().prefix(while: { $0.isNumber })
            return Int(String(digits.reversed())) ?? 0
        }
        return (number(before: "file"), number(before: "insertion"), number(before: "deletion"))
    }

    /// Interpreta `git rev-list --left-right --count @{upstream}...HEAD`: "por bajar<tab>por subir".
    public static func parseAheadBehind(_ s: String) -> (ahead: Int, behind: Int)? {
        let parts = s.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return (parts[1], parts[0])
    }

    /// Interpreta `git rev-parse --git-dir --git-common-dir`: dos rutas distintas indican un
    /// worktree enlazado. Las relativas se resuelven respecto a la carpeta del repo.
    public static func isLinkedWorktree(revParseOutput s: String, in path: String) -> Bool {
        let lines = s.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count == 2 else { return false }
        func absolute(_ p: String) -> String {
            let url = p.hasPrefix("/") ? URL(fileURLWithPath: p) : URL(fileURLWithPath: path).appendingPathComponent(p)
            return url.standardizedFileURL.resolvingSymlinksInPath().path
        }
        return absolute(lines[0]) != absolute(lines[1])
    }

    /// Rama y contadores del repo en `url`, distinguiendo "no es repo" de "no se pudo saber"
    /// (tiempo excedido). Ejecuta git fuera del pool cooperativo.
    public static func check(at url: URL) async -> GitInspection {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: inspectSync(at: url))
            }
        }
    }

    /// Como `check(at:)`, pero `nil` tanto si no es un repo como si git falla o excede el tiempo.
    public static func inspect(at url: URL) async -> GitInfo? {
        if case .repo(let info) = await check(at: url) { return info }
        return nil
    }

    // MARK: - Implementación

    enum GitResult {
        case ok(String)
        case failed      // código de salida != 0
        case timedOut    // se excedió el tiempo
    }

    private static func inspectSync(at url: URL) -> GitInspection {
        let path = url.path
        var branch: String
        var hasCommits = true

        switch runGit(["-C", path, "rev-parse", "--abbrev-ref", "HEAD"]) {
        case .timedOut:
            return .unavailable
        case .ok(let out):
            branch = out
        case .failed:
            // Repo sin commits (o no repo): symbolic-ref distingue ambos casos.
            switch runGit(["-C", path, "symbolic-ref", "--short", "HEAD"]) {
            case .ok(let out) where !out.isEmpty:
                branch = out
                hasCommits = false
            case .timedOut:
                return .unavailable
            default:
                return .notRepo
            }
        }

        if branch == "HEAD" {
            switch runGit(["-C", path, "rev-parse", "--short", "HEAD"]) {
            case .ok(let sha) where !sha.isEmpty: branch = sha
            case .timedOut: return .unavailable
            default: break
            }
        }

        var linked = false
        if case .ok(let out) = runGit(["-C", path, "rev-parse", "--git-dir", "--git-common-dir"]) {
            linked = isLinkedWorktree(revParseOutput: out, in: path)
        }

        guard hasCommits else {
            return .repo(GitInfo(branch: branch, files: 0, added: 0, deleted: 0, isLinkedWorktree: linked))
        }

        // Sin rama remota git falla: se queda en `nil` y no se muestra nada.
        var counts: (ahead: Int, behind: Int)?
        if case .ok(let out) = runGit(["-C", path, "rev-list", "--left-right", "--count", "@{upstream}...HEAD"]) {
            counts = parseAheadBehind(out)
        }

        switch runGit(["-C", path, "diff", "--shortstat", "HEAD"]) {
        case .ok(let out):
            let stat = parseShortstat(out)
            return .repo(GitInfo(branch: branch, files: stat.files, added: stat.added, deleted: stat.deleted,
                                 ahead: counts?.ahead, behind: counts?.behind, isLinkedWorktree: linked))
        case .failed, .timedOut:
            // Es un repo (HEAD resolvió) pero el diff no salió: no hay dato nuevo.
            return .unavailable
        }
    }

    private final class TimeoutFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func fire() { lock.lock(); fired = true; lock.unlock() }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return fired }
    }

    /// Entorno para git: sin las variables que redirigen el repo y con salida estable.
    static func makeEnvironment(from base: [String: String]) -> [String: String] {
        var env = base
        for key in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_CEILING_DIRECTORIES"] {
            env.removeValue(forKey: key)
        }
        env["GIT_OPTIONAL_LOCKS"] = "0"
        env["LC_ALL"] = "C"
        return env
    }

    private static func runGit(_ arguments: [String], timeout: TimeInterval = GitInspector.timeout) -> GitResult {
        runGitCapturing(arguments, timeout: timeout).result
    }

    /// Ejecuta git y devuelve también su stderr (para explicar un fallo).
    static func runGitCapturing(_ arguments: [String], timeout: TimeInterval) -> (result: GitResult, stderr: String) {
        let (result, stderr) = runGitData(arguments, timeout: timeout)
        switch result {
        case .ok(let data):
            return (.ok(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), stderr)
        case .failed: return (.failed, stderr)
        case .timedOut: return (.timedOut, stderr)
        }
    }

    enum GitDataResult {
        case ok(Data)
        case failed
        case timedOut
    }

    /// Ejecuta git y devuelve su salida tal cual (sin recortar: hace falta para `-z`).
    static func runGitData(_ arguments: [String], timeout: TimeInterval) -> (result: GitDataResult, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.environment = makeEnvironment(from: ProcessInfo.processInfo.environment)
        let pipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = pipe
        process.standardError = errorPipe
        process.standardInput = FileHandle.nullDevice

        do { try process.run() } catch { return (.failed, error.localizedDescription) }

        // stderr en paralelo: si se llenara su tubería, git se quedaría bloqueado.
        let errorData = ErrorBuffer()
        let errorDone = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            errorData.set(errorPipe.fileHandleForReading.readDataToEndOfFile())
            errorDone.signal()
        }

        let flag = TimeoutFlag()
        let killer = DispatchWorkItem {
            flag.fire()
            if process.isRunning {
                process.terminate()
                // Si git ignora SIGTERM, SIGKILL medio segundo después.
                let pid = process.processIdentifier
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                    if process.isRunning { kill(pid, SIGKILL) }
                }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

        // Leer hasta EOF antes de esperar: evita bloqueos por el buffer de la tubería.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        errorDone.wait()
        let stderr = String(decoding: errorData.value, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)

        if flag.value { return (.timedOut, stderr) }
        guard process.terminationStatus == 0 else { return (.failed, stderr) }
        return (.ok(data), stderr)
    }

    private final class ErrorBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ d: Data) { lock.lock(); data = d; lock.unlock() }
        var value: Data { lock.lock(); defer { lock.unlock() }; return data }
    }
}
