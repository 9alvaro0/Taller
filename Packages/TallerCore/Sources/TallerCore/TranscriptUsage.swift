import Foundation

/// Tokens que ha usado una conversación de Claude Code.
public struct TokenUsage: Equatable, Sendable, Codable {
    public var input = 0
    public var output = 0
    public var cacheRead = 0
    public var cacheCreation = 0

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheCreation: Int = 0) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheCreation = cacheCreation
    }

    public var total: Int { input + output + cacheRead + cacheCreation }

    /// Tamaño del contexto que se envió en esa petición (entrada más caché).
    public var context: Int { input + cacheRead + cacheCreation }

    static func + (a: TokenUsage, b: TokenUsage) -> TokenUsage {
        TokenUsage(input: a.input + b.input, output: a.output + b.output,
                   cacheRead: a.cacheRead + b.cacheRead, cacheCreation: a.cacheCreation + b.cacheCreation)
    }
}

/// Lee el transcript JSONL de Claude Code (`transcript_path` de los hooks) de forma incremental
/// y suma el `usage` de los mensajes del asistente. Solo lee; nunca escribe.
///
/// Claude Code puede escribir el mismo mensaje (mismo `message.id`) en varias líneas, una por
/// bloque de contenido, con el mismo `usage`: se cuenta una vez por id (gana la última línea).
///
/// Lee a trozos (`ChunkedLineReader`), así que retomar una conversación con un transcript de
/// cientos de MB no carga el fichero en memoria; solo se decodifican como JSON las líneas que
/// pasan `lineFilter`.
public struct TranscriptUsageReader: Sendable {
    public let path: String
    /// Fin de la última línea completa leída. Una línea que Claude Code esté escribiendo en ese
    /// momento queda después y se lee entera en la siguiente actualización.
    private var offset: UInt64 = 0
    /// Tamaño del fichero en la última lectura: si no ha crecido no hay nada que hacer y, si ha
    /// encogido, se reescribió.
    private var seenSize: UInt64 = 0
    /// Tamaño de trozo; solo se cambia en los tests.
    let chunkSize: Int
    private var byMessage: [String: TokenUsage] = [:]
    private var order: [String] = []

    /// Suma de todos los mensajes leídos.
    public private(set) var total = TokenUsage()
    /// `usage` del último mensaje: su `context` es lo que ocupa ahora la conversación.
    public private(set) var last: TokenUsage?
    /// Modelo del último mensaje del asistente (`message.model`), p. ej. `claude-opus-5-5`.
    public private(set) var lastModel: String?
    /// Título de la conversación: el puesto (`custom-title`) o, si no hay, el automático
    /// (`ai-title`). De cada tipo gana la última línea.
    public var title: String? { customTitle ?? aiTitle }
    private var customTitle: String?
    private var aiTitle: String?
    /// Último prompt del usuario (última línea `last-prompt` no vacía).
    public private(set) var lastPrompt: String?

    public init(path: String) {
        self.init(path: path, chunkSize: ChunkedLineReader.defaultChunkSize)
    }

    init(path: String, chunkSize: Int) {
        self.path = path
        self.chunkSize = chunkSize
    }

