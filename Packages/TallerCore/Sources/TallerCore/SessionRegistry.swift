import Foundation

/// Lista ordenada de sesiones, persistida en JSON.
public struct SessionRegistry: Codable, Equatable, Sendable {
    public private(set) var records: [SessionRecord]
    public var isSplit: Bool

    public init() {
        records = []
        isSplit = false
    }

    static func normalize(_ path: String) -> String {
        var p = path
        if p == "~" || p.hasPrefix("~/") {
            p = NSHomeDirectory() + p.dropFirst()
        }
        p = URL(fileURLWithPath: p).standardizedFileURL.path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    @discardableResult
    public mutating func add(path: String) -> (record: SessionRecord, isNew: Bool) {
        let normalized = Self.normalize(path)
        if let existing = records.first(where: { $0.path == normalized }) {
            return (existing, false)
        }
        let record = SessionRecord(path: normalized)
        records.append(record)
        return (record, true)
    }

    public mutating func remove(id: UUID) {
        records.removeAll { $0.id == id }
    }

    public mutating func move(fromOffsets: IndexSet, toOffset: Int) {
        let moving = fromOffsets.sorted().map { records[$0] }
        let before = fromOffsets.filter { $0 < toOffset }.count
        for i in fromOffsets.sorted().reversed() { records.remove(at: i) }
        records.insert(contentsOf: moving, at: toOffset - before)
    }

    /// Modifica el registro con ese id; no hace nada si no existe.
    public mutating func update(id: UUID, _ body: (inout SessionRecord) -> Void) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        body(&records[i])
    }

    /// Posición fija 1…9; `nil` a partir de la décima.
    public func shortcutNumber(for id: UUID) -> Int? {
        guard let i = records.firstIndex(where: { $0.id == id }), i < 9 else { return nil }
        return i + 1
    }

    /// Registro vacío si el fichero falta o está corrupto.
    public static func load(from url: URL) -> SessionRegistry {
        guard let data = try? Data(contentsOf: url),
              let reg = try? JSONDecoder().decode(SessionRegistry.self, from: data)
        else { return SessionRegistry() }
        return reg
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}
