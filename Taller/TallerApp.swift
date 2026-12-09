import AppKit
import SwiftUI

@main
struct TallerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = TallerApp.makeModel()
    @State private var windowState = WindowState()
    @State private var player = PlayerModel()
    @State private var updater = UpdaterModel()
    @AppStorage(TallerApp.menuBarIconKey) private var showMenuBarIcon = true

    /// Clave de UserDefaults del icono de la barra de menús.
    static let menuBarIconKey = "showMenuBarIcon"

    /// Comprueba la instancia única antes de crear el modelo: si ya hay otro Taller abierto,
    /// avisa y sale sin arrancar HookServer ni tocar ficheros.
    private static func makeModel() -> AppModel {
        AppDelegate.ensureSingleInstance()
        let model = AppModel()
        AppDelegate.model = model
        return model
    }

    private var actions: AppActions { AppActions(model: model, window: windowState) }

    var body: some Scene {
        Window("Taller", id: "main") {
            RootView(model: model, window: windowState, player: player)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            TallerCommands(model: model, actions: actions, updater: updater)
        }

        // Sale sola en el menú Ventana, con su atajo.
        Window("Estadísticas", id: StatsWindow.id) {
            StatsView(stats: model.usageStats, app: model)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1280, height: 900)
        .keyboardShortcut("u", modifiers: [.command, .shift])

        Settings {
            SettingsView(player: player, updater: updater)
        }

        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarMenu(model: model, actions: actions)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Menús y atajos: ⌘N, ⌘W, ⌘K, ⌘D, ⌘[ y ⌘] (o ⌘⌥← y ⌘⌥→), ⌘1…⌘9.
private struct TallerCommands: Commands {
    let model: AppModel
    let actions: AppActions
    let updater: UpdaterModel

    var body: some Commands {
        // Menú Taller, debajo de "Acerca de Taller".
        CommandGroup(after: .appInfo) {
            Button("Buscar actualizaciones…", action: updater.checkForUpdates)
                .disabled(!updater.canCheckForUpdates)
        }

        // En el grupo de "Nuevo", antes de "Cerrar": así ⌘W cierra la sesión y no la ventana.
        CommandGroup(replacing: .newItem) {
            Button("Nueva sesión…", action: actions.newSession)
                .keyboardShortcut("n")
            // Cierra la sesión solo con la ventana principal delante; con otra ventana clave
            // (Ajustes) la cierra a ella. Con la principal oculta nunca cierra una sesión.
            // Siempre habilitado para que ⌘W siga cerrando Ajustes con la principal cerrada.
            Button("Cerrar sesión", action: actions.closeFocused)
                .keyboardShortcut("w")
        }

        // Menú Edición: buscar en el scrollback de la terminal con foco.
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Buscar…", action: actions.openFind)
                .keyboardShortcut("f")
            Button("Buscar más arriba", action: { actions.findAgain(.up) })
                .keyboardShortcut("g")
            Button("Buscar más abajo", action: { actions.findAgain(.down) })
                .keyboardShortcut("g", modifiers: [.command, .shift])
        }

        // Menú Visualización: tamaño de letra de las terminales.
        CommandGroup(after: .toolbar) {
            Button("Aumentar texto") { model.adjustFontSize(by: 1) }
                .keyboardShortcut("+")
            Button("Reducir texto") { model.adjustFontSize(by: -1) }
                .keyboardShortcut("-")
            Button("Tamaño real") { model.resetFontSize() }
                .keyboardShortcut("0")
            Divider()
        }

        CommandMenu("Sesión") {
            Button("Ir a sesión…", action: actions.togglePalette)
                .keyboardShortcut("k")
            Button("Siguiente que espera respuesta", action: actions.selectNextWaiting)
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(model.attention.isEmpty)
            Button(model.splitActionTitle ?? "Dividir pantalla", action: actions.toggleSplit)
                .keyboardShortcut("d")
                .disabled(!actions.window.isVisible || model.splitActionTitle == nil)
            Button(actions.focused?.auxVisible == true ? "Ocultar shell" : "Mostrar shell", action: actions.toggleAuxShell)
                .keyboardShortcut("j")
                .disabled(!actions.window.isVisible || actions.focused?.terminal == nil)
            Button(actions.window.changesOpen ? "Ocultar cambios" : "Mostrar cambios", action: actions.toggleChanges)
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!actions.window.isVisible || actions.focused == nil)
            Button("Renombrar sesión…") {
                if let id = actions.focusedID { actions.rename(id) }
            }
            .disabled(!actions.window.isVisible || actions.focused == nil)
            Button("Retomar conversación…") {
                if let id = actions.focusedID { actions.resumeConversation(from: id) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!actions.window.isVisible || actions.focused == nil)
            Button("Nueva sesión en un worktree…") {
                if let id = actions.focusedID { actions.newWorktree(from: id) }
            }
            .disabled(!actions.window.isVisible || actions.focused?.git == nil)
            Divider()
            Button("Panel izquierdo") { actions.focus(.primary) }
                .keyboardShortcut("[")
            Button("Panel derecho") { actions.focus(.secondary) }
                .keyboardShortcut("]")
            // En teclado español [ y ] necesitan ⌥: alternativa con flechas.
            Button("Panel izquierdo") { actions.focus(.primary) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("Panel derecho") { actions.focus(.secondary) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Divider()
            ForEach(1...9, id: \.self) { n in
                Button("Sesión \(n)") { actions.selectNumber(n) }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")))
            }
        }
    }
}
