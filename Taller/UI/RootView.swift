import AppKit
import SwiftUI
import TallerCore

/// Estado de la ventana que no se persiste: panel con foco, ⌘K y cierre pendiente.
@Observable @MainActor
final class WindowState {
    enum Pane { case primary, secondary }

    var focusedPane: Pane = .primary
    var paletteOpen = false
    /// Panel de cambios (⌘⇧D) a la derecha, con la sesión con foco.
    var changesOpen = false
    @ObservationIgnored let changes = ChangesModel()
    /// Buscador de ⌘N abierto.
    var newSessionOpen = false
    /// Estadísticas (⌘⇧U) en lugar de las terminales. Siguen vivas debajo, sin teclado.
    var statsOpen = false

    // MARK: ⌘F

    enum FindStep { case up, down }
    /// La barra de búsqueda está abierta sobre el panel con foco.
    var findOpen = false
    var findQuery = ""
    /// ⌘G / ⌘⇧G desde el menú: la barra lo recoge y lo vuelve a poner a `nil`.
    var findStep: FindStep?
    /// Cambia para pedir que la barra (ya abierta) recupere el foco con ⌘F.
    var findFocusRequest = 0
    /// El campo de la barra tiene el teclado. Solo entonces lo pierde la terminal: con un clic
    /// en la terminal el campo lo suelta y la terminal lo recupera, con la barra aún abierta.
    var findFieldFocused = false
    /// Sesión que espera confirmación para cerrarse (está trabajando).
    var pendingClose: UUID?
    /// Sesión cuyos argumentos de Claude Code se están editando (hoja abierta).
    var editingArguments: UUID?
    /// Sesión a la que se está poniendo nombre (hoja abierta).
    var renaming: UUID?
    /// Sesión desde cuyo repo se va a crear un worktree (hoja abierta).
    var worktreeSource: UUID?
    /// Sesión de cuya carpeta se elige una conversación que retomar (hoja abierta).
    var resumeSource: UUID?
    /// Sesión de worktree que espera confirmación para eliminarse.
    var pendingWorktreeRemoval: UUID?
    /// Error que mostrar en una alerta (git, worktrees).
    var errorMessage: String?
    /// La ventana principal está en pantalla. Solo para habilitar menús: las acciones
    /// comprueban `mainWindowIsVisible`, que mira la ventana en el momento.
    private(set) var isVisible = false
    /// Visible y además no minimizada ni tapada del todo por otras ventanas. Lo usa el
    /// reproductor para no consultar a Spotify cuando nadie lo ve.
    private(set) var isOnScreen = false

    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    /// La ventana principal, para atar a ella los monitores de teclado de ⌘K y ⌘N (no a la ventana
    /// clave, que puede ser Ajustes o no existir aún si la app no está activa).
    var mainWindowRef: NSWindow? { mainWindow }

    /// Consulta directa a la ventana: con ella cerrada (o liberada) es `false`.
    var mainWindowIsVisible: Bool { mainWindow?.isVisible == true }

    /// `window` es la ventana principal de Taller.
    func isMainWindow(_ window: NSWindow?) -> Bool {
        guard let window, let mainWindow else { return false }
        return window === mainWindow
    }

    /// Lo llama `MainWindowAccessor` cuando la vista raíz entra en su ventana.
    func attach(_ window: NSWindow) {
        if window !== mainWindow {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            mainWindow = window
            let names: [Notification.Name] = [
                NSWindow.willCloseNotification, NSWindow.didBecomeKeyNotification,
                NSWindow.didBecomeMainNotification, NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification, NSWindow.didChangeOcclusionStateNotification,
            ]
            for name in names {
                observers.append(NotificationCenter.default.addObserver(
                    forName: name, object: window, queue: .main
                ) { [weak self] note in
                    // Al avisar de que se cierra, la ventana aún dice que es visible.
                    let closing = note.name == NSWindow.willCloseNotification
                    MainActor.assumeIsolated { self?.refreshVisibility(closing: closing) }
                })
            }
        }
        refreshVisibility()
    }

    func refreshVisibility(closing: Bool = false) {
        let visible = !closing && mainWindowIsVisible
        if isVisible != visible { isVisible = visible }
        let onScreen = visible && mainWindow.map { !$0.isMiniaturized && $0.occlusionState.contains(.visible) } == true
        if isOnScreen != onScreen { isOnScreen = onScreen }
    }
}

/// Entrega a `WindowState` la ventana que contiene la vista raíz.
struct MainWindowAccessor: NSViewRepresentable {
    let windowState: WindowState

