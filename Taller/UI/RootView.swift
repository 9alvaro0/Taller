import AppKit
import SwiftUI
import TallerCore

/// Estado de la ventana que no se persiste: panel con foco, ⌘K y cierre pendiente.
@Observable @MainActor
final class WindowState {
    enum Pane { case primary, secondary }

    var focusedPane: Pane = .primary
    var paletteOpen = false
    /// Sesión que espera confirmación para cerrarse (está trabajando).
    var pendingClose: UUID?
    /// La ventana principal está en pantalla. Solo para habilitar menús: las acciones
    /// comprueban `mainWindowIsVisible`, que mira la ventana en el momento.
    private(set) var isVisible = false
    /// Visible y además no minimizada ni tapada del todo por otras ventanas. Lo usa el
    /// reproductor para no consultar a Spotify cuando nadie lo ve.
    private(set) var isOnScreen = false

    @ObservationIgnored private weak var mainWindow: NSWindow?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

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

    func select(_ id: UUID) {
        model.select(id)
        window.focusedPane = .primary
        window.paletteOpen = false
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

    /// Muestra la ventana si estaba cerrada. Devuelve `true` si estaba cerrada.
    @discardableResult
    private func showWindowIfHidden() -> Bool {
        guard !windowIsVisible else { return false }
        AppDelegate.showMainWindow()
        return true
    }

    /// ⌘N: elegir carpeta, por defecto en `~/Desarrollo`. El panel modal se abre en la
    /// siguiente vuelta del bucle, cuando ⌘K ya se ha cerrado y quitado su monitor de teclado.
    func newSession() {
        window.paletteOpen = false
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
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desarrollo")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        showWindowIfHidden()
        model.openFolder(url)
        window.focusedPane = .primary
    }

    /// ⌘D. Con una sola sesión o con la ventana cerrada no hace nada.
    func toggleSplit() {
        guard windowIsVisible else { return }
        window.paletteOpen = false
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
    }

    /// ⌘[ y ⌘].
    func focus(_ pane: WindowState.Pane) {
        guard pane == .primary || model.isSplit else { return }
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
            if window.paletteOpen {
                window.paletteOpen = false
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
        model.close(id)
        if !model.isSplit { window.focusedPane = .primary }
    }

    func openInXcode(_ session: SessionModel) {
        guard let url = session.xcodeProject else { return }
        NSWorkspace.shared.open(url)
    }

    func openInFinder(_ session: SessionModel) {
        NSWorkspace.shared.open(URL(fileURLWithPath: session.record.path, isDirectory: true))
    }
}

/// Raíz de la ventana: barra lateral, barra superior, paneles y ⌘K.
struct RootView: View {
    let model: AppModel
    let window: WindowState
    let player: PlayerModel
    @Environment(\.openWindow) private var openWindow

    private var actions: AppActions { AppActions(model: model, window: window) }

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, actions: actions, player: player)
                .frame(width: Theme.sidebarWidth)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Theme.border).frame(width: 1)
                }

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
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .overlay {
            if window.paletteOpen {
                CommandPalette(model: model, actions: actions)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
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
    }
}
