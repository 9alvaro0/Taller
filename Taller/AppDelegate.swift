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
        NSApplication.shared.activate(ignoringOtherApps: true)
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
}
