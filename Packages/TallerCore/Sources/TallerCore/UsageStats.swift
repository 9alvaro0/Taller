import Foundation

extension TokenUsage {
    /// Tokens nuevos: entrada, salida y caché escrita (lo mismo que «Hoy»). La caché leída va aparte.
    public var fresh: Int { input + output + cacheCreation }
}

/// Un mensaje del asistente en los transcripts, ya sin duplicados (uno por `message.id`).
public struct AssistantRecord: Equatable, Sendable, Codable {
    public var time: Date
    /// `sessionId`: la conversación. Los subagentes llevan el de la conversación que los lanzó.
    public var session: String
    /// `cwd` del mensaje; el proyecto es su último componente.
    public var folder: String
    public var model: String?
    public var usage: TokenUsage
    /// Herramientas pedidas en el mensaje, por id de `tool_use` (Claude Code escribe un bloque por
    /// línea con el mismo `message.id`, así que se van uniendo).
    public var tools: [String: String]
    public var sidechain: Bool
}

/// Un prompt del usuario: mensaje `type: "user"` que no es resultado de herramienta, ni metadato,
/// ni de un subagente, ni salida de una orden (`<command-name>…`).
public struct PromptRecord: Equatable, Sendable, Codable {
    public var time: Date
    public var session: String
    public var folder: String
}

/// Lo que hace falta para titular una conversación, como `ConversationHistory`.
public struct ConversationTitle: Equatable, Sendable, Codable {
    public var custom: String?
    public var ai: String?
    public var firstPrompt: String?
    var firstPromptTime: Date?

    public var title: String {
        SessionText.topic(title: custom ?? ai, lastPrompt: nil)
            ?? SessionText.topic(title: nil, lastPrompt: firstPrompt)
            ?? "Sin título"
    }
}

/// Todo lo leído de los transcripts, sin agregar.
public struct UsageData: Equatable, Sendable, Codable {
    public var messages: [String: AssistantRecord] = [:]
    /// Por `uuid` de la línea, para no contar dos veces un fichero que se relee.
    public var prompts: [String: PromptRecord] = [:]
    /// Por `sessionId`.
    public var titles: [String: ConversationTitle] = [:]
    /// Por `sessionId`: carpeta donde se abrió la conversación (el `cwd` de su primer mensaje).
    /// Claude Code puede hacer `cd` a una subcarpeta y cambiar el `cwd` de los mensajes
    /// siguientes; así esos tokens siguen contando para el proyecto y no para la subcarpeta.
    var origins: [String: SessionOrigin] = [:]

    struct SessionOrigin: Equatable, Sendable, Codable {
        var time: Date
        var folder: String
    }

    public init() {}

    static func project(_ folder: String) -> String {
        folder.isEmpty ? "Sin carpeta" : (folder as NSString).lastPathComponent
    }

    /// Carpeta de la conversación de `session`, o `fallback` si no se conoce.
    public func folder(of session: String, fallback: String) -> String {
        origins[session]?.folder ?? fallback
    }

    mutating func noteOrigin(session: String, time: Date, folder: String) {
        guard !folder.isEmpty, origins[session].map({ time < $0.time }) ?? true else { return }
        origins[session] = SessionOrigin(time: time, folder: folder)
    }
}

/// Recorre todos los transcripts de Claude Code (`~/.claude/projects/**/*.jsonl`) y guarda los
/// mensajes del asistente, los prompts y los títulos. Como `DailyUsageScanner`: solo lectura, a
/// trozos (`ChunkedLineReader`) y, de cada fichero, solo lo añadido desde la última vez. Nunca
/// escribe ni usa la red.
public struct UsageStatsScanner: Sendable {
    public let root: URL
    let chunkSize: Int
    var offsets: [String: UInt64] = [:]
    var seenSizes: [String: UInt64] = [:]
    /// Por fichero, su número de inodo: si cambia, el fichero se sustituyó por otro (aunque sea
    /// más grande) y se relee desde el principio en vez de seguir en un offset que ya no vale.
    var fileIDs: [String: UInt64] = [:]
    public internal(set) var data = UsageData()

    public init(root: URL = DailyUsageScanner.defaultRoot) {
        self.init(root: root, chunkSize: ChunkedLineReader.defaultChunkSize)
    }

    init(root: URL, chunkSize: Int) {
        self.root = root
        self.chunkSize = chunkSize
    }

