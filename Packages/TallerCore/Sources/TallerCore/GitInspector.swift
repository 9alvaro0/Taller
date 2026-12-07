import Foundation

/// Rama actual y cambios sin confirmar (respecto a HEAD) de un repositorio.
public struct GitInfo: Equatable, Sendable {
    public let branch: String
    public let files: Int
    public let added: Int
    public let deleted: Int

    public init(branch: String, files: Int, added: Int, deleted: Int) {
        self.branch = branch
        self.files = files
        self.added = added
        self.deleted = deleted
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

    /// Devuelve la rama y los contadores del repo en `url`, o `nil` si no es un repo
    /// (o git falla / excede el tiempo). Ejecuta git fuera del pool cooperativo.
    public static func inspect(at url: URL) async -> GitInfo? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: inspectSync(at: url))
            }
        }
    }

    // MARK: - Implementación

    private enum GitResult {
        case ok(String)
        case failed      // código de salida != 0
        case timedOut    // se excedió el tiempo
    }

    private static func inspectSync(at url: URL) -> GitInfo? {
        let path = url.path
        var branch: String
        var hasCommits = true

        switch runGit(["-C", path, "rev-parse", "--abbrev-ref", "HEAD"]) {
        case .timedOut:
            return nil
        case .ok(let out):
            branch = out
        case .failed:
            // Repo sin commits (o no repo): symbolic-ref distingue ambos casos.
            switch runGit(["-C", path, "symbolic-ref", "--short", "HEAD"]) {
            case .ok(let out) where !out.isEmpty:
                branch = out
                hasCommits = false
            default:
                return nil
            }
        }

        if branch == "HEAD" {
            switch runGit(["-C", path, "rev-parse", "--short", "HEAD"]) {
            case .ok(let sha) where !sha.isEmpty: branch = sha
            case .timedOut: return nil
            default: break
            }
        }

        guard hasCommits else {
            return GitInfo(branch: branch, files: 0, added: 0, deleted: 0)
        }

        switch runGit(["-C", path, "diff", "--shortstat", "HEAD"]) {
        case .ok(let out):
            let stat = parseShortstat(out)
            return GitInfo(branch: branch, files: stat.files, added: stat.added, deleted: stat.deleted)
        case .failed, .timedOut:
            return nil
        }
    }

    private final class TimeoutFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func fire() { lock.lock(); fired = true; lock.unlock() }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return fired }
    }

    private static func runGit(_ arguments: [String]) -> GitResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["GIT_OPTIONAL_LOCKS"] = "0"
        env["LC_ALL"] = "C"
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do { try process.run() } catch { return .failed }

        let flag = TimeoutFlag()
        let killer = DispatchWorkItem {
            flag.fire()
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

        // Leer hasta EOF antes de esperar: evita bloqueos por el buffer de la tubería.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()

        if flag.value { return .timedOut }
        guard process.terminationStatus == 0 else { return .failed }
        return .ok(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
