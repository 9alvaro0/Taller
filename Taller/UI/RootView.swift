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

    /// ⌘1…⌘9.
    func selectNumber(_ n: Int) {
        guard let s = model.sessions.first(where: { model.shortcutNumber(for: $0.id) == n }) else { return }
        select(s.id)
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
        model.openFolder(url)
        window.focusedPane = .primary
    }

    /// ⌘D. Con una sola sesión no hace nada (no hay con qué dividir).
    func toggleSplit() {
        window.paletteOpen = false
        guard model.splitActionTitle != nil else { return }
        model.toggleSplit()
        if !model.isSplit { window.focusedPane = .primary }
    }

    func togglePalette() {
        window.paletteOpen.toggle()
    }

    /// ⌘[ y ⌘].
    func focus(_ pane: WindowState.Pane) {
        guard pane == .primary || model.isSplit else { return }
        window.focusedPane = pane
    }

    /// ⌘W: cierra la sesión con foco; si está trabajando, pide confirmación.
    func closeFocused() {
        if window.paletteOpen {
            window.paletteOpen = false
            return
        }
        guard let id = focusedID else { return }
        requestClose(id)
    }

    func requestClose(_ id: UUID) {
        if model.requestClose(id) {
            window.pendingClose = id
        } else {
            close(id)
        }
    }

    func close(_ id: UUID) {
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
    @Environment(\.openWindow) private var openWindow

    private var actions: AppActions { AppActions(model: model, window: window) }

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, actions: actions)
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
        .onAppear {
            let open = openWindow
            AppDelegate.openMainWindow = { open(id: "main") }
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
