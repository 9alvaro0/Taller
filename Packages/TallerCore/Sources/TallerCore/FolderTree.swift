import Foundation

/// Una fila del árbol de carpetas de ⌘N, ya aplanado para pintarlo como lista.
public struct FolderTreeRow: Equatable, Sendable {
    public let folder: ProjectFolder
    /// 0 para las carpetas de primer nivel de la raíz.
    public let depth: Int
    /// Se puede desplegar: no es un repo, no se sabe ya que está vacía y no pasa del límite.
    public let isExpandable: Bool
    public let isExpanded: Bool

    public init(folder: ProjectFolder, depth: Int, isExpandable: Bool, isExpanded: Bool) {
        self.folder = folder
        self.depth = depth
        self.isExpandable = isExpandable
        self.isExpanded = isExpanded
    }
}

/// Un repositorio encontrado por debajo de la raíz al buscar en ⌘N.
public struct FoundRepo: Equatable, Sendable {
    public let folder: ProjectFolder
    /// Ruta, relativa a la raíz, de la carpeta que lo contiene: `Empresa/iOS/Apps`. Vacía en
    /// el primer nivel.
    public let parent: String
    /// 1 para los hijos directos de la raíz.
    public let depth: Int

    public init(folder: ProjectFolder, parent: String, depth: Int) {
        self.folder = folder
        self.parent = parent
        self.depth = depth
    }
}

/// Lógica pura de la navegación por carpetas de ⌘N: el árbol que se despliega con → y ← y la
/// búsqueda de repositorios por debajo de la raíz. Solo lee del disco, y solo en
/// `repositories(under:)`; el árbol trabaja con lo que la interfaz ya ha listado.
public enum FolderTree {
    // MARK: Árbol

    /// Niveles que se pueden desplegar por debajo del primero. Es un tope contra bucles de
    /// symlinks: cada nivel se lista solo cuando el usuario lo abre.
    public static let maxDepth = 8

    /// Un repo es un destino, no un contenedor: no se despliega.
    public static func canExpand(_ folder: ProjectFolder) -> Bool {
        !folder.isGitRepo
    }

    /// Carpetas de primer nivel que forman el árbol: las de `listed` menos los repos que ya
    /// salen en recientes (`recentKeys`, claves de `ProjectFolders.folderKey`). Una carpeta que
    /// no es un repo se queda aunque sea reciente: es la única fila desde la que se puede
    /// desplegar, y sin ella no habría forma de llegar a lo que tiene dentro.
    public static func roots(
        _ listed: [ProjectFolder],
        recentKeys: Set<String>,
        key: (String) -> String = ProjectFolders.folderKey
    ) -> [ProjectFolder] {
        listed.filter { canExpand($0) || !recentKeys.contains(key($0.path)) }
    }

    /// Filas visibles, en orden: cada carpeta de `roots` y, debajo de las que están en
    /// `expanded` y ya tienen sus hijas en `children` (por ruta), esas hijas con un nivel más.
    /// Una carpeta en `expanded` sin entrada en `children` (aún cargando) sale plegada.
    public static func rows(
        roots: [ProjectFolder],
        children: [String: [ProjectFolder]],
        expanded: Set<String>,
        maxDepth: Int = maxDepth
    ) -> [FolderTreeRow] {
        var result: [FolderTreeRow] = []
        func add(_ folders: [ProjectFolder], depth: Int) {
            for folder in folders {
                let loaded = children[folder.path]
                let expandable = canExpand(folder) && depth < maxDepth && loaded?.isEmpty != true
                let isExpanded = expandable && loaded != nil && expanded.contains(folder.path)
                result.append(FolderTreeRow(folder: folder, depth: depth, isExpandable: expandable, isExpanded: isExpanded))
                if isExpanded, let loaded { add(loaded, depth: depth + 1) }
            }
        }
        add(roots, depth: 0)
        return result
    }

    /// Qué hace una flecha sobre la fila resaltada. Las rutas son las de `ProjectFolder.path`.
    public enum ArrowResult: Equatable, Sendable {
        case expand(String)
        case collapse(String)
        case highlight(String)
        case nothing
    }

