import AppKit
import SwiftUI
import TallerCore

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
