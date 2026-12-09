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

    @State private var query = ""
    /// Fila resaltada por id (no por índice): así no salta a otra cuando la lista crece.
    @State private var highlightedID: String?
    @State private var keyMonitor = PaletteKeyMonitor()
    /// Se rellenan una vez al abrir, fuera del hilo principal; hasta entonces `loaded == false`.
    @State private var loaded = false
    @State private var recents: [ProjectFolder] = []
    @State private var folders: [ProjectFolder] = []
    /// Título de la sección de `folders`: la raíz de Ajustes tal como estaba al abrir.
    @State private var rootTitle = ""
    @State private var branches: [String: String] = [:]
    /// Sesiones abiertas por carpeta (`ProjectFolders.folderKey`).
    @State private var openCounts: [String: Int] = [:]
    /// `ProjectFolders.folderKey` de cada carpeta (ruta → clave), calculada al cargar.
    @State private var keys: [String: String] = [:]
    /// Raíz de Ajustes tal como estaba al abrir.
    @State private var root: URL?
    /// Carpetas desplegadas (por ruta) y las hijas ya listadas de cada una. No se guardan al cerrar.
    @State private var expanded: Set<String> = []
    @State private var children: [String: [ProjectFolder]] = [:]
    @State private var loadingChildren: Set<String> = []
    /// Repositorios por debajo de la raíz; `nil` hasta que se buscan, al escribir por primera vez.
    @State private var found: [FoundRepo]?
    @State private var wantsScan = false
    @FocusState private var fieldFocused: Bool

    private static let otherTitle = "Otra carpeta…"
    /// Filas de repositorios encontrados que se pintan como mucho.
    private static let foundLimit = 50

    /// De dónde sale una fila de carpeta.
    private enum Place {
        case recent
        case tree(FolderTreeRow)
        /// Repositorio encontrado más adentro; `parent` es la ruta relativa de su carpeta.
        case found(parent: String)
    }

    private enum Entry: Identifiable {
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

    private nonisolated static func folderID(_ path: String) -> String { "d:" + path }

    // MARK: Datos

    private func matches(_ f: ProjectFolder) -> Bool {
        PaletteSearch.matches(query, fields: [f.name, branches[f.path] ?? ""])
    }

    /// Sin texto se navega por el árbol; con texto se busca.
    private var browsing: Bool { query.isEmpty }

    private var scanning: Bool { wantsScan && found == nil }

    private func key(_ path: String) -> String { keys[path] ?? path }

    private var recentEntries: [Entry] {
        recents.filter(matches).map { .folder($0, key: key($0.path), place: .recent) }
    }

    private var treeRows: [FolderTreeRow] {
        FolderTree.rows(roots: folders, children: children, expanded: expanded)
    }

    /// Navegando, el árbol; buscando, el primer nivel filtrado como una lista plana.
    private var folderEntries: [Entry] {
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
    private var foundMatches: (entries: [Entry], more: Bool) {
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

    private var otherEntries: [Entry] {
        PaletteSearch.matches(query, fields: [Self.otherTitle, "finder", "carpeta"]) ? [.other] : []
    }

    private var entries: [Entry] { recentEntries + folderEntries + foundMatches.entries + otherEntries }

    private var highlightedIndex: Int? {
        highlightedID.flatMap { id in entries.firstIndex { $0.id == id } }
    }

    private func openCount(_ key: String) -> Int { openCounts[key] ?? 0 }

    /// ⌘↵ solo tiene sentido en un repo que ya tiene sesión (el worktree sale de ella).
    private func allowsWorktree(_ entry: Entry?) -> Bool {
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

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
                TextField("Nueva sesión en…", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.chrome(15))
                    .foregroundStyle(Theme.text)
                    .focused($fieldFocused)
                    .accessibilityLabel("Buscar carpeta para la sesión nueva")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.paletteDivider).frame(height: 1) }

            ScrollViewReader { proxy in
                ScrollView { list.padding(8) }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 420)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: highlightedID) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
            }

            HStack(spacing: 14) {
                hint("↵", "abrir")
                if allowsWorktree(highlightedIndex.map { entries[$0] }) {
                    hint("⌘↵", "en un worktree")
                }
                if browsing, treeRows.contains(where: \.isExpandable) {
                    hint("→ ←", "desplegar y plegar")
                }
                hint("esc", "cerrar")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .overlay(alignment: .top) { Rectangle().fill(Theme.paletteDivider).frame(height: 1) }
        }
        .frame(width: 560)
        .background(Theme.paletteBackground, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.paletteBorder))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Text(key).font(Theme.mono(11, .medium)).foregroundStyle(Theme.secondaryText)
            Text(text).font(Theme.chrome(11)).foregroundStyle(Theme.tertiaryText)
        }
    }

    @ViewBuilder
    private var list: some View {
        let recent = recentEntries, others = folderEntries, deeper = foundMatches, extra = otherEntries
        VStack(alignment: .leading, spacing: 0) {
            if !recent.isEmpty {
                sectionTitle("Recientes")
                ForEach(recent) { row($0) }
            }
            if !others.isEmpty {
                sectionTitle(rootTitle).padding(.top, recent.isEmpty ? 0 : 4)
                ForEach(others) { row($0) }
            }
            if !deeper.entries.isEmpty {
                sectionTitle("Más adentro").padding(.top, recent.isEmpty && others.isEmpty ? 0 : 4)
                ForEach(deeper.entries) { row($0) }
                if deeper.more {
                    Text("Hay más repositorios: afina la búsqueda")
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.tertiaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
            }
            if !loaded || (scanning && !browsing) {
                ProgressView().controlSize(.small).padding(10)
            }
            ForEach(extra) { row($0).padding(.top, 4) }
            if loaded && !scanning && recent.isEmpty && others.isEmpty && deeper.entries.isEmpty && extra.isEmpty {
                Text("Sin resultados")
                    .font(Theme.chrome(13))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(10)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.chrome(12))
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ entry: Entry) -> some View {
        let isHighlighted = highlightedID == entry.id
        let treeRow = Self.treeRow(entry)
        return HStack(spacing: 0) {
            Button { activate(entry, worktree: false) } label: {
                HStack(spacing: 10) { rowContent(entry) }
                    // Cada nivel del árbol, un poco más adentro.
                    .padding(.leading, 10 + CGFloat(treeRow?.depth ?? 0) * 18)
                    .padding(.trailing, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isHighlighted ? .isSelected : [])
            if browsing, let treeRow, treeRow.isExpandable {
                disclosure(treeRow)
            }
        }
        .background(isHighlighted ? Theme.paletteHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .id(entry.id)
        .onHover { inside in if inside { highlightedID = entry.id } }
    }

    private static func treeRow(_ entry: Entry) -> FolderTreeRow? {
        if case .folder(_, _, .tree(let row)) = entry { row } else { nil }
    }

    /// Flecha de una carpeta que se puede desplegar: lo mismo que → y ← con el ratón.
    private func disclosure(_ row: FolderTreeRow) -> some View {
        Button {
            apply(row.isExpanded ? .collapse(row.folder.path) : .expand(row.folder.path))
        } label: {
            Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 4)
        .help(row.isExpanded ? "Plegar (←)" : "Desplegar (→)")
        .accessibilityLabel((row.isExpanded ? "Plegar " : "Desplegar ") + row.folder.name)
    }

    @ViewBuilder
    private func rowContent(_ entry: Entry) -> some View {
        switch entry {
        case .folder(let f, let key, let place):
            RepoAvatarView(name: f.name, size: 24)
            Text(f.name)
                .font(Theme.chrome(14, .medium))
                .lineLimit(1)
            if case .found(let parent) = place, !parent.isEmpty {
                Text(parent)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .layoutPriority(-1)
            }
            if browsing, case .tree = place, !f.isGitRepo, children[f.path]?.isEmpty == true {
                Text("sin subcarpetas")
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
            if let branch = branches[f.path] {
                Text(branch)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            let open = openCount(key)
            if open > 0 {
                Text(open == 1 ? "1 abierta" : "\(open) abiertas")
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.accentText)
            }
        case .other:
            Image(systemName: "folder")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(Self.otherTitle)
                .font(Theme.chrome(14))
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
        }
    }

    // MARK: Carga

    /// Todo lo que toca disco, una vez y fuera del hilo principal: recientes que existan,
    /// carpetas de la raíz de Ajustes (sin los repos que ya salen en recientes), ramas leyendo `.git/HEAD` y
    /// cuántas sesiones hay abiertas por carpeta.
    private func load() async {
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
            var counts: [String: Int] = [:]
            for path in sessionPaths { counts[ProjectFolders.folderKey(path), default: 0] += 1 }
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
    private func scan() async {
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
    private func expand(_ path: String) {
        if children[path] != nil {
            expanded.insert(path)
            return
        }
        guard !loadingChildren.contains(path) else { return }
        loadingChildren.insert(path)
        Task {
            struct Listed: Sendable {
                var folders: [ProjectFolder], branches: [String: String], keys: [String: String]
            }
            let listed = await Task.detached(priority: .userInitiated) { () -> Listed in
                let folders = ProjectFolders.list(in: URL(fileURLWithPath: path, isDirectory: true))
                var branches: [String: String] = [:], keys: [String: String] = [:]
                for f in folders {
                    if f.isGitRepo { branches[f.path] = ProjectFolders.branch(atRepo: f.path) }
                    keys[f.path] = ProjectFolders.folderKey(f.path)
                }
                return Listed(folders: folders, branches: branches, keys: keys)
            }.value
            loadingChildren.remove(path)
            branches.merge(listed.branches) { _, new in new }
            keys.merge(listed.keys) { _, new in new }
            children[path] = listed.folders
            expanded.insert(path)
        }
    }

    private func apply(_ result: FolderTree.ArrowResult) {
        switch result {
        case .expand(let path): expand(path)
        case .collapse(let path): expanded.remove(path)
        case .highlight(let path): highlightedID = Self.folderID(path)
        case .nothing: break
        }
    }

    // MARK: Teclado y acciones

    private func handle(_ key: PaletteKeyMonitor.Key) -> Bool {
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

    private func activate(_ entry: Entry, worktree: Bool) {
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

    private func close() {
        actions.window.newSessionOpen = false
    }
}