    /// Lee lo que se haya añadido desde la última vez. Si el fichero ha encogido (se reescribió),
    /// empieza de cero. Devuelve `false` si no se pudo abrir.
    @discardableResult
    public mutating func update() -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < seenSize { self = TranscriptUsageReader(path: path, chunkSize: chunkSize) }
        guard size > seenSize else { return true }
        let result = ChunkedLineReader.read(handle, from: offset, to: size, chunkSize: chunkSize,
                                            filter: Self.lineFilter) { consume($0) }
        offset = result.lineEnd
        seenSize = result.scannedEnd
        total = order.reduce(TokenUsage()) { $0 + (byMessage[$1] ?? TokenUsage()) }
        last = order.last.flatMap { byMessage[$0] }
        return true
    }

    private mutating func consume(_ line: Data) {
        if let (key, value) = Self.metadata(line) {
            switch key {
            case .title: customTitle = value
            case .aiTitle: aiTitle = value
            case .lastPrompt: lastPrompt = value
            }
            return
        }
        guard let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let (id, usage) = Self.parse(json) else { return }
        if let model = Self.model(json) { lastModel = model }
        if byMessage[id] == nil { order.append(id) }
        byMessage[id] = usage
    }

    enum Metadata { case title, aiTitle, lastPrompt }

    private static let titleMarker = Data(#""custom-title""#.utf8)
    private static let aiTitleMarker = Data(#""ai-title""#.utf8)
    private static let promptMarker = Data(#""last-prompt""#.utf8)
    private static let usageMarker = Data(#""usage""#.utf8)
    private static let assistantMarker = Data(#""assistant""#.utf8)

    /// Líneas que `consume` puede aprovechar; las demás no se copian ni se decodifican.
    /// - `metadata` solo devuelve algo si la línea lleva uno de sus tres marcadores.
    /// - `parse` exige `type == "assistant"` y un `message.usage`, así que el texto tiene que
    ///   llevar las cadenas `"assistant"` y `"usage"`, o bien alguna letra escrita como escape
    ///   `\u00XX` (`escapedLetters`), que también se deja pasar.
    /// - `model` solo se mira en las líneas que `parse` acepta.
    static let lineFilter = ChunkedLineReader.Filter(groups: [
        [titleMarker], [aiTitleMarker], [promptMarker], [usageMarker, assistantMarker],
    ] + ChunkedLineReader.Filter.escapedLetters.map { [$0] })

    /// Título o último prompt de una línea `custom-title` / `ai-title` / `last-prompt` con texto.
    /// El filtro por bytes evita decodificar como JSON las miles de líneas que no lo son.
    static func metadata(_ line: Data) -> (Metadata, String)? {
        let kind: (Metadata, type: String, field: String)
        if line.range(of: titleMarker) != nil {
            kind = (.title, "custom-title", "customTitle")
        } else if line.range(of: aiTitleMarker) != nil {
            kind = (.aiTitle, "ai-title", "aiTitle")
        } else if line.range(of: promptMarker) != nil {
            kind = (.lastPrompt, "last-prompt", "lastPrompt")
        } else {
            return nil
        }
        guard let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              json["type"] as? String == kind.type,
              let value = json[kind.field] as? String,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (kind.0, value)
    }

    /// Modelo (`message.model`) de una línea ya decodificada; `nil` si no lo trae o es interno (`<…>`).
    static func model(_ json: [String: Any]) -> String? {
        guard let message = json["message"] as? [String: Any],
              let model = message["model"] as? String, !model.isEmpty, !model.hasPrefix("<") else { return nil }
        return model
    }

    /// `(message.id, usage)` de una línea de mensaje del asistente; `nil` para el resto, también
    /// para los de subagentes (`isSidechain`): no son la conversación principal ni su contexto.
    static func parse(_ json: [String: Any]) -> (String, TokenUsage)? {
        guard json["type"] as? String == "assistant",
              json["isSidechain"] as? Bool != true,
              let message = json["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any] else { return nil }
        let id = message["id"] as? String ?? json["uuid"] as? String ?? UUID().uuidString
        func int(_ key: String) -> Int { (usage[key] as? NSNumber)?.intValue ?? 0 }
        return (id, TokenUsage(
            input: int("input_tokens"), output: int("output_tokens"),
            cacheRead: int("cache_read_input_tokens"), cacheCreation: int("cache_creation_input_tokens")
        ))
    }

    /// `transcript_path` del JSON de un hook, si es un `.jsonl` con ruta absoluta.
    public static func transcriptPath(fromHookPayload payload: Data) -> String? {
        guard let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let path = json["transcript_path"] as? String,
              path.hasPrefix("/"), path.hasSuffix(".jsonl") else { return nil }
        return path
    }
}

public extension SessionText {
    /// Máximo de caracteres del tema de una sesión.
    static let topicMaxLength = 120

    /// De qué va la sesión: el título de Claude Code o, si no hay, el último prompt. En una línea
    /// (sin saltos ni espacios repetidos) y cortado con `…` a `topicMaxLength` caracteres.
    static func topic(title: String?, lastPrompt: String?) -> String? {
        func clean(_ text: String?) -> String? {
            guard let text else { return nil }
            let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            return words.isEmpty ? nil : words.joined(separator: " ")
        }
        guard let text = clean(title) ?? clean(lastPrompt) else { return nil }
        guard text.count > topicMaxLength else { return text }
        return String(text.prefix(topicMaxLength - 1)) + "…"
    }

    /// Cantidad de tokens abreviada al estilo español: `850`, `12,3 k`, `1,2 M`.
    static func tokens(_ n: Int) -> String {
        func short(_ value: Double, _ suffix: String) -> String {
            let rounded = (value * 10).rounded() / 10
            let text = rounded == rounded.rounded()
                ? String(Int(rounded))
                : String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
            return "\(text) \(suffix)"
        }
        switch n {
        case ..<1_000: return "\(max(0, n))"
        // A partir de 999 950 el redondeo daría "1000 k": se pasa a millones.
        case ..<999_950: return short(Double(n) / 1_000, "k")
        default: return short(Double(n) / 1_000_000, "M")
        }
    }
}
