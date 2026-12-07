import Foundation

/// Tokens usados hoy en Claude Code, en total y por proyecto.
public struct DailyUsage: Equatable, Sendable {
    public var total = TokenUsage()
    /// Por proyecto: último componente del `cwd` de cada mensaje.
    public var byProject: [String: TokenUsage] = [:]

    public init() {}

    /// Tokens nuevos: entrada, salida y caché escrita. La caché leída se deja fuera porque se
    /// repite en cada petición y daría cifras enormes que no dicen cuánto se ha trabajado.
    public var fresh: Int { Self.fresh(total) }

    static func fresh(_ u: TokenUsage) -> Int { u.input + u.output + u.cacheCreation }

    /// Los `count` proyectos con más tokens nuevos, de mayor a menor (empate: por nombre).
    public func topProjects(_ count: Int) -> [(name: String, usage: TokenUsage)] {
        byProject
            .map { (name: $0.key, usage: $0.value) }
            .sorted { Self.fresh($0.usage) != Self.fresh($1.usage) ? Self.fresh($0.usage) > Self.fresh($1.usage) : $0.name < $1.name }
            .prefix(max(0, count))
            .map { $0 }
    }
}

/// Recorre los transcripts de Claude Code (`~/.claude/projects/**/*.jsonl`) y suma el `usage` de
/// los mensajes del asistente de hoy, una vez por `message.id`, subagentes incluidos. Solo lee
/// los ficheros modificados hoy y, de cada uno, solo lo añadido desde la última vez. Nunca escribe.
public struct DailyUsageScanner: Sendable {
    public let root: URL
    private var day: Date?
    private var offsets: [String: UInt64] = [:]
    /// Bytes de una línea aún sin terminar al final de cada fichero.
    private var pending: [String: Data] = [:]
    private var messages: [String: (project: String, usage: TokenUsage)] = [:]

    public static var defaultRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects", isDirectory: true)
    }

    public init(root: URL = DailyUsageScanner.defaultRoot) {
        self.root = root
    }

    public mutating func update(now: Date = Date(), calendar: Calendar = .current) -> DailyUsage {
        let start = calendar.startOfDay(for: now)
        if day != start {
            self = DailyUsageScanner(root: root)
            day = start
        }
        for url in Self.files(in: root, modifiedSince: start) {
            read(url, since: start)
        }
        var usage = DailyUsage()
        for (_, message) in messages {
            usage.total = usage.total + message.usage
            usage.byProject[message.project] = (usage.byProject[message.project] ?? TokenUsage()) + message.usage
        }
        return usage
    }

    private static func files(in root: URL, modifiedSince start: Date) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        var result: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified >= start else { continue }
            result.append(url)
        }
        return result
    }

    private mutating func read(_ url: URL, since start: Date) {
        let path = url.path
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        var offset = offsets[path] ?? 0
        if size < offset {
            // Reescrito: se relee entero; los ids ya vistos no suman dos veces.
            offset = 0
            pending[path] = nil
        }
        guard size > offset else { return }
        try? handle.seek(toOffset: offset)
        let chunk = (try? handle.read(upToCount: Int(size - offset))) ?? Data()
        offsets[path] = offset + UInt64(chunk.count)

        let data = (pending[path] ?? Data()) + chunk
        guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else {
            pending[path] = data
            return
        }
        pending[path] = Data(data[data.index(after: lastNewline)...])
        for line in data[..<lastNewline].split(separator: UInt8(ascii: "\n")) {
            guard let (id, message) = Self.parse(Data(line), since: start) else { continue }
            messages[id] = message
        }
    }

    private static let usageMarker = Data(#""usage""#.utf8)

    static func parse(_ line: Data, since start: Date) -> (String, (project: String, usage: TokenUsage))? {
        // Filtro barato: la mayoría de líneas no son mensajes con `usage`.
        guard line.range(of: usageMarker) != nil,
              let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              json["type"] as? String == "assistant",
              let timestamp = (json["timestamp"] as? String).flatMap(date(from:)), timestamp >= start,
              let message = json["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any] else { return nil }
        let id = message["id"] as? String ?? json["uuid"] as? String ?? UUID().uuidString
        let cwd = json["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Sin carpeta" : (cwd as NSString).lastPathComponent
        func int(_ key: String) -> Int { (usage[key] as? NSNumber)?.intValue ?? 0 }
        return (id, (project, TokenUsage(
            input: int("input_tokens"), output: int("output_tokens"),
            cacheRead: int("cache_read_input_tokens"), cacheCreation: int("cache_creation_input_tokens")
        )))
    }

    /// ISO 8601 con o sin fracciones de segundo.
    static func date(from text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}
