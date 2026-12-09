import Foundation

/// Un nivel del árbol de carpetas ya leído del disco: las subcarpetas de una carpeta, la rama
/// de las que son un repo y la clave (`ProjectFolders.folderKey`) de cada una, por ruta.
public struct FolderLevel: Equatable, Sendable {
    public let folders: [ProjectFolder]
    public let branches: [String: String]
    public let keys: [String: String]

    public init(folders: [ProjectFolder], branches: [String: String], keys: [String: String]) {
        self.folders = folders
        self.branches = branches
        self.keys = keys
    }
}

extension FolderTree {
    /// Lee un nivel: lista `path` (`ProjectFolders.list`), la rama de cada repo (`.git/HEAD`) y
    /// la clave de cada carpeta. Toca disco, solo para leer: se llama fuera del hilo principal.
    /// Lo usan el árbol de ⌘N y el de la barra lateral.
    public static func level(atPath path: String) -> FolderLevel {
        let folders = ProjectFolders.list(in: URL(fileURLWithPath: path, isDirectory: true))
        var branches: [String: String] = [:], keys: [String: String] = [:]
        for folder in folders {
            if folder.isGitRepo { branches[folder.path] = ProjectFolders.branch(atRepo: folder.path) }
            keys[folder.path] = ProjectFolders.folderKey(folder.path)
        }
        return FolderLevel(folders: folders, branches: branches, keys: keys)
    }
}

extension ProjectFolders {
    /// Sesiones abiertas por carpeta, a partir de las rutas de las sesiones: clave → cuántas.
    public static func openCounts(
        _ sessionPaths: [String],
        key: (String) -> String = ProjectFolders.folderKey
    ) -> [String: Int] {
        var counts: [String: Int] = [:]
        for path in sessionPaths { counts[key(path), default: 0] += 1 }
        return counts
    }
}

/// Lógica pura de la sección de proyectos de la barra lateral: el mismo árbol de ⌘N
/// (`FolderTree`), siempre a la vista y manejado con el ratón.
public enum SidebarProjects {
    /// Clave de UserDefaults: la sección está desplegada. Sin valor, plegada: quien no la abre
    /// no ve más que su título y no se lee nada del disco.
    public static let expandedKey = "sidebarProjectsExpanded"

    // MARK: Sangría

    /// Puntos que entra cada nivel.
    public static let indentStep = 12.0
    /// Niveles que entran el paso completo; los siguientes, solo `deepIndentStep`.
    public static let fullIndentLevels = 4
    /// Paso de los niveles más profundos: se siguen distinguiendo sin comerse el nombre.
    public static let deepIndentStep = 3.0

    /// Sangría de una fila de nivel `depth` (0 en el primero). La barra lateral es estrecha:
    /// crece `indentStep` por nivel hasta `fullIndentLevels` y `deepIndentStep` a partir de ahí,
    /// de modo que con `FolderTree.maxDepth` niveles no pasa de 60 puntos.
    public static func indent(depth: Int) -> Double {
        let depth = max(0, depth)
        let full = min(depth, fullIndentLevels)
        return Double(full) * indentStep + Double(depth - full) * deepIndentStep
    }

    // MARK: Clic

    /// Qué hace un clic sencillo sobre una fila.
    public enum Click: Equatable, Sendable {
        /// Despliega o pliega la carpeta.
        case toggle
        /// Va a la sesión que el repo ya tiene abierta.
        case goToSession
        case nothing
    }

    /// Un clic sencillo nunca lanza una sesión (eso es el doble clic, el botón + o el menú): en
    /// una carpeta que se despliega, la despliega o pliega; en un repo con sesión abierta, va a
    /// ella; en el resto no hace nada.
    public static func click(on row: FolderTreeRow, openSessions: Int) -> Click {
        if row.isExpandable { return .toggle }
        if row.folder.isGitRepo, openSessions > 0 { return .goToSession }
        return .nothing
    }

    /// El doble clic abre una sesión nueva solo en un repo: en una carpeta que no lo es, los dos
    /// clics son desplegar y plegar.
    public static func doubleClickOpensSession(_ row: FolderTreeRow) -> Bool {
        row.folder.isGitRepo
    }

    // MARK: Refresco

    /// Rutas que hay que volver a listar para refrescar lo que se ve: la raíz y cada carpeta
    /// desplegada visible, de arriba abajo. Las desplegadas dentro de una plegada no cuentan:
    /// se refrescan al volver a abrirlas.
    public static func pathsToRefresh(root: String, rows: [FolderTreeRow]) -> [String] {
        [root] + rows.filter(\.isExpanded).map(\.folder.path)
    }
}
