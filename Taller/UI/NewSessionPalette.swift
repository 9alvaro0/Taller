import AppKit
import SwiftUI
import TallerCore

/// Buscador de ⌘N: recientes y carpetas de la raíz elegida en Ajustes. ↵ abre una sesión nueva en la carpeta
/// (aunque ya tenga otra), ⌘↵ abre la hoja de worktree si la carpeta es un repo con sesión
/// abierta, esc cierra. La última fila abre el panel del Finder.
///
/// Sin texto, las carpetas de la raíz son un árbol: → despliega la que no es un repo y ← la
/// pliega (`FolderTree`); cada nivel se lista al abrirlo. Con texto, además del primer nivel
/// salen los repositorios que haya más adentro (`FolderTree.repositories`), que se buscan una
/// vez, al empezar a escribir.
struct NewSessionPalette: View {
    let model: AppModel
    let actions: AppActions

    @State var query = ""
    /// Fila resaltada por id (no por índice): así no salta a otra cuando la lista crece.
    @State var highlightedID: String?
    @State var keyMonitor = PaletteKeyMonitor()
    /// Se rellenan una vez al abrir, fuera del hilo principal; hasta entonces `loaded == false`.
    @State var loaded = false
    @State var recents: [ProjectFolder] = []
    @State var folders: [ProjectFolder] = []
    /// Título de la sección de `folders`: la raíz de Ajustes tal como estaba al abrir.
    @State var rootTitle = ""
    @State var branches: [String: String] = [:]
    /// Sesiones abiertas por carpeta (`ProjectFolders.folderKey`).
    @State var openCounts: [String: Int] = [:]
    /// `ProjectFolders.folderKey` de cada carpeta (ruta → clave), calculada al cargar.
    @State var keys: [String: String] = [:]
    /// Raíz de Ajustes tal como estaba al abrir.
    @State var root: URL?
    /// Carpetas desplegadas (por ruta) y las hijas ya listadas de cada una. No se guardan al cerrar.
    @State var expanded: Set<String> = []
    @State var children: [String: [ProjectFolder]] = [:]
    @State var loadingChildren: Set<String> = []
    /// Repositorios por debajo de la raíz; `nil` hasta que se buscan, al escribir por primera vez.
    @State var found: [FoundRepo]?
    @State var wantsScan = false
    @FocusState var fieldFocused: Bool

    static let otherTitle = "Otra carpeta…"
    /// Filas de repositorios encontrados que se pintan como mucho.
    static let foundLimit = 50

    /// De dónde sale una fila de carpeta.
    enum Place {
        case recent
        case tree(FolderTreeRow)
        /// Repositorio encontrado más adentro; `parent` es la ruta relativa de su carpeta.
        case found(parent: String)
    }

    enum Entry: Identifiable {
        case folder(ProjectFolder, key: String, place: Place)
        case other

        var id: String {
            switch self {
            case .folder(let f, _, .recent): "r:" + f.path
            case .folder(let f, _, _): NewSessionPalette.folderID(f.path)
            case .other: "otra"
            }
        }
    }

    nonisolated static func folderID(_ path: String) -> String { "d:" + path }

    // MARK: Datos

    func matches(_ f: ProjectFolder) -> Bool {
        PaletteSearch.matches(query, fields: [f.name, branches[f.path] ?? ""])
    }

    /// Sin texto se navega por el árbol; con texto se busca.
    var browsing: Bool { query.isEmpty }

    var scanning: Bool { wantsScan && found == nil }

    func key(_ path: String) -> String { keys[path] ?? path }

    var recentEntries: [Entry] {
        recents.filter(matches).map { .folder($0, key: key($0.path), place: .recent) }
    }

    var treeRows: [FolderTreeRow] {
        FolderTree.rows(roots: folders, children: children, expanded: expanded)
    }

    /// Navegando, el árbol; buscando, el primer nivel filtrado como una lista plana.
    var folderEntries: [Entry] {
        if browsing {
            return treeRows.map { .folder($0.folder, key: key($0.folder.path), place: .tree($0)) }
        }
        // Una carpeta reciente que sigue en el árbol para poder desplegarla no se repite al buscar.
        let recentKeys = Set(recents.map { key($0.path) })
        return folders.filter { matches($0) && !recentKeys.contains(key($0.path)) }.map {
            let row = FolderTreeRow(folder: $0, depth: 0, isExpandable: false, isExpanded: false)
            return .folder($0, key: key($0.path), place: .tree(row))
        }
    }

