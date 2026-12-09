import AppKit
import SwiftUI
import TallerCore

/// Estado del árbol de proyectos de la barra lateral: qué se ha listado y qué está desplegado.
/// Solo lee del disco, cada nivel al abrirlo y fuera del hilo principal (`FolderTree.level`).
/// Las carpetas desplegadas no se guardan al salir.
@Observable @MainActor
final class ProjectsTreeModel {
    /// Raíz que se está mostrando; `nil` hasta que la sección se abre por primera vez.
    private(set) var root: URL?
    /// El primer nivel ya se ha listado al menos una vez.
    private(set) var loaded = false
    private(set) var roots: [ProjectFolder] = []
    private(set) var children: [String: [ProjectFolder]] = [:]
    private(set) var expanded: Set<String> = []
    private(set) var branches: [String: String] = [:]
    /// `ProjectFolders.folderKey` de cada carpeta listada (ruta → clave).
    private(set) var keys: [String: String] = [:]
    /// Sesiones abiertas por carpeta (clave → cuántas).
    private(set) var openCounts: [String: Int] = [:]

    /// Cambia con la raíz: lo que llegue de una lectura de la raíz anterior se descarta.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var openCountsTask: Task<Void, Never>?

    var rows: [FolderTreeRow] {
        FolderTree.rows(roots: roots, children: children, expanded: expanded)
    }

    func openCount(_ folder: ProjectFolder) -> Int {
        openCounts[keys[folder.path] ?? folder.path] ?? 0
    }

    /// Muestra `root`. Si es otra que la de antes (cambio en Ajustes) empieza de cero; si es la
    /// misma (la sección se reabre) conserva lo desplegado y lo vuelve a listar.
    func show(root: URL) {
        if root != self.root {
            generation += 1
            self.root = root
            loaded = false
            roots = []
            children = [:]
            expanded = []
            branches = [:]
            keys = [:]
        }
        refresh()
    }

    /// Vuelve a listar lo que se ve: las carpetas cambian en el disco sin avisar.
    func refresh() {
        guard let root else { return }
        reload(SidebarProjects.pathsToRefresh(root: root.path, rows: rows))
    }

    /// Despliega o pliega una carpeta. Al desplegarla se lista siempre: la primera vez sale
    /// cuando llega la lista; después sale al momento con lo que había y se pone al día.
    func toggle(_ path: String) {
        if expanded.contains(path) {
            expanded.remove(path)
        } else {
            expanded.insert(path)
            reload([path])
        }
    }

    /// Recuenta las sesiones abiertas por carpeta. La clave resuelve symlinks: fuera del hilo principal.
    func updateOpenCounts(sessionPaths: [String]) {
        openCountsTask?.cancel()
        openCountsTask = Task {
            let counts = await Task.detached(priority: .utility) {
                ProjectFolders.openCounts(sessionPaths)
            }.value
            guard !Task.isCancelled else { return }
            openCounts = counts
        }
    }

    private func reload(_ paths: [String]) {
        guard let root else { return }
        let generation = generation
        Task {
            let levels = await Task.detached(priority: .userInitiated) {
                paths.map { ($0, FolderTree.level(atPath: $0)) }
            }.value
            guard generation == self.generation else { return }
            for (path, level) in levels {
                if path == root.path {
                    roots = level.folders
                    loaded = true
                } else {
                    children[path] = level.folders
                }
                // La rama de cada carpeta del nivel se sustituye, también si ha dejado de ser un repo.
                for folder in level.folders { branches[folder.path] = level.branches[folder.path] }
                keys.merge(level.keys) { _, new in new }
            }
        }
    }
}

/// Sección de proyectos de la barra lateral, debajo de las sesiones: el árbol de carpetas de la
/// raíz elegida en Ajustes, el mismo que ⌘N. Plegada por defecto; plegada no lee nada del disco.
///
/// Un clic despliega o pliega una carpeta. Abrir una sesión pide un gesto que no se hace sin
/// querer: doble clic sobre un repo, el botón + que sale al pasar el ratón o el menú contextual.
/// Un clic sencillo sobre un repo que ya tiene sesión abierta va a ella.
struct ProjectsSection: View {
    let model: AppModel
    let actions: AppActions

