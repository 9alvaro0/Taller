import Foundation

/// Un fichero con cambios sin commitear respecto a `HEAD`.
public struct ChangedFile: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case modified, added, deleted, untracked, conflicted
    }

    /// Ruta relativa a la raíz del repo.
    public let path: String
    public let kind: Kind
    /// Líneas añadidas y quitadas; `nil` si git no las da (binario o sin seguimiento).
    public let added: Int?
    public let deleted: Int?
    public let isBinary: Bool

    public var id: String { path }

    public init(path: String, kind: Kind, added: Int? = nil, deleted: Int? = nil, isBinary: Bool = false) {
        self.path = path
        self.kind = kind
        self.added = added
        self.deleted = deleted
        self.isBinary = isBinary
    }
}

public struct DiffLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `@@ -1,2 +1,3 @@`
        case hunk
        case added, removed, context
        /// `\ No newline at end of file` y similares.
        case meta
    }

    public let kind: Kind
    /// Texto sin el prefijo de una columna (`+`, `-`, espacio).
    public let text: String
}

public struct FileDiff: Equatable, Sendable {
    public var lines: [DiffLine] = []
    public var isBinary = false
    /// Se cortó por llegar al máximo de líneas o de bytes.
    public var truncated = false
}

public enum ChangesResult: Equatable, Sendable {
    /// `root` es la raíz del repo: las rutas de los ficheros son relativas a ella (la sesión
    /// puede estar en una subcarpeta).
    case files(root: URL, [ChangedFile])
    case notRepo
    /// git falló o tardó demasiado: no se sabe nada nuevo.
    case unavailable
}

/// Lista de cambios sin commitear y diff por fichero, solo lectura (`GIT_OPTIONAL_LOCKS=0`, sin
/// renombres). Ejecuta git fuera del pool cooperativo y con tiempo máximo.
public enum GitChanges {
    static let timeout: TimeInterval = 5
    public static let maxLines = 3_000
    public static let maxBytes = 512 * 1024
    /// Caracteres por línea: una línea de un `.min.js` entera bloquearía la maquetación.
    public static let maxLineLength = 2_000

    /// Corta una línea a `maxLineLength` con `…`; dice si la cortó.
    static func clip(_ text: String) -> (String, Bool) {
        guard text.count > maxLineLength else { return (text, false) }
        return (String(text.prefix(maxLineLength - 1)) + "…", true)
    }

    // MARK: Interpretar la salida

    /// `git status --porcelain=v1 -z --no-renames`: "XY ruta\0" por fichero.
    static func parseStatus(_ data: Data) -> [(path: String, kind: ChangedFile.Kind)] {
        data.split(separator: 0).compactMap { entry in
            let text = String(decoding: entry, as: UTF8.self)
            guard text.count > 3 else { return nil }
            let x = text[text.startIndex]
            let y = text[text.index(after: text.startIndex)]
            let path = String(text.dropFirst(3))
            return (path, kind(x: x, y: y))
        }
    }

    private static func kind(x: Character, y: Character) -> ChangedFile.Kind {
        if x == "?" { return .untracked }
        if x == "U" || y == "U" || (x == "A" && y == "A") || (x == "D" && y == "D") { return .conflicted }
        if x == "D" || y == "D" { return .deleted }
        if x == "A" { return .added }
        return .modified
    }

    /// `git diff --numstat -z --no-renames`: "añadidas\tquitadas\truta\0"; `-\t-` si es binario.
    static func parseNumstat(_ data: Data) -> [String: (added: Int?, deleted: Int?, isBinary: Bool)] {
        var result: [String: (added: Int?, deleted: Int?, isBinary: Bool)] = [:]
        for entry in data.split(separator: 0) {
            let parts = String(decoding: entry, as: UTF8.self).split(separator: "\t", maxSplits: 2)
            guard parts.count == 3 else { continue }
            let binary = parts[0] == "-" && parts[1] == "-"
            result[String(parts[2])] = (Int(parts[0]), Int(parts[1]), binary)
        }
        return result
    }

