import AppKit
import SwiftUI
import TallerCore

/// Buscador de ⌘N: recientes y carpetas de la raíz elegida en Ajustes. ↵ abre una sesión nueva en la carpeta
/// (aunque ya tenga otra), ⌘↵ abre la hoja de worktree si la carpeta es un repo con sesión
/// abierta, esc cierra. La última fila abre el panel del Finder.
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
    @FocusState private var fieldFocused: Bool

    private static let otherTitle = "Otra carpeta…"

    private enum Entry: Identifiable {
        case folder(ProjectFolder, key: String, recent: Bool)
        case other

        var id: String {
            switch self {
            case .folder(let f, _, let recent): (recent ? "r:" : "d:") + f.path
            case .other: "otra"
            }
        }
    }

    // MARK: Datos

    private func matches(_ f: ProjectFolder) -> Bool {
        PaletteSearch.matches(query, fields: [f.name, branches[f.path] ?? ""])
    }

    private var recentEntries: [Entry] {
        recents.filter(matches).map { .folder($0, key: keys[$0.path] ?? $0.path, recent: true) }
    }

    private var folderEntries: [Entry] {
        folders.filter(matches).map { .folder($0, key: keys[$0.path] ?? $0.path, recent: false) }
    }

    private var otherEntries: [Entry] {
        PaletteSearch.matches(query, fields: [Self.otherTitle, "finder", "carpeta"]) ? [.other] : []
    }

    private var entries: [Entry] { recentEntries + folderEntries + otherEntries }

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
        .onChange(of: query) { _, _ in highlightedID = entries.first?.id }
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
        let recent = recentEntries, others = folderEntries, extra = otherEntries
        VStack(alignment: .leading, spacing: 0) {
            if !recent.isEmpty {
                sectionTitle("Recientes")
                ForEach(recent) { row($0) }
            }
            if !others.isEmpty {
                sectionTitle(rootTitle).padding(.top, recent.isEmpty ? 0 : 4)
                ForEach(others) { row($0) }
            }
            if !loaded {
                ProgressView().controlSize(.small).padding(10)
            }
            ForEach(extra) { row($0).padding(.top, 4) }
            if loaded && recent.isEmpty && others.isEmpty && extra.isEmpty {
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
        return Button { activate(entry, worktree: false) } label: {
            HStack(spacing: 10) { rowContent(entry) }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isHighlighted ? Theme.paletteHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(entry.id)
        .onHover { inside in if inside { highlightedID = entry.id } }
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    @ViewBuilder
    private func rowContent(_ entry: Entry) -> some View {
        switch entry {
        case .folder(let f, let key, _):
            RepoAvatarView(name: f.name, size: 24)
            Text(f.name)
                .font(Theme.chrome(14, .medium))
                .lineLimit(1)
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
    /// carpetas de la raíz de Ajustes (sin las que ya salen en recientes), ramas leyendo `.git/HEAD` y
    /// cuántas sesiones hay abiertas por carpeta.
    private func load() async {
        // Se lee en cada apertura: un cambio en Ajustes vale sin reiniciar.
        let root = ProjectFolders.root()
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
            let folders = ProjectFolders.list(in: root).filter { !recentKeys.contains(ProjectFolders.folderKey($0.path)) }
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
