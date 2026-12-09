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