    @AppStorage(SidebarProjects.expandedKey) private var isOpen = false
    @AppStorage(ProjectFolders.rootKey) private var storedRoot = ""
    @State private var tree = ProjectsTreeModel()
    @State private var headerHovering = false

    private var root: URL { ProjectFolders.root(stored: storedRoot) }

    /// Qué hay que cargar: cambia al abrir o plegar la sección y al elegir otra raíz en Ajustes.
    private struct LoadTrigger: Equatable {
        var isOpen: Bool
        var root: URL
    }

    /// Sesiones que hay que contar: vacío con la sección plegada.
    private var sessionPaths: [String] {
        isOpen ? model.sessions.map(\.record.path) : []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            if isOpen {
                content
            }
        }
        .task(id: LoadTrigger(isOpen: isOpen, root: root)) {
            if isOpen { tree.show(root: root) }
        }
        .onChange(of: sessionPaths, initial: true) { _, paths in
            tree.updateOpenCounts(sessionPaths: paths)
        }
        // Al volver a Taller (tras clonar o mover algo fuera) se pone al día lo que se ve.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if isOpen { tree.refresh() }
        }
    }

    // MARK: Cabecera

    private var header: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 10)
                    .accessibilityHidden(true)
                Text(ProjectFolders.displayPath(root))
                    .lineLimit(1)
                    // Si no cabe se corta por el principio: lo que distingue la carpeta es el final.
                    .truncationMode(.head)
                Spacer(minLength: 0)
            }
            .font(Theme.chrome(11, .semibold))
            .foregroundStyle(headerHovering ? Theme.secondaryText : Theme.tertiaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { headerHovering = $0 }
        .help(isOpen ? "Ocultar las carpetas de \(root.path)" : "Mostrar las carpetas de \(root.path)")
        .accessibilityLabel("Proyectos en \(ProjectFolders.displayPath(root))")
        .accessibilityValue(isOpen ? "desplegada" : "plegada")
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: Árbol

    @ViewBuilder
    private var content: some View {
        let rows = tree.rows
        if !tree.loaded {
            ProgressView()
                .controlSize(.small)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        } else if rows.isEmpty {
            Text("Sin carpetas")
                .font(Theme.chrome(12))
                .foregroundStyle(Theme.tertiaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .help("\(root.path) no existe o no tiene subcarpetas. Se elige en Ajustes › Carpeta de proyectos.")
        } else {
            ForEach(rows, id: \.folder.path) { row in
                ProjectTreeRow(
                    row: row,
                    branch: tree.branches[row.folder.path],
                    openSessions: tree.openCount(row.folder),
                    onClick: { click(row) },
                    onOpen: { open(row.folder) },
                    onGoToSession: { goToSession(row.folder) },
                    onReveal: { reveal(row.folder) }
                )
            }
        }
    }

    // MARK: Acciones

    private func click(_ row: FolderTreeRow) {
        switch SidebarProjects.click(on: row, openSessions: tree.openCount(row.folder)) {
        case .toggle: tree.toggle(row.folder.path)
        case .goToSession: goToSession(row.folder)
        case .nothing: break
        }
    }

    /// Sesión nueva en la carpeta, igual que ↵ en ⌘N: se apunta en recientes y recibe el teclado.
    private func open(_ folder: ProjectFolder) {
        actions.openProject(URL(fileURLWithPath: folder.path, isDirectory: true))
    }

    private func goToSession(_ folder: ProjectFolder) {
        if let id = model.firstSession(atPath: folder.path) { actions.select(id) }
    }

    private func reveal(_ folder: ProjectFolder) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path, isDirectory: true)])
    }
}

/// Fila del árbol de proyectos: sangría por nivel, flecha en las carpetas que se despliegan,
/// icono y nombre, y la rama de los repos si cabe. Al pasar el ratón, el botón + de sesión nueva.
private struct ProjectTreeRow: View {
    let row: FolderTreeRow
    let branch: String?
    let openSessions: Int
    let onClick: () -> Void
    let onOpen: () -> Void
    let onGoToSession: () -> Void
    let onReveal: () -> Void

    @State private var hovering = false

