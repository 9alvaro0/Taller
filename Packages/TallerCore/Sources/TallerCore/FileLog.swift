import Foundation

/// Registro de errores en un fichero de texto local (Application Support/Taller/taller.log),
/// para poder mirar qué pasó en un Mac sin Xcode a mano. Nunca sale de la máquina.
///
/// Una línea por entrada: `2026-12-07T10:31:49Z [categoría] mensaje`. Al pasar de
/// `maxBytes` el fichero se rota a `<nombre>.1` (se conserva una sola rotación). El fichero
/// se crea con permisos 0600. Seguro entre hilos.
public final class FileLog: @unchecked Sendable {
    public let url: URL
    public let maxBytes: Int
    private let lock = NSLock()
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public init(url: URL, maxBytes: Int = 512 * 1024) {
        self.url = url
        self.maxBytes = maxBytes
    }

    public var rotatedURL: URL {
        url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).1")
    }

    /// Añade una línea. Los saltos de línea del mensaje se sustituyen por espacios para que
    /// cada entrada ocupe una línea. Los fallos de escritura se ignoran: el registro nunca
    /// debe tumbar la app.
    public func write(_ message: String, category: String, date: Date = Date()) {
        let clean = message.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        let line = Data("\(formatter.string(from: date)) [\(category)] \(clean)\n".utf8)
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size + line.count > maxBytes {
            try? fm.removeItem(at: rotatedURL)
            try? fm.moveItem(at: url, to: rotatedURL)
        }
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }
}