    func makeNSView(context: Context) -> AccessorView {
        let view = AccessorView()
        view.onWindow = { [windowState] window in windowState.attach(window) }
        return view
    }

    func updateNSView(_ nsView: AccessorView, context: Context) {}

    final class AccessorView: NSView {
        var onWindow: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // Fuera de la actualización de SwiftUI: `attach` cambia estado observado.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onWindow?(window) }
            }
        }
    }
}

/// Acciones compartidas por los menús, los atajos, la barra lateral, la barra superior y ⌘K.
@MainActor
struct AppActions {
    let model: AppModel
    let window: WindowState

    /// Sesión del panel con foco.
    var focusedID: UUID? {
        window.focusedPane == .secondary && model.isSplit ? model.secondaryID : model.selectedID
    }

    var focused: SessionModel? { focusedID.flatMap(model.session) }

    /// Cierra ⌘K y el buscador de ⌘N: cualquier acción que cambie lo que hay debajo los cierra,
    /// para que su monitor de teclado no se quede con ↑↓↵esc de otro campo.
    func dismissOverlays() {
        window.paletteOpen = false
        window.newSessionOpen = false
    }

    func select(_ id: UUID) {
        model.select(id)
        window.focusedPane = .primary
        window.statsOpen = false
        dismissOverlays()
        // Al cambiar de sesión lo normal es escribirle a Claude, no seguir buscando.
        window.findOpen = false
    }

    /// ⌘1…⌘9. Con la ventana cerrada, la vuelve a mostrar y luego selecciona.
    func selectNumber(_ n: Int) {
        guard let s = model.sessions.first(where: { model.shortcutNumber(for: $0.id) == n }) else { return }
        showWindowIfHidden()
        select(s.id)
    }

    /// Con la ventana cerrada (botón rojo) las sesiones siguen vivas pero no se ven: nada
    /// que cierre o cambie lo que el usuario no ve debe actuar entonces.
    private var windowIsVisible: Bool { window.mainWindowIsVisible }

    /// Abre la hoja de argumentos de Claude Code de la sesión.
    func editArguments(_ id: UUID) {
        guard windowIsVisible else { return }
        dismissOverlays()
        window.findOpen = false
        window.editingArguments = id
    }

    /// Abre la hoja para ponerle nombre a la sesión.
    func rename(_ id: UUID) {
        guard windowIsVisible else { return }
        dismissOverlays()
        window.findOpen = false
        window.renaming = id
    }

    /// ⌘F: abre la barra de búsqueda del panel con foco (o le devuelve el foco si ya está).
    func openFind() {
        guard windowIsVisible, focused?.terminal != nil else { return }
        dismissOverlays()
        if window.findOpen {
            window.findFocusRequest &+= 1
        } else {
            window.findOpen = true
        }
    }

    /// ⌘G (más arriba) y ⌘⇧G (más abajo). Abre la barra si estaba cerrada.
    func findAgain(_ step: WindowState.FindStep) {
        guard windowIsVisible, focused?.terminal != nil else { return }
        if !window.findOpen {
            openFind()
            return
        }
        window.findStep = step
    }

    /// esc o la ✕ de la barra: la cierra y la terminal recupera el teclado.
    func closeFind() {
        window.findOpen = false
    }

    /// ⌘⇧A: salta a la siguiente sesión que espera respuesta (tras la del panel con foco).
    /// Si está en el panel derecho, solo le da el foco; si no, la abre en el principal.
    func selectNextWaiting() {
        guard let id = model.nextWaiting(after: focusedID) else { return }
        showWindowIfHidden()
        dismissOverlays()
        if model.isSplit && model.secondaryID == id {
            window.findOpen = false
            window.focusedPane = .secondary
        } else {
            select(id)
        }
    }

    /// Muestra la ventana si estaba cerrada. Devuelve `true` si estaba cerrada.
    @discardableResult
    private func showWindowIfHidden() -> Bool {
        guard !windowIsVisible else { return false }
        AppDelegate.showMainWindow()
        return true
    }

    /// ⌘N: abre el buscador de carpetas (recientes y la carpeta de proyectos de Ajustes). Con la ventana cerrada, la
    /// muestra y lo abre en la siguiente vuelta del bucle, cuando ya es la ventana clave.
    func newSession() {
        window.paletteOpen = false
        window.findOpen = false
        showWindowIfHidden()
        // En la siguiente vuelta: con la ventana ya clave y ⌘K (y su monitor de teclado) cerrado.
        let window = window
        DispatchQueue.main.async {
            MainActor.assumeIsolated { window.newSessionOpen = true }
        }
    }

