import Foundation

/// Una carpeta de proyecto que ofrece el buscador de ⌘N.
public struct ProjectFolder: Equatable, Sendable {
    public let name: String
    public let path: String
    public let isGitRepo: Bool

    public init(name: String, path: String, isGitRepo: Bool) {
        self.name = name
        self.path = path
        self.isGitRepo = isGitRepo
    }
}

/// Carpetas de proyecto, recientes y nombres de sesión para la interfaz.
public enum ProjectFolders {
    /// Extensiones de carpetas que son paquetes, no proyectos.
    static let packageExtensions: Set<String> = ["xcworkspace", "xcodeproj", "app", "bundle", "playground"]

    /// Carpeta raíz por defecto: `~/Desarrollo`.
    public static var defaultRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desarrollo", isDirectory: true)
    }

    /// Clave de UserDefaults con la carpeta raíz elegida (Ajustes › Carpeta de proyectos). Sin
    /// valor o vacía, `defaultRoot`.
    public static let rootKey = "projectsRoot"

    /// Carpeta cuyas subcarpetas ofrece ⌘N, a partir del valor guardado: sin espacios alrededor,
    /// con `~` expandida, sin `.` ni `..` y sin barra final. Si falta, está vacío o no es una ruta
    /// absoluta (un valor escrito a mano con `defaults write`), `defaultRoot`. No comprueba que
    /// exista ni resuelve symlinks: `list(in:)` da vacío si no se puede leer y `folderKey` ya
    /// iguala las rutas al compararlas con los recientes.
    public static func root(stored: String?) -> URL {
        let trimmed = (stored ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") || trimmed == "~" || trimmed.hasPrefix("~/") else { return defaultRoot }
        return URL(fileURLWithPath: SessionRegistry.normalize(trimmed), isDirectory: true)
    }

    /// La raíz configurada en `defaults`.
    public static func root(defaults: UserDefaults = .standard) -> URL {
        root(stored: defaults.string(forKey: rootKey))
    }

    /// `true` si `root` es la carpeta por defecto (misma carpeta, no solo misma cadena).
    public static func isDefaultRoot(_ root: URL) -> Bool {
        folderKey(root.path) == folderKey(defaultRoot.path)
    }

    /// Ruta para mostrar, con la carpeta de usuario abreviada: `~/Desarrollo`.
    public static func displayPath(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }

    /// Directorios de primer nivel de `root`, sin ocultos ni paquetes, ordenados sin distinguir
    /// mayúsculas. Vacío si `root` no existe o no se puede leer.
    public static func list(in root: URL) -> [ProjectFolder] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return [] }
        return names.compactMap { name -> ProjectFolder? in
            guard !name.hasPrefix(".") else { return nil }
            let url = root.appendingPathComponent(name)
            guard !packageExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
            let isGit = fm.fileExists(atPath: url.appendingPathComponent(".git").path)
            return ProjectFolder(name: name, path: url.path, isGitRepo: isGit)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Rama actual del repo leyendo `.git/HEAD` (sin lanzar git): `ref: refs/heads/<rama>` da la
    /// rama, un sha da sus 7 primeros caracteres. En un worktree `.git` es un fichero con
    /// `gitdir: <ruta>` y se lee el HEAD de esa ruta. `nil` si no es un repo o no se puede leer.
    public static func branch(atRepo path: String) -> String? {
        let dotGit = (path as NSString).appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDirectory) else { return nil }
        var gitDir = dotGit
        if !isDirectory.boolValue {
            guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8),
                  let line = text.split(whereSeparator: \.isNewline).first, line.hasPrefix("gitdir:") else { return nil }
            let target = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
            gitDir = target.hasPrefix("/") ? target : (path as NSString).appendingPathComponent(target)
        }
        guard let head = try? String(contentsOfFile: (gitDir as NSString).appendingPathComponent("HEAD"), encoding: .utf8)
        else { return nil }
        let value = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("ref: refs/heads/") { return String(value.dropFirst("ref: refs/heads/".count)) }
        if value.hasPrefix("ref: ") { return String(value.dropFirst("ref: ".count)) }
        return value.isEmpty ? nil : String(value.prefix(7))
    }

    /// Clave de UserDefaults de los recientes.
    public static let recentsKey = "recentProjects"
    public static let recentsLimit = 8

    /// `path` al principio de la lista, sin repetirlo, con como mucho `limit` elementos.
    public static func addingRecent(_ path: String, to list: [String], limit: Int = recentsLimit) -> [String] {
        Array(([path] + list.filter { $0 != path }).prefix(limit))
    }

    /// Identifica una carpeta: ruta con los symlinks resueltos y, si el volumen no distingue
    /// mayúsculas, en minúsculas. Misma regla que `SessionRegistry.records(atPath:)`.
    public static func folderKey(_ path: String) -> String {
        let resolved = SessionRegistry.resolved(path)
        return SessionRegistry.volumeIsCaseSensitive(at: resolved) ? resolved : resolved.lowercased()
    }

    /// Ids de las sesiones cuya carpeta tiene más de una sesión.
    public static func sharedFolderIDs(_ records: [SessionRecord]) -> Set<UUID> {
        let groups = Dictionary(grouping: records) { folderKey($0.path) }
        return Set(groups.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
    }

    /// Nombre visible de cada sesión: el propio si se le dio uno o, si no, el de la carpeta y,
    /// si otra anterior sin nombre propio es de la misma carpeta, ` · N` (la segunda es `· 2`).
    public static func displayNames(_ records: [SessionRecord]) -> [UUID: String] {
        var seen: [String: Int] = [:]
        var result: [UUID: String] = [:]
        for record in records {
            // El nombre propio va tal cual y no cuenta para numerar las demás de la carpeta.
            if let custom = record.customName {
                result[record.id] = custom
                continue
            }
            let key = folderKey(record.path)
            let n = (seen[key] ?? 0) + 1
            seen[key] = n
            let name = (record.path as NSString).lastPathComponent
            result[record.id] = n == 1 ? name : "\(name) · \(n)"
        }
        return result
    }
}