    /// Repositorios de más adentro que coinciden con el texto (nombre, ruta relativa o rama),
    /// sin los que ya salen en recientes. `more` si hay más de los que se pintan.
    var foundMatches: (entries: [Entry], more: Bool) {
        guard !browsing, let found else { return ([], false) }
        let recentKeys = Set(recents.map { key($0.path) })
        let matching = found.lazy.filter { repo in
            repo.depth > 1
                && !recentKeys.contains(key(repo.folder.path))
                && PaletteSearch.matches(query, fields: [repo.folder.name, repo.parent, branches[repo.folder.path] ?? ""])
        }
        let shown = Array(matching.prefix(Self.foundLimit + 1))
        let entries = shown.prefix(Self.foundLimit).map { repo in
            Entry.folder(repo.folder, key: key(repo.folder.path), place: .found(parent: repo.parent))
        }
        return (Array(entries), shown.count > Self.foundLimit)
    }

    var otherEntries: [Entry] {
        PaletteSearch.matches(query, fields: [Self.otherTitle, "finder", "carpeta"]) ? [.other] : []
    }

    var entries: [Entry] { recentEntries + folderEntries + foundMatches.entries + otherEntries }

    var highlightedIndex: Int? {
        highlightedID.flatMap { id in entries.firstIndex { $0.id == id } }
    }

    func openCount(_ key: String) -> Int { openCounts[key] ?? 0 }

    /// ⌘↵ solo tiene sentido en un repo que ya tiene sesión (el worktree sale de ella).
    func allowsWorktree(_ entry: Entry?) -> Bool {
        guard case .folder(let f, let key, _)? = entry else { return false }
        return f.isGitRepo && openCount(key) > 0
    }

    // MARK: Vista

    var body: some View {
        ZStack(alignment: .top) {
            Theme.scrim
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .accessibilityHidden(true)
            card
                .padding(.top, 120)
                .padding(.horizontal, 16)
        }
        .onAppear {
            fieldFocused = true
            keyMonitor.start(window: actions.window.mainWindowRef ?? NSApp.keyWindow, handle)
        }
        .onDisappear { keyMonitor.stop() }
        .task { await load() }
        .task(id: wantsScan) { await scan() }
        .onChange(of: query) { _, new in
            if !new.isEmpty { wantsScan = true }
            highlightedID = entries.first?.id
        }
    }

    // MARK: Teclado y acciones

    func handle(_ key: PaletteKeyMonitor.Key) -> Bool {
        let list = entries
        switch key {
        case .up:
            highlightedID = PaletteSearch.step(from: highlightedIndex, by: -1, count: list.count).map { list[$0].id }
        case .down:
            highlightedID = PaletteSearch.step(from: highlightedIndex, by: 1, count: list.count).map { list[$0].id }
        case .enter:
            // Hasta que carguen las carpetas no se abre nada: un ↵ rápido no debe caer en "Otra carpeta…".
            if loaded, let i = highlightedIndex { activate(list[i], worktree: false) }
        case .commandEnter:
            if loaded, let i = highlightedIndex, allowsWorktree(list[i]) {
                activate(list[i], worktree: true)
            } else {
                NSSound.beep()
            }
        case .right, .left:
            // Con texto, las flechas son del campo (mueven el cursor); sin texto, del árbol.
            guard browsing else { return false }
            let rows = treeRows
            let index = rows.firstIndex { Self.folderID($0.folder.path) == highlightedID }
            apply(key == .right ? FolderTree.right(at: index, in: rows) : FolderTree.left(at: index, in: rows))
        case .escape:
            close()
        }
        return true
    }

    func activate(_ entry: Entry, worktree: Bool) {
        keyMonitor.stop()
        switch entry {
        case .folder(let f, _, _):
            if worktree, let source = model.firstSession(atPath: f.path) {
                actions.window.newSessionOpen = false
                actions.newWorktree(from: source)
            } else {
                actions.openProject(URL(fileURLWithPath: f.path, isDirectory: true))
            }
        case .other:
            actions.openOtherFolder()
        }
    }

    func close() {
        actions.window.newSessionOpen = false
    }
}