    /// Abre una sesión nueva en la carpeta elegida en el buscador.
    func openProject(_ url: URL) {
        window.newSessionOpen = false
        model.openFolder(url)
        window.focusedPane = .primary
    }

    /// "Otra carpeta…": el panel del Finder, en la siguiente vuelta del bucle, cuando el buscador
    /// ya se ha cerrado y quitado su monitor de teclado.
    func openOtherFolder() {
        window.newSessionOpen = false
        DispatchQueue.main.async {
            MainActor.assumeIsolated { runOpenPanel() }
        }
    }

    private func runOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Abrir"
        panel.message = "Elige la carpeta del repositorio"
        panel.directoryURL = ProjectFolders.root()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        showWindowIfHidden()
        model.openFolder(url)
        window.focusedPane = .primary
    }

    /// ⌘D. Con una sola sesión o con la ventana cerrada no hace nada.
    func toggleSplit() {
        guard windowIsVisible else { return }
        dismissOverlays()
        guard model.splitActionTitle != nil else { return }
        model.toggleSplit()
        if !model.isSplit { window.focusedPane = .primary }
    }

    /// ⌘K. Con la ventana cerrada, la muestra y abre ⌘K en la siguiente vuelta del bucle,
    /// cuando ya es la ventana clave (el monitor de teclado de ⌘K se ata a ella).
    func togglePalette() {
        if showWindowIfHidden() {
            let window = window
            DispatchQueue.main.async {
                MainActor.assumeIsolated { window.paletteOpen = true }
            }
            return
        }
        window.paletteOpen.toggle()
        if window.paletteOpen {
            window.findOpen = false
            window.newSessionOpen = false
        }
    }

    /// ⌘[ y ⌘].
    func focus(_ pane: WindowState.Pane) {
        guard pane == .primary || model.isSplit else { return }
        // La barra de búsqueda es del panel con foco: cambiar de panel la cierra.
        if pane != window.focusedPane { window.findOpen = false }
        window.focusedPane = pane
    }

    /// ⌘W: cierra la sesión con foco; si está trabajando, pide confirmación.
    /// Solo si la ventana clave es la principal y está visible; con otra ventana delante
    /// (Ajustes, por ejemplo) hace el cierre normal de esa ventana.
    func closeFocused() {
        let key = NSApp.keyWindow
        switch SessionLayout.closeCommand(
            mainVisible: windowIsVisible,
            keyIsMain: window.isMainWindow(key),
            hasKeyWindow: key != nil
        ) {
        case .closeSession:
            if window.paletteOpen || window.newSessionOpen {
                window.paletteOpen = false
                window.newSessionOpen = false
                return
            }
            guard let id = focusedID else { return }
            requestClose(id)
        case .closeKeyWindow:
            key?.performClose(nil)
        case .nothing:
            break
        }
    }

    /// Nunca cierra nada con la ventana cerrada.
    func requestClose(_ id: UUID) {
        guard windowIsVisible else { return }
        if model.requestClose(id) {
            window.pendingClose = id
        } else {
            close(id)
        }
    }

    func close(_ id: UUID) {
        guard windowIsVisible else { return }
        if id == focusedID { window.findOpen = false }
        model.close(id)
        if !model.isSplit { window.focusedPane = .primary }
    }

    // MARK: Shell auxiliar, prompts y worktrees

    /// ⌘J: muestra u oculta la shell auxiliar de la sesión con foco.
    func toggleAuxShell() {
        guard windowIsVisible, let id = focusedID, let s = model.session(id), s.terminal != nil else { return }
        dismissOverlays()
        window.findOpen = false
        model.toggleAuxShell(id)
    }

    func canSendPrompt(to session: SessionModel) -> Bool {
        model.canSendPrompt(to: session)
    }

    func canSendCommand(to session: SessionModel) -> Bool {
        model.canSendCommand(to: session)
    }

    /// Envía una orden de contexto a una sesión concreta (la que mostraba el menú o el diálogo),
    /// no a la que tenga el foco al pulsar: entre medias el foco puede haber cambiado.
    func sendCommand(_ command: String, to id: UUID) {
        dismissOverlays()
        model.sendCommand(command, to: id)
    }

    /// Envía un prompt rápido de ⌘K a la sesión con foco.
    func sendPrompt(_ text: String) {
        dismissOverlays()
        guard let id = focusedID else { return }
        model.sendPrompt(text, to: id)
    }

    /// Abre la hoja para crear un worktree del repo de la sesión.
    func newWorktree(from id: UUID) {
        guard windowIsVisible else { return }
        dismissOverlays()
        window.findOpen = false
        window.worktreeSource = id
    }

    /// Abre la hoja para retomar una conversación antigua de la carpeta de la sesión.
    func resumeConversation(from id: UUID) {
        guard windowIsVisible, model.session(id) != nil else { return }
        dismissOverlays()
        window.findOpen = false
        window.resumeSource = id
    }

    /// Pide confirmación para cerrar la sesión y quitar su worktree.
    func requestRemoveWorktree(_ id: UUID) {
        guard windowIsVisible, model.session(id)?.git?.isLinkedWorktree == true else { return }
        window.pendingWorktreeRemoval = id
    }

    func removeWorktree(_ id: UUID) {
        guard windowIsVisible else { return }
        if id == focusedID { window.findOpen = false }
        let window = window
        let model = model
        Task { @MainActor in
            if let error = await model.removeWorktree(id) { window.errorMessage = error }
            if !model.isSplit { window.focusedPane = .primary }
        }
    }

    func openInXcode(_ session: SessionModel) {
        guard let url = session.xcodeProject else { return }
        NSWorkspace.shared.open(url)
    }

    func openInFinder(_ session: SessionModel) {
        NSWorkspace.shared.open(URL(fileURLWithPath: session.record.path, isDirectory: true))
    }

    /// ⌘⇧D o clic en el resumen de cambios de la barra superior.
    func toggleChanges() {
        guard windowIsVisible else { return }
        window.changesOpen.toggle()
    }

    /// Estadísticas en la ventana principal, en lugar de las terminales. Con la ventana
    /// cerrada, la vuelve a mostrar.
    func showStats() {
        showWindowIfHidden()
        dismissOverlays()
        window.findOpen = false
        window.changesOpen = false
        window.statsOpen = true
    }

    /// Vuelve a las terminales.
    func closeStats() {
        window.statsOpen = false
    }

    /// ⌘⇧U y clic en «Hoy N».
    func toggleStats() {
        if window.statsOpen && windowIsVisible { closeStats() } else { showStats() }
    }
}