    /// →: despliega una carpeta plegada; sobre una ya desplegada, baja a su primera hija.
    public static func right(at index: Int?, in rows: [FolderTreeRow]) -> ArrowResult {
        guard let index, rows.indices.contains(index) else { return .nothing }
        let row = rows[index]
        guard row.isExpandable else { return .nothing }
        guard row.isExpanded else { return .expand(row.folder.path) }
        let next = index + 1
        if next < rows.count, rows[next].depth == row.depth + 1 { return .highlight(rows[next].folder.path) }
        return .nothing
    }

    /// ←: pliega una carpeta desplegada; sobre cualquier otra, sube a la carpeta que la contiene.
    public static func left(at index: Int?, in rows: [FolderTreeRow]) -> ArrowResult {
        guard let index, rows.indices.contains(index) else { return .nothing }
        let row = rows[index]
        if row.isExpanded { return .collapse(row.folder.path) }
        guard row.depth > 0 else { return .nothing }
        if let parent = rows[..<index].last(where: { $0.depth < row.depth }) {
            return .highlight(parent.folder.path)
        }
        return .nothing
    }

    // MARK: Búsqueda de repositorios

    /// Niveles por debajo de la raíz en los que se buscan repositorios.
    public static let scanMaxDepth = 6
    /// Carpetas que se listan como mucho en una búsqueda.
    public static let scanMaxFolders = 3000
    /// Carpetas en las que no se entra al buscar: dependencias y productos de compilación.
    static let scanSkippedNames: Set<String> = [
        "node_modules", "pods", "carthage", "deriveddata", "build", "dist", "target", "vendor", "venv",
    ]

    /// Repositorios git por debajo de `root`, ordenados por su ruta relativa. Recorre por
    /// niveles (los más cercanos a la raíz primero) con estos límites:
    ///
    /// - no entra en un repositorio: lo apunta y sigue con sus hermanas;
    /// - no baja más de `maxDepth` niveles ni lista más de `maxFolders` carpetas;
    /// - no entra en carpetas ocultas ni paquetes (como `ProjectFolders.list`), ni en las de
    ///   `scanSkippedNames`, ni sigue symlinks a carpetas (un symlink a un repo sí se apunta);
    /// - se detiene en cuanto `isCancelled` da `true` y devuelve lo encontrado hasta entonces.
    public static func repositories(
        under root: URL,
        maxDepth: Int = scanMaxDepth,
        maxFolders: Int = scanMaxFolders,
        isCancelled: () -> Bool = { false }
    ) -> [FoundRepo] {
        var repos: [FoundRepo] = []
        var level: [(url: URL, relative: String)] = [(root, "")]
        var listed = 0
        var depth = 1
        scan: while !level.isEmpty, depth <= maxDepth {
            var next: [(url: URL, relative: String)] = []
            for directory in level {
                if listed >= maxFolders || isCancelled() { break scan }
                listed += 1
                for folder in ProjectFolders.list(in: directory.url) {
                    if folder.isGitRepo {
                        repos.append(FoundRepo(folder: folder, parent: directory.relative, depth: depth))
                    } else if depth < maxDepth,
                              !scanSkippedNames.contains(folder.name.lowercased()),
                              !isSymbolicLink(folder.path) {
                        let relative = directory.relative.isEmpty ? folder.name : directory.relative + "/" + folder.name
                        next.append((URL(fileURLWithPath: folder.path, isDirectory: true), relative))
                    }
                }
            }
            level = next
            depth += 1
        }
        func relativePath(_ repo: FoundRepo) -> String {
            repo.parent.isEmpty ? repo.folder.name : repo.parent + "/" + repo.folder.name
        }
        return repos.sorted { relativePath($0).localizedStandardCompare(relativePath($1)) == .orderedAscending }
    }

    private static func isSymbolicLink(_ path: String) -> Bool {
        let type = (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
        return type == .typeSymbolicLink
    }
}
