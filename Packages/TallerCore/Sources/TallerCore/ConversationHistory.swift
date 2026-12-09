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

    /// Solo ids con forma de UUID (los de Claude Code): van a la línea de órdenes tras `--resume`,
    /// y uno que empezara por `-` se leería como otra opción.
    public static func isSafeID(_ id: String) -> Bool {
        UUID(uuidString: id) != nil
    }

    /// Longitud a partir de la cual Claude Code corta el nombre y le añade `-<hash>`.
    static let maxEncodedLength = 200

    /// Carpetas de `root` con las conversaciones de `folder`. Claude Code usa la ruta real (sin
    /// enlaces simbólicos); por si acaso también se prueba la escrita. Con nombres de más de 200
    /// caracteres busca `<200 primeros>-<hash>` y confirma con el `cwd` de sus conversaciones.
    static func projectDirectories(folder: String, root: URL) -> [URL] {
        let paths = Array(NSOrderedSet(array: [SessionRegistry.resolved(folder), SessionRegistry.normalize(folder)]))
            .compactMap { $0 as? String }
        var result: [URL] = []
        for path in paths {
            let encoded = encodedFolderName(path)
            if encoded.count <= maxEncodedLength {
                let dir = root.appendingPathComponent(encoded, isDirectory: true)
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue {
                    result.append(dir)
                }
            } else {
                let prefix = String(encoded.prefix(maxEncodedLength)) + "-"
                let dirs = (try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                result += dirs.filter { $0.lastPathComponent.hasPrefix(prefix) && contains(cwd: paths, in: $0) }
            }
        }
        return Array(NSOrderedSet(array: result.map(\.standardizedFileURL))).compactMap { $0 as? URL }
    }

    private static let cwdMarker = Data(#""cwd""#.utf8)

    /// Alguna conversación de `dir` se hizo en una de `paths` (según el `cwd` de sus primeras líneas).
    private static func contains(cwd paths: [String], in dir: URL) -> Bool {
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.pathExtension == "jsonl" }
        for file in files {
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let head = (try? handle.read(upToCount: headBytes)) ?? Data()
            for line in head.split(separator: UInt8(ascii: "\n")) where line.range(of: cwdMarker) != nil {
                if let json = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                   let cwd = json["cwd"] as? String {
                    return paths.contains(cwd)
                }
            }
        }
        return false
    }

    /// Conversaciones de `folder`, de la más reciente a la más antigua; vacías fuera.
    public static func list(folder: String, root: URL = defaultRoot) -> [ConversationSummary] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let urls = projectDirectories(folder: folder, root: root).flatMap { dir in
            (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        }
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
