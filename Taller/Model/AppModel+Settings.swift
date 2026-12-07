import Foundation
import TallerCore

/// Ajustes que se aplican en vivo a las terminales abiertas.
extension AppModel {
    /// Aplica "Usar ⌥ como Meta" a todas las terminales vivas en cuanto cambia.
    func observeSettings() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyTerminalSettings() }
        }
    }

    /// "Usar ⌥ como Meta" y el tamaño de letra, en todas las terminales vivas, y la apariencia
    /// (las terminales la siguen solas al cambiar la de la ventana).
    private func applyTerminalSettings() {
        Theme.applyAppearance()
        let on = TerminalSession.optionAsMetaEnabled
        if on != optionAsMeta {
            optionAsMeta = on
            sessions.forEach { $0.terminal?.setOptionAsMeta(on) }
        }
        let size = TerminalSession.fontSize
        if size != fontSize {
            fontSize = size
            sessions.forEach { $0.terminal?.setFontSize(size) }
        }
    }
}
