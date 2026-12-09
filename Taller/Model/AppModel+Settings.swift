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

    /// Las terminales lanzadas de todas las sesiones: la de Claude Code y la shell auxiliar (⌘J),
    /// también la que está oculta.
    private var liveTerminals: [TerminalSession] {
        sessions.flatMap { [$0.terminal, $0.auxTerminal].compactMap { $0 } }
    }

    /// "Usar ⌥ como Meta", el tamaño de letra y el historial, en todas las terminales vivas, y la apariencia
    /// (las terminales la siguen solas al cambiar la de la ventana).
    private func applyTerminalSettings() {
        Theme.applyAppearance()
        let on = TerminalSession.optionAsMetaEnabled
        if on != optionAsMeta {
            optionAsMeta = on
            liveTerminals.forEach { $0.setOptionAsMeta(on) }
        }
        let size = TerminalSession.fontSize
        if size != fontSize {
            fontSize = size
            liveTerminals.forEach { $0.setFontSize(size) }
        }
        let lines = TerminalSession.scrollbackLines
        if lines != scrollbackLines {
            scrollbackLines = lines
            liveTerminals.forEach { $0.setScrollback(lines) }
        }
    }
}