    private var folder: ProjectFolder { row.folder }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 10)
                .opacity(row.isExpandable ? 1 : 0)
                .accessibilityHidden(true)
            RepoAvatarView(name: folder.name, size: 18)
            label
            Spacer(minLength: 0)
            if hovering {
                newSessionButton
            } else if openSessions > 0 {
                StatusDot(color: Theme.accent)
                    .padding(.trailing, 5)
            }
        }
        .padding(.leading, 8 + CGFloat(SidebarProjects.indent(depth: row.depth)))
        .padding(.trailing, 4)
        .frame(height: 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovering ? Theme.hoverFill : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
        .modifier(RowClicks(doubleClickOpens: SidebarProjects.doubleClickOpensSession(row), onClick: onClick, onOpen: onOpen))
        .contextMenu {
            Button("Nueva sesión aquí", action: onOpen)
            if openSessions > 0 {
                Button("Ir a la sesión abierta", action: onGoToSession)
            }
            Divider()
            Button("Mostrar en Finder", action: onReveal)
        }
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { activate() }
        .accessibilityAction(named: "Nueva sesión aquí") { onOpen() }
    }

    /// Clics de la fila. En un repo el doble clic abre la sesión (y el sencillo espera a saber
    /// que no es doble, como en el panel de cambios); en una carpeta solo hay clic sencillo, así
    /// desplegar no tiene esa espera.
    private struct RowClicks: ViewModifier {
        let doubleClickOpens: Bool
        let onClick: () -> Void
        let onOpen: () -> Void

        func body(content: Content) -> some View {
            if doubleClickOpens {
                content
                    .onTapGesture(count: 2, perform: onOpen)
                    .onTapGesture(perform: onClick)
            } else {
                content.onTapGesture(perform: onClick)
            }
        }
    }

    /// Lo que hace VoiceOver al activar la fila: en un repo sin sesión, abrirla.
    private func activate() {
        if SidebarProjects.click(on: row, openSessions: openSessions) == .nothing, folder.isGitRepo {
            onOpen()
        } else {
            onClick()
        }
    }

    /// El nombre y, solo si caben los dos enteros, la rama; si no, el nombre recortado.
    @ViewBuilder
    private var label: some View {
        if let branch {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    name.fixedSize()
                    Text(branch)
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
                name
            }
        } else {
            name
        }
    }

    private var name: some View {
        Text(folder.name)
            .font(Theme.chrome(13))
            .foregroundStyle(isEmptyFolder ? Theme.tertiaryText : Theme.text)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    /// Carpeta que no es un repo y no tiene nada que desplegar.
    private var isEmptyFolder: Bool { !folder.isGitRepo && !row.isExpandable }

    private var newSessionButton: some View {
        Button {
            // El segundo clic de un doble clic no abre otra sesión.
            if (NSApp.currentEvent?.clickCount ?? 1) <= 1 { onOpen() }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
                .hoverHighlight(cornerRadius: 5)
        }
        .buttonStyle(.plain)
        .help("Nueva sesión en \(folder.name)")
        .accessibilityHidden(true)
    }

    private var openText: String? {
        switch openSessions {
        case 0: nil
        case 1: "1 sesión abierta"
        default: "\(openSessions) sesiones abiertas"
        }
    }

    private var helpText: String {
        var lines = [folder.path]
        if let branch { lines.append("Rama \(branch)") }
        if let openText { lines.append(openText) }
        if folder.isGitRepo {
            lines.append(openSessions > 0 ? "Clic: ir a la sesión · doble clic: sesión nueva" : "Doble clic: sesión nueva")
        } else if !row.isExpandable {
            lines.append("Sin subcarpetas")
        }
        return lines.joined(separator: "\n")
    }

    private var accessibilityText: String {
        var parts = [folder.name]
        if folder.isGitRepo {
            parts.append(branch.map { "repositorio en la rama \($0)" } ?? "repositorio")
        } else if row.isExpandable {
            parts.append(row.isExpanded ? "carpeta desplegada" : "carpeta plegada")
        } else {
            parts.append("carpeta sin subcarpetas")
        }
        if let openText { parts.append(openText) }
        parts.append("nivel \(row.depth + 1)")
        return parts.joined(separator: ", ")
    }
}