    /// Lee lo nuevo de cada fichero. Devuelve `true` si algo ha cambiado (datos o hasta dónde se
    /// ha leído), es decir, si merece la pena volver a guardar la caché.
    @discardableResult
    public mutating func update() -> Bool {
        let before = (data, offsets, seenSizes, fileIDs)
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return false }
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard (try? url.resourceValues(forKeys: Set(keys)))?.isRegularFile == true else { continue }
            read(url)
        }
        return data != before.0 || offsets != before.1 || seenSizes != before.2 || fileIDs != before.3
    }

    private mutating func read(_ url: URL) {
        let path = url.path
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        var offset = offsets[path] ?? 0
        var seen = seenSizes[path] ?? 0
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let fileID = (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
        if size < seen || (fileID != nil && fileIDs[path] != nil && fileIDs[path] != fileID) {
            // Reescrito o sustituido: se relee entero; ids y uuids ya vistos no suman dos veces.
            offset = 0
            seen = 0
        }
        if let fileID { fileIDs[path] = fileID }
        guard size > seen else { return }
        let fallbackSession = url.deletingPathExtension().lastPathComponent
        let result = ChunkedLineReader.read(handle, from: offset, to: size, chunkSize: chunkSize,
                                            filter: Self.lineFilter) { line in
            guard let parsed = Self.parse(line, fallbackSession: fallbackSession) else { return }
            apply(parsed)
        }
        offsets[path] = result.lineEnd
        seenSizes[path] = result.scannedEnd
    }

    private mutating func apply(_ line: Line) {
        switch line {
        case .assistant(let id, var record):
            if let old = data.messages[id] {
                record.tools.merge(old.tools) { new, _ in new }
            }
            data.messages[id] = record
            if !record.sidechain { data.noteOrigin(session: record.session, time: record.time, folder: record.folder) }
        case .prompt(let uuid, let record, let text):
            data.prompts[uuid] = record
            data.noteOrigin(session: record.session, time: record.time, folder: record.folder)
            var title = data.titles[record.session] ?? ConversationTitle()
            if title.firstPromptTime.map({ record.time < $0 }) ?? true {
                title.firstPrompt = text
                title.firstPromptTime = record.time
            }
            data.titles[record.session] = title
        case .title(let session, let kind, let value):
            var title = data.titles[session] ?? ConversationTitle()
            switch kind {
            case .custom: title.custom = value
            case .ai: title.ai = value
            }
            data.titles[session] = title
        }
    }

    // MARK: Líneas

    enum TitleKind: Equatable { case custom, ai }

    enum Line: Equatable {
        case assistant(id: String, AssistantRecord)
        case prompt(uuid: String, PromptRecord, text: String)
        case title(session: String, TitleKind, String)
    }

    private static let usageMarker = Data(#""usage""#.utf8)
    private static let assistantMarker = Data(#""assistant""#.utf8)
    private static let userMarker = Data(#""type":"user""#.utf8)
    private static let toolResultMarker = Data(#""tool_result""#.utf8)
    private static let customTitleMarker = Data(#""custom-title""#.utf8)
    private static let aiTitleMarker = Data(#""ai-title""#.utf8)

    /// Líneas que `parse` puede aprovechar. Los mensajes del asistente, igual que en
    /// `DailyUsageScanner` (con los escapes `\u00XX`); los prompts, por el texto exacto
    /// `"type":"user"`, que es como lo escribe Claude Code; los títulos, por su tipo.
    static let lineFilter = ChunkedLineReader.Filter(groups:
        [[usageMarker, assistantMarker], [userMarker], [customTitleMarker], [aiTitleMarker]]
            + ChunkedLineReader.Filter.escapedLetters.map { [usageMarker, $0] })

    static func parse(_ line: Data, fallbackSession: String) -> Line? {
        let isUser = ChunkedLineReader.contains(line, userMarker)
        // Los resultados de herramientas son la mayoría de las líneas `user` y las más grandes:
        // se descartan antes de decodificar. Dentro de un texto las comillas irían escapadas.
        if isUser, ChunkedLineReader.contains(line, toolResultMarker) { return nil }
        guard let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let type = json["type"] as? String else { return nil }
        let session = (json["sessionId"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackSession
        switch type {
        case "custom-title":
            return (json["customTitle"] as? String).flatMap(nonEmpty).map { .title(session: session, .custom, $0) }
        case "ai-title":
            return (json["aiTitle"] as? String).flatMap(nonEmpty).map { .title(session: session, .ai, $0) }
        case "assistant":
            return assistant(json, session: session)
        case "user":
            return prompt(json, session: session)
        default:
            return nil
        }
    }

    private static func nonEmpty(_ s: String) -> String? {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
    }

    private static func assistant(_ json: [String: Any], session: String) -> Line? {
        guard let time = (json["timestamp"] as? String).flatMap(DailyUsageScanner.date(from:)),
              let message = json["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any] else { return nil }
        let id = message["id"] as? String ?? json["uuid"] as? String ?? UUID().uuidString
        func int(_ key: String) -> Int { (usage[key] as? NSNumber)?.intValue ?? 0 }
        var tools: [String: String] = [:]
        for part in message["content"] as? [[String: Any]] ?? [] where part["type"] as? String == "tool_use" {
            guard let name = part["name"] as? String, !name.isEmpty else { continue }
            tools[part["id"] as? String ?? UUID().uuidString] = name
        }
        return .assistant(id: id, AssistantRecord(
            time: time, session: session, folder: json["cwd"] as? String ?? "",
            model: TranscriptUsageReader.model(json),
            usage: TokenUsage(input: int("input_tokens"), output: int("output_tokens"),
                              cacheRead: int("cache_read_input_tokens"),
                              cacheCreation: int("cache_creation_input_tokens")),
            tools: tools, sidechain: json["isSidechain"] as? Bool == true))
    }

    /// Prefijos de lo que Claude Code escribe como `user` sin que el usuario lo haya pedido.
    private static let ignoredPrefixes = ["<command-", "<local-command-", "[Request interrupted"]

    private static func prompt(_ json: [String: Any], session: String) -> Line? {
        guard json["isMeta"] as? Bool != true,
              json["isSidechain"] as? Bool != true,
              let time = (json["timestamp"] as? String).flatMap(DailyUsageScanner.date(from:)),
              let message = json["message"] as? [String: Any] else { return nil }
        var text: String?
        if let content = message["content"] as? String {
            text = content
        } else if let parts = message["content"] as? [[String: Any]] {
            if parts.contains(where: { $0["type"] as? String == "tool_result" }) { return nil }
            text = parts.first { $0["type"] as? String == "text" }?["text"] as? String
        }
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              !ignoredPrefixes.contains(where: raw.hasPrefix) else { return nil }
        let uuid = json["uuid"] as? String ?? "\(session)-\(time.timeIntervalSince1970)"
        return .prompt(uuid: uuid, PromptRecord(time: time, session: session, folder: json["cwd"] as? String ?? ""),
                       text: raw)
    }
}
