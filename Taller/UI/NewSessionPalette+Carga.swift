import AppKit
import SwiftUI
import TallerCore

// Lo que el buscador de ⌘N lee del disco: recientes, carpetas, ramas y repos más adentro.
extension NewSessionPalette {
    // MARK: Carga

    /// Todo lo que toca disco, una vez y fuera del hilo principal: recientes que existan,
    /// carpetas de la raíz de Ajustes (sin los repos que ya salen en recientes), ramas leyendo `.git/HEAD` y
    /// cuántas sesiones hay abiertas por carpeta.
    func load() async {
        // Se lee en cada apertura: un cambio en Ajustes vale sin reiniciar.
        let root = ProjectFolders.root()
        self.root = root
        rootTitle = "En " + ProjectFolders.displayPath(root)
        let recentPaths = model.recentPaths
        let sessionPaths = model.sessions.map(\.record.path)
        struct Loaded: Sendable {
            var recents: [ProjectFolder], folders: [ProjectFolder]
            var branches: [String: String], counts: [String: Int], keys: [String: String]
        }
        let result = await Task.detached(priority: .userInitiated) { () -> Loaded in
            let fm = FileManager.default
            let recents = recentPaths.compactMap { path -> ProjectFolder? in
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
                let isGit = fm.fileExists(atPath: (path as NSString).appendingPathComponent(".git"))
                return ProjectFolder(name: (path as NSString).lastPathComponent, path: path, isGitRepo: isGit)
            }
            let recentKeys = Set(recents.map { ProjectFolders.folderKey($0.path) })
            // Los repos recientes no se repiten; las carpetas que se despliegan sí se quedan.
            let folders = FolderTree.roots(ProjectFolders.list(in: root), recentKeys: recentKeys)
            var branches: [String: String] = [:]
            for f in recents + folders where f.isGitRepo {
                branches[f.path] = ProjectFolders.branch(atRepo: f.path)
            }
            var keys: [String: String] = [:]
            for f in recents + folders { keys[f.path] = ProjectFolders.folderKey(f.path) }
            let counts = ProjectFolders.openCounts(sessionPaths)
            return Loaded(recents: recents, folders: folders, branches: branches, counts: counts, keys: keys)
        }.value
        guard !Task.isCancelled else { return }
        recents = result.recents
        folders = result.folders
        branches = result.branches
        openCounts = result.counts
        keys = result.keys
        loaded = true
        if highlightedIndex == nil { highlightedID = entries.first?.id }
    }

    /// Busca los repositorios de más adentro, una vez por apertura y solo cuando se escribe:
    /// quien solo navega no recorre nada. Fuera del hilo principal y con los límites de
    /// `FolderTree.repositories`; se cancela al cerrar el buscador.
    func scan() async {
        guard wantsScan, found == nil else { return }
        let root = root ?? ProjectFolders.root()
        struct Scanned: Sendable {
            var repos: [FoundRepo], branches: [String: String], keys: [String: String]
        }
        let task = Task.detached(priority: .userInitiated) { () -> Scanned in
            let repos = FolderTree.repositories(under: root, isCancelled: { Task.isCancelled })
            var branches: [String: String] = [:], keys: [String: String] = [:]
            for repo in repos where repo.depth > 1 && !Task.isCancelled {
                branches[repo.folder.path] = ProjectFolders.branch(atRepo: repo.folder.path)
                keys[repo.folder.path] = ProjectFolders.folderKey(repo.folder.path)
            }
            return Scanned(repos: repos, branches: branches, keys: keys)
        }
        let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard !Task.isCancelled else { return }
        branches.merge(result.branches) { _, new in new }
        keys.merge(result.keys) { _, new in new }
        found = result.repos
        // Las filas nuevas van debajo de las que ya había: el resaltado solo se pone si no había.
        if highlightedIndex == nil { highlightedID = entries.first?.id }
    }

    /// Despliega `path`: la primera vez lista sus subcarpetas (fuera del hilo principal) y lee
    /// sus ramas; después solo vuelve a mostrarlas.
    func expand(_ path: String) {
        if children[path] != nil {
            expanded.insert(path)
            return
        }
        guard !loadingChildren.contains(path) else { return }
        loadingChildren.insert(path)
        Task {
            let listed = await Task.detached(priority: .userInitiated) {
                FolderTree.level(atPath: path)
            }.value
            loadingChildren.remove(path)
            branches.merge(listed.branches) { _, new in new }
            keys.merge(listed.keys) { _, new in new }
            children[path] = listed.folders
            expanded.insert(path)
        }
    }

    func apply(_ result: FolderTree.ArrowResult) {
        switch result {
        case .expand(let path): expand(path)
        case .collapse(let path): expanded.remove(path)
        case .highlight(let path): highlightedID = Self.folderID(path)
        case .nothing: break
        }
    }
}