/// Raíz de la ventana: barra lateral, barra superior, paneles y ⌘K.
struct RootView: View {
    let model: AppModel
    let window: WindowState
    let player: PlayerModel
    @Environment(\.openWindow) private var openWindow

    private var actions: AppActions { AppActions(model: model, window: window) }

    private struct ChangesTrigger: Equatable {
        let id: UUID
        let gitChecks: Int
    }

    /// `nil` con el panel cerrado: así no se pregunta a git por nada que no se ve.
    private var changesTrigger: ChangesTrigger? {
        guard window.changesOpen, let focused = actions.focused else { return nil }
        return ChangesTrigger(id: focused.id, gitChecks: focused.gitChecks)
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            if let focused = actions.focused {
                SessionToolbar(session: focused, isSplit: model.isSplit,
                               sessionCount: model.sessions.count, actions: actions)
            } else {
                Color.clear.frame(height: Theme.toolbarHeight)
            }
            Rectangle().fill(Theme.border).frame(height: 1)
            PaneArea(model: model, window: window, actions: actions)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Encima y no en lugar de las terminales: quitarlas o esconderlas cambiaría el tamaño
        // de su PTY. Mientras tanto no tienen el teclado (`PaneArea`).
        .overlay {
            if window.statsOpen {
                StatsPage(stats: model.usageStats, app: model, actions: actions)
            }
        }
    }

