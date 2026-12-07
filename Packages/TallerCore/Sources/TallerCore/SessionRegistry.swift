import Foundation

/// Lista ordenada de sesiones, persistida en JSON.
public struct SessionRegistry: Codable, Equatable, Sendable {
    public private(set) var records: [SessionRecord]
    public var isSplit: Bool

    public init() {
        records = []
        isSplit = false
    }

    enum CodingKeys: String, CodingKey {
        case records, isSplit
    }

    /// Tolera ficheros antiguos: `isSplit` que falte vale `false`.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        records = try c.decodeIfPresent([SessionRecord].self, forKey: .records) ?? []
        isSplit = try c.decodeIfPresent(Bool.self, forKey: .isSplit) ?? false
    }

    /// Ruta tal como la eligió el usuario, limpia: tilde expandida, sin `.` ni `..` y sin
    /// barra final. No resuelve symlinks: es la que se guarda y se muestra.
    static func normalize(_ path: String) -> String {
        var p = path
        if p == "~" || p.hasPrefix("~/") {
            p = NSHomeDirectory() + p.dropFirst()
        }
        p = URL(fileURLWithPath: p).standardizedFileURL.path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// Forma con los symlinks resueltos, solo para comparar si dos rutas son la misma carpeta.
    static func resolved(_ path: String) -> String {
        var p = URL(fileURLWithPath: normalize(path)).resolvingSymlinksInPath().path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// `true` solo si se sabe que el volumen distingue mayúsculas; ante la duda, `false`.
    /// Si la ruta no existe, consulta el ancestro existente más cercano.
    static func volumeIsCaseSensitive(at path: String) -> Bool {
        var url = URL(fileURLWithPath: path)
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" {
            url.deleteLastPathComponent()
        }
        let values = try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return values?.volumeSupportsCaseSensitiveNames ?? false
    }

    private static func samePath(_ a: String, _ b: String, caseSensitive: Bool) -> Bool {
        caseSensitive ? a == b : a.lowercased() == b.lowercased()
    }

    /// Guarda la ruta normalizada sin resolver symlinks (conserva el nombre que eligió el
    /// usuario), pero detecta duplicados comparando las formas resueltas de las dos rutas,
    /// también las de registros cargados de disco.
    @discardableResult
    public mutating func add(path: String) -> (record: SessionRecord, isNew: Bool) {
        let normalized = Self.normalize(path)
        let target = Self.resolved(normalized)
        let caseSensitive = Self.volumeIsCaseSensitive(at: target)
        if let existing = records.first(where: {
            Self.samePath(Self.resolved($0.path), target, caseSensitive: caseSensitive)
        }) {
            return (existing, false)
        }
        let record = SessionRecord(path: normalized)
        records.append(record)
        return (record, true)
    }

    /// Añade siempre una sesión nueva, aunque ya haya otra de la misma carpeta.
    @discardableResult
    public mutating func addNew(path: String) -> SessionRecord {
        let record = SessionRecord(path: Self.normalize(path))
        records.append(record)
        return record
    }

    /// Sesiones de esa carpeta (comparando como `add(path:)`), en el orden de la lista.
    public func records(atPath path: String) -> [SessionRecord] {
        let target = Self.resolved(path)
        let caseSensitive = Self.volumeIsCaseSensitive(at: target)
        return records.filter { Self.samePath(Self.resolved($0.path), target, caseSensitive: caseSensitive) }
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

    /// Copia de la versión anterior que deja `save(to:)` junto al fichero.
    public static func backupURL(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).bak")
    }

    /// Registro vacío si el fichero no existe. Si existe pero no se puede leer o decodificar,
    /// lo renombra a `<nombre>.corrupt-<ISO8601>` (así el siguiente `save` no destruye lo que
    /// hubiera) y recurre a la copia `.bak` de la versión anterior; sin copia válida, vacío.
    public static func load(from url: URL) -> SessionRegistry {
        guard FileManager.default.fileExists(atPath: url.path) else { return SessionRegistry() }
        if let registry = decode(url) { return registry }
        quarantine(url)
        return decode(backupURL(for: url)) ?? SessionRegistry()
    }

    private static func decode(_ url: URL) -> SessionRegistry? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SessionRegistry.self, from: data)
    }

    private static func quarantine(_ url: URL) {
        let formatter = ISO8601DateFormatter()
        // Sin ':' para que el nombre sea cómodo en Finder y en la shell.
        formatter.formatOptions = [.withYear, .withMonth, .withDay, .withTime, .withDashSeparatorInDate]
        let stamp = formatter.string(from: Date())
        var target = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt-\(stamp)")
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = url.deletingLastPathComponent()
                .appendingPathComponent("\(url.lastPathComponent).corrupt-\(stamp)-\(n)")
            n += 1
        }
        try? FileManager.default.moveItem(at: url, to: target)
    }

    /// Escribe de forma atómica. Antes, si el contenido cambia, guarda la versión anterior en
    /// `<nombre>.bak` (solo si se puede decodificar: una copia rota no sirve de respaldo).
    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        if let previous = try? Data(contentsOf: url), previous != data,
           (try? JSONDecoder().decode(SessionRegistry.self, from: previous)) != nil {
            try? previous.write(to: Self.backupURL(for: url), options: .atomic)
        }
        try data.write(to: url, options: .atomic)
    }
}
