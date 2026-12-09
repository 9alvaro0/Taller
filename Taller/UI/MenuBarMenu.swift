import AppKit
import SwiftUI
import TallerCore

/// Icono de la barra de menús: un terminal, relleno y con el número cuando alguna sesión espera.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let waiting = model.attention.count
        if waiting > 0 {
            Image(systemName: "terminal.fill")
            Text("\(waiting)")
        } else {
            Image(systemName: "terminal")
        }
    }
}

/// Menú del icono: sesiones (las que esperan primero), nueva sesión, mostrar Taller y salir.
/// Elegir una sesión trae la ventana delante aunque estuviera cerrada.
struct MenuBarMenu: View {
    let model: AppModel
    let actions: AppActions
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // El menú se construye al abrirlo: "hace N min" se calcula en ese momento.
        let now = Date()
        let attention = model.attention
        let others = model.others

        if model.sessions.isEmpty {
            Text("Sin sesiones abiertas")
        }
        if !attention.isEmpty {
            Section("Necesitan tu atención") {
                ForEach(attention) { item($0, now: now) }
            }
        }
        if !others.isEmpty {
            Section("Sesiones") {
                ForEach(others) { item($0, now: now) }
            }
        }

        Divider()
        Button("Nueva sesión…") {
            AppDelegate.showMainWindow()
            actions.newSession()
        }
        Button("Mostrar Taller") {
            AppDelegate.showMainWindow()
        }
        Divider()
        if let usage = model.dailyUsage.usage, usage.fresh > 0 {
            Text("Hoy \(SessionText.tokens(usage.fresh)) tokens de Claude Code")
        }
        Button("Estadísticas…") {
            openWindow(id: StatsWindow.id)
            NSApp.activate()
        }
        Divider()
        Button("Salir de Taller") {
            NSApp.terminate(nil)
        }
    }

    private func item(_ session: SessionModel, now: Date) -> some View {
        let activity = session.folderMissing
            ? "La carpeta ya no existe"
            : SessionText.activity(session.status, now: now, waitingSince: session.waitingSince)
        return Button(SessionText.menuBarItem(name: session.displayName, activity: activity)) {
            AppDelegate.showMainWindow()
            actions.select(session.id)
        }
    }
}
