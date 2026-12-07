import AppKit
import TallerCore

/// Ciclo de vida de la app: instancia única, confirmar ⌘Q y cerrar las terminales al salir.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Lo fija `TallerApp` al crear el modelo.
    static weak var model: AppModel?

    /// Cerrojo de instancia única; vive mientras viva la app.
    private static var instanceLock: InstanceLock?

    /// Coge el cerrojo de instancia única o, si otra copia de Taller lo tiene, avisa y sale.
    /// Debe llamarse antes de crear `AppModel` (que arranca HookServer y toca sessions.json
    /// y claude-settings.json).
    static func ensureSingleInstance() {
        guard instanceLock == nil else { return }
        let url = AppModel.defaultSupportURL().appendingPathComponent("taller.lock")
        if let lock = InstanceLock.acquire(at: url) {
            instanceLock = lock
            return
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Taller ya está abierto"
        alert.informativeText = "Cierra la otra ventana de Taller (por ejemplo, la versión de Xcode) y vuelve a intentarlo."
        alert.addButton(withTitle: "OK")
        alert.runModal()
        exit(0)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model = Self.model, model.hasActiveSessions else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Hay sesiones de Claude Code en marcha"
        alert.addButton(withTitle: "Salir")
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.model?.prepareForTermination()
    }

    // MARK: Cerrar y reabrir la ventana

    /// `openWindow(id: "main")` de SwiftUI; lo fija `RootView` al aparecer. Con la escena
    /// `Window` trae la ventana al frente o la vuelve a crear si se cerró. Las terminales no
    /// se recrean: viven en `AppModel` y la vista nueva vuelve a colgar las mismas.
    static var openMainWindow: (() -> Void)?

    /// Muestra la ventana principal (Dock, notificación) y activa la app.
    static func showMainWindow() {
        if let openMainWindow {
            openMainWindow()
        } else {
            NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }

    /// Una escena `Window` única hace que SwiftUI salga al cerrarla. Aquí no: las sesiones
    /// siguen vivas y la ventana se reabre desde el Dock o desde el menú Ventana > Taller.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Clic en el icono del Dock sin ventanas visibles: vuelve a mostrar la ventana.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        Self.showMainWindow()
        return false
    }
}
