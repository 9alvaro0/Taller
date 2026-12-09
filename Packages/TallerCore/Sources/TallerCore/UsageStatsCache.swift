import Foundation

/// Caché en disco del `UsageStatsScanner`: lo ya leído de los transcripts y hasta dónde, para no
/// releerlo todo al arrancar Taller. Vive en `~/Library/Application Support/Taller/`, nunca en
/// `~/.claude`. Si no se puede leer, es de otra versión o de otra carpeta de transcripts, se
/// ignora y se lee todo como la primera vez; nunca hace falta borrarla a mano.
extension UsageStatsScanner {
    /// Súbela si cambia qué se guarda o cómo se interpreta una línea: la caché vieja se descarta.
    static let cacheVersion = 1

    public static let cacheFileName = "usage-stats-cache.plist"

    private struct Snapshot: Codable {
        var version: Int
        var root: String
        var offsets: [String: UInt64]
        var seenSizes: [String: UInt64]
        var fileIDs: [String: UInt64]
        var data: UsageData
    }

    /// Escáner con el estado guardado en `url`, o `nil` si no hay caché válida para `root`.
    public init?(cacheAt url: URL, root: URL = DailyUsageScanner.defaultRoot) {
        self.init(cacheAt: url, root: root, chunkSize: ChunkedLineReader.defaultChunkSize)
    }

    init?(cacheAt url: URL, root: URL, chunkSize: Int) {
        guard let bytes = try? Data(contentsOf: url),
              let snapshot = try? PropertyListDecoder().decode(Snapshot.self, from: bytes),
              snapshot.version == Self.cacheVersion,
              snapshot.root == root.standardizedFileURL.path else { return nil }
        self.init(root: root, chunkSize: chunkSize)
        offsets = snapshot.offsets
        seenSizes = snapshot.seenSizes
        fileIDs = snapshot.fileIDs
        data = snapshot.data
    }

    /// Guarda el estado en `url` (binario, escritura atómica, solo legible por el usuario).
    public func saveCache(to url: URL) throws {
        let snapshot = Snapshot(version: Self.cacheVersion, root: root.standardizedFileURL.path,
                                offsets: offsets, seenSizes: seenSizes, fileIDs: fileIDs, data: data)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(snapshot).write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
