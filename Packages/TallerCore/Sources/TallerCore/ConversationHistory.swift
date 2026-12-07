import Foundation

/// Una conversación guardada de Claude Code en una carpeta.
public struct ConversationSummary: Equatable, Sendable, Identifiable {
    /// Id de la conversación (nombre del `.jsonl`), el que acepta `claude --resume`.
    public let id: String
    public let modified: Date
    public let size: Int
    /// Título (`custom-title` > `ai-title`), si no el último prompt y si no el primero. En una línea.
    public let topic: String
    /// Último prompt, si es distinto del tema (para la segunda línea de la lista).
    public let lastPrompt: String?
}

/// Conversaciones guardadas por Claude Code en `~/.claude/projects/<carpeta codificada>/`.
/// Solo lectura, y sin leer ficheros enteros: el final (títulos y último prompt) y, si hace falta,
/// el principio (primer prompt).
public enum ConversationHistory {
    public static let maxConversations = 100
    static let tailBytes = 256 * 1024
    static let headBytes = 64 * 1024

    public static var defaultRoot: URL { DailyUsageScanner.defaultRoot }

    /// Como Claude Code: cada unidad UTF-16 que no sea letra o número ASCII pasa a `-`.
    public static func encodedFolderName(_ path: String) -> String {
        String(decoding: path.utf16.map { unit -> UInt16 in
            let isAlnum = (48...57).contains(unit) || (65...90).contains(unit) || (97...122).contains(unit)
            return isAlnum ? unit : 45
        }, as: UTF16.self)
    }

    /// Un id que se puede pasar a la línea de órdenes sin sorpresas (los de Claude Code son UUID).
    public static func isSafeID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.allSatisfy { c in
            (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 45 || c == 95
        }
    }

    /// Conversaciones de `folder`, de la más reciente a la más antigua; vacías fuera.
    public static func list(folder: String, root: URL = defaultRoot) -> [ConversationSummary] {
        let dir = root.appendingPathComponent(encodedFolderName(folder), isDirectory: true)
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        let candidates = urls.compactMap { url -> (URL, Date, Int)? in
            guard url.pathExtension == "jsonl", isSafeID(url.deletingPathExtension().lastPathComponent),
                  let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true
            else { return nil }
            return (url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
        }
        .sorted { $0.1 > $1.1 }

        var result: [ConversationSummary] = []
        for (url, modified, size) in candidates {
            guard result.count < maxConversations else { break }
            if let summary = summarize(url, modified: modified, size: size) {
                result.append(summary)
            }
        }
        return result
    }

    static func summarize(_ url: URL, modified: Date, size: Int) -> ConversationSummary? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var customTitle: String?
        var aiTitle: String?
        var lastPrompt: String?
        var firstPrompt: String?

        let start = size > tailBytes ? UInt64(size - tailBytes) : 0
        try? handle.seek(toOffset: start)
        let tail = (try? handle.read(upToCount: tailBytes)) ?? Data()
        var tailLines = tail.split(separator: UInt8(ascii: "\n"))
        // Leyendo desde la mitad, la primera línea está cortada.
        if start > 0, !tailLines.isEmpty { tailLines.removeFirst() }
        for line in tailLines {
            let data = Data(line)
            if let (kind, value) = TranscriptUsageReader.metadata(data) {
                switch kind {
                case .title: customTitle = value
                case .aiTitle: aiTitle = value
                case .lastPrompt: lastPrompt = value
                }
            } else if start == 0, firstPrompt == nil {
                firstPrompt = userPrompt(data)
            }
        }
        if start > 0, firstPrompt == nil {
            try? handle.seek(toOffset: 0)
            let head = (try? handle.read(upToCount: headBytes)) ?? Data()
            for line in head.split(separator: UInt8(ascii: "\n")) {
                if let prompt = userPrompt(Data(line)) {
                    firstPrompt = prompt
                    break
                }
            }
        }

        let last = SessionText.topic(title: nil, lastPrompt: lastPrompt)
        let first = SessionText.topic(title: nil, lastPrompt: firstPrompt)
        // Sin ningún prompt es una conversación vacía: no hay nada que retomar.
        guard last != nil || first != nil else { return nil }
        let title = SessionText.topic(title: customTitle ?? aiTitle, lastPrompt: nil)
        let topic = title ?? last ?? first ?? "Sin título"
        return ConversationSummary(id: url.deletingPathExtension().lastPathComponent, modified: modified,
                                   size: size, topic: topic, lastPrompt: last == topic ? nil : last)
    }

    private static let userMarker = Data(#""user""#.utf8)

    /// Texto de una línea de prompt del usuario; `nil` para metadatos, subagentes, resultados de
    /// herramientas y salidas de órdenes (`<command-name>…`).
    static func userPrompt(_ line: Data) -> String? {
        guard line.range(of: userMarker) != nil,
              let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              json["type"] as? String == "user",
              json["isMeta"] as? Bool != true,
              json["isSidechain"] as? Bool != true,
              let message = json["message"] as? [String: Any] else { return nil }
        func usable(_ text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed.hasPrefix("<") ? nil : trimmed
        }
        if let text = message["content"] as? String { return usable(text) }
        if let parts = message["content"] as? [[String: Any]] {
            for part in parts where part["type"] as? String == "text" {
                if let text = part["text"] as? String, let ok = usable(text) { return ok }
            }
        }
        return nil
    }
}