    /// Diff unificado de un fichero, desde el primer `@@` (la cabecera se omite), hasta `maxLines`.
    static func parseDiff(_ text: String, maxLines: Int) -> FileDiff {
        var diff = FileDiff()
        var inHunks = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if !inHunks {
                if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
                    diff.isBinary = true
                    return diff
                }
                guard line.hasPrefix("@@") else { continue }
                inHunks = true
            }
            if diff.lines.count >= maxLines {
                diff.truncated = true
                break
            }
            let entry: (DiffLine.Kind, String)?
            if line.hasPrefix("@@") {
                entry = (.hunk, line)
            } else if line.hasPrefix("+") {
                entry = (.added, String(line.dropFirst()))
            } else if line.hasPrefix("-") {
                entry = (.removed, String(line.dropFirst()))
            } else if line.hasPrefix(" ") {
                entry = (.context, String(line.dropFirst()))
            } else if line.hasPrefix("\\") {
                entry = (.meta, line)
            } else {
                // Una línea vacía (final del texto) no es parte del diff.
                entry = nil
            }
            if let (kind, text) = entry {
                let (clipped, wasClipped) = clip(text)
                if wasClipped { diff.truncated = true }
                diff.lines.append(DiffLine(kind: kind, text: clipped))
            }
        }
        return diff
    }

    /// Un fichero sin historia (sin seguimiento, o repo sin commits): todo como añadido.
    static func newFileDiff(_ data: Data, maxLines: Int) -> FileDiff {
        var diff = FileDiff()
        if data.prefix(8_000).contains(0) {
            diff.isBinary = true
            return diff
        }
        var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last == "" { lines.removeLast() }
        if lines.count > maxLines {
            diff.truncated = true
            lines = Array(lines.prefix(maxLines))
        }
        diff.lines = lines.map { raw in
            let (text, clipped) = clip(String(raw))
            if clipped { diff.truncated = true }
            return DiffLine(kind: .added, text: text)
        }
        return diff
    }

    // MARK: Ejecutar git

    /// Cambios del repo que contiene `url` respecto a `HEAD` (o todo, si aún no hay commits).
    public static func list(at url: URL) async -> ChangesResult {
        await onUtilityQueue { listSync(at: url) }
    }

    /// Diff de un fichero de `list(at:)`, con la `root` que devolvió; `nil` si git falla o tarda.
    public static func diff(root: URL, file: ChangedFile) async -> FileDiff? {
        await onUtilityQueue { diffSync(root: root, file: file) }
    }

    private static func onUtilityQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: work()) }
        }
    }

    private static func git(_ path: String, _ args: [String]) -> GitInspector.GitDataResult {
        GitInspector.runGitData(["-C", path] + args, timeout: timeout).result
    }

    private static func hasHead(_ path: String) -> Bool? {
        switch git(path, ["rev-parse", "--verify", "--quiet", "HEAD"]) {
        case .ok: return true
        case .failed: return false
        case .timedOut: return nil
        }
    }

    private static func listSync(at url: URL) -> ChangesResult {
        // Desde la raíz: status da las rutas relativas a ella y así todo lo demás coincide.
        let path: String
        switch git(url.path, ["rev-parse", "--show-toplevel"]) {
        case .ok(let data):
            path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
            guard !path.isEmpty else { return .notRepo }
        case .failed: return .notRepo
        case .timedOut: return .unavailable
        }
        let status: Data
        switch git(path, ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames"]) {
        case .ok(let data): status = data
        case .failed: return .notRepo
        case .timedOut: return .unavailable
        }
        var counts: [String: (added: Int?, deleted: Int?, isBinary: Bool)] = [:]
        switch hasHead(path) {
        case true:
            switch git(path, ["diff", "--numstat", "-z", "--no-renames", "HEAD"]) {
            case .ok(let data): counts = parseNumstat(data)
            case .failed, .timedOut: return .unavailable
            }
        case false: break
        case nil: return .unavailable
        }
        let files = parseStatus(status).map { entry -> ChangedFile in
            let c = counts[entry.path]
            return ChangedFile(path: entry.path, kind: entry.kind, added: c?.added, deleted: c?.deleted,
                               isBinary: c?.isBinary ?? false)
        }
        return .files(root: URL(fileURLWithPath: path, isDirectory: true),
                      files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending })
    }

    private static func diffSync(root: URL, file: ChangedFile) -> FileDiff? {
        let path = root.path
        guard let head = hasHead(path) else { return nil }
        if file.kind == .untracked || !head {
            return readNewFile(root.appendingPathComponent(file.path))
        }
        // `:(top,literal)`: la ruta es desde la raíz y tal cual (`[slug]` no es un patrón).
        switch git(path, ["diff", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color", "HEAD", "--",
                          ":(top,literal)" + file.path]) {
        case .ok(let data):
            var diff = parseDiff(String(decoding: data.prefix(maxBytes), as: UTF8.self), maxLines: maxLines)
            if data.count > maxBytes { diff.truncated = true }
            return diff
        case .failed, .timedOut:
            return nil
        }
    }

    /// Contenido de un fichero sin historia. `lstat` primero y solo se leen ficheros normales: un
    /// enlace simbólico se enseña como lo guarda git (su destino, sin seguirlo: puede apuntar fuera
    /// del repo) y de un FIFO o un dispositivo no se lee nada (abrirlo podría no volver nunca).
    static func readNewFile(_ url: URL) -> FileDiff? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        switch info.st_mode & S_IFMT {
        case S_IFREG:
            break
        case S_IFLNK:
            return symlinkDiff(url)
        case S_IFDIR:
            return notice("Es una carpeta (otro repositorio git o un submódulo): no se muestra su contenido.")
        case S_IFIFO:
            return notice("Es una tubería con nombre (FIFO), no un fichero: no se lee.")
        case S_IFSOCK:
            return notice("Es un socket, no un fichero: no se lee.")
        case S_IFCHR, S_IFBLK:
            return notice("Es un dispositivo, no un fichero: no se lee.")
        default:
            return notice("No es un fichero normal: no se lee.")
        }
        // Entre el `lstat` y el `open` el fichero pudo cambiar: `O_NOFOLLOW` falla si ahora es un
        // enlace, `O_NONBLOCK` no espera a un FIFO sin escritor y `fstat` confirma lo que se abrió.
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var opened = stat()
        guard fstat(fd, &opened) == 0, opened.st_mode & S_IFMT == S_IFREG else { return nil }
        let data = (try? handle.read(upToCount: maxBytes + 1)) ?? Data()
        var diff = newFileDiff(data.prefix(maxBytes), maxLines: maxLines)
        if data.count > maxBytes { diff.truncated = true }
        return diff
    }

    /// Un enlace simbólico nuevo: git guarda como contenido la ruta de destino, sin salto de línea.
    private static func symlinkDiff(_ url: URL) -> FileDiff? {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return nil }
        let (text, clipped) = clip(target)
        return FileDiff(lines: [DiffLine(kind: .meta, text: "Enlace simbólico; su destino:"),
                                DiffLine(kind: .added, text: text)],
                        truncated: clipped)
    }

    private static func notice(_ text: String) -> FileDiff {
        FileDiff(lines: [DiffLine(kind: .meta, text: text)])
    }
}