    private func changesPanel(_ session: SessionModel) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(width: 1)
            ChangesPanel(session: session, changes: window.changes) {
                window.changesOpen = false
            }
        }
    }

    /// Ancho mínimo que se deja a las terminales al abrir el panel de cambios. Si no cabe a su
    /// lado, el panel se superpone por la derecha en vez de estrecharlas.
    private static let minimumPaneWidth: CGFloat = 520

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, actions: actions, player: player)
                .frame(width: Theme.sidebarWidth)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Theme.border).frame(width: 1)
                }

            GeometryReader { proxy in
                let panelSession = window.changesOpen ? actions.focused : nil
                let beside = proxy.size.width - ChangesPanel.width - 1 >= Self.minimumPaneWidth
                HStack(spacing: 0) {
                    mainColumn
                    if let panelSession, beside {
                        changesPanel(panelSession)
                    }
                }
                .overlay(alignment: .trailing) {
                    if let panelSession, !beside {
                        changesPanel(panelSession)
                            .shadow(color: .black.opacity(0.25), radius: 12, x: -2)
                    }
                }
            }
        }
        // Panel de cambios: sigue a la sesión con foco y se recarga cuando cambia su estado de git.
        .onChange(of: changesTrigger, initial: true) { _, trigger in
            guard let trigger, let focused = actions.focused else { return }
            window.changes.show(sessionID: trigger.id, path: focused.record.path)
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .overlay {
            if window.paletteOpen {
                CommandPalette(model: model, actions: actions)
            } else if window.newSessionOpen {
                NewSessionPalette(model: model, actions: actions)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(MainWindowAccessor(windowState: window))
        .onAppear {
            let open = openWindow
            AppDelegate.openMainWindow = { open(id: "main") }
            window.refreshVisibility()
        }
        .onDisappear {
            window.refreshVisibility(closing: true)
        }
        .onChange(of: window.isOnScreen, initial: true) { _, onScreen in
            player.setOnScreen(onScreen)
        }
        .onChange(of: model.isSplit) { _, isSplit in
            if !isSplit { window.focusedPane = .primary }
        }
        .alert(
            "¿Cerrar la sesión?",
            isPresented: Binding(
                get: { window.pendingClose != nil },
                set: { if !$0 { window.pendingClose = nil } }
            ),
            presenting: window.pendingClose.flatMap(model.session)
        ) { session in
            Button("Cerrar sesión", role: .destructive) {
                actions.close(session.id)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { session in
            Text("Claude Code está trabajando en \(session.displayName). Si cierras la sesión, se detendrá.")
        }
        .modifier(SessionSheets(model: model, window: window))
        .alert(
            "¿Eliminar el worktree?",
            isPresented: Binding(
                get: { window.pendingWorktreeRemoval != nil },
                set: { if !$0 { window.pendingWorktreeRemoval = nil } }
            ),
            presenting: window.pendingWorktreeRemoval.flatMap(model.session)
        ) { session in
            Button("Cerrar y eliminar", role: .destructive) {
                actions.removeWorktree(session.id)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { session in
            Text("Se cerrará la sesión y se borrará la carpeta \(session.record.path). La rama \(session.git?.branch ?? "") se conserva. Si hay cambios sin commitear, git no lo permitirá.")
        }
        .alert(
            "No se ha podido completar",
            isPresented: Binding(
                get: { window.errorMessage != nil },
                set: { if !$0 { window.errorMessage = nil } }
            ),
            presenting: window.errorMessage
        ) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}

/// Hojas que actúan sobre una sesión (argumentos, nombre, worktree, retomar). Van aparte del
/// `body` de `RootView` para que el compilador lo tipe en un tiempo razonable.
private struct SessionSheets: ViewModifier {
    let model: AppModel
    let window: WindowState

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(
                get: { window.editingArguments.flatMap(model.session) },
                set: { if $0 == nil { window.editingArguments = nil } }
            )) { session in
                ArgumentsSheet(
                    session: session,
                    initial: model.claudeArguments(for: session.id) ?? "",
                    onSave: { model.setClaudeArguments($0, for: session.id) }
                )
            }
            .sheet(item: Binding(
                get: { window.renaming.flatMap(model.session) },
                set: { if $0 == nil { window.renaming = nil } }
            )) { session in
                RenameSheet(
                    session: session,
                    initial: model.customName(for: session.id) ?? "",
                    onSave: { model.setCustomName($0, for: session.id) }
                )
            }
            .sheet(item: Binding(
                get: { window.worktreeSource.flatMap(model.session) },
                set: { if $0 == nil { window.worktreeSource = nil } }
            )) { session in
                WorktreeSheet(session: session) { branch in
                    let created = await model.createWorktree(from: session.id, branch: branch)
                    if created == nil { window.focusedPane = .primary }
                    return created
                }
            }
            .sheet(item: Binding(
                get: { window.resumeSource.flatMap(model.session) },
                set: { if $0 == nil { window.resumeSource = nil } }
            )) { session in
                ConversationsSheet(
                    session: session,
                    openConversationIDs: model.openConversationIDs
                ) { conversationID in
                    model.openConversation(folder: session.record.path, conversationID: conversationID)
                    window.focusedPane = .primary
                }
            }
    }
}
