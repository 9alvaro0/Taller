import AppKit
import SwiftUI

@main
struct TallerApp: App {
    @State private var model = AppModel()
    @State private var windowState = WindowState()

    private var actions: AppActions { AppActions(model: model, window: windowState) }

    var body: some Scene {
        Window("Taller", id: "main") {
            RootView(model: model, window: windowState)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            TallerCommands(model: model, actions: actions)
        }

        Settings {
            // La pantalla de ajustes llega con la Tarea 10.
            Text("Sin ajustes todavía.")
                .font(Theme.chrome(13))
                .foregroundStyle(.secondary)
                .padding(40)
        }
    }
}

/// Menús y atajos: ⌘N, ⌘W, ⌘K, ⌘D, ⌘[ y ⌘] (o ⌘⌥← y ⌘⌥→), ⌘1…⌘9.
private struct TallerCommands: Commands {
    let model: AppModel
    let actions: AppActions

    var body: some Commands {
        // En el grupo de "Nuevo", antes de "Cerrar": así ⌘W cierra la sesión y no la ventana.
        CommandGroup(replacing: .newItem) {
            Button("Nueva sesión…", action: actions.newSession)
                .keyboardShortcut("n")
            Button("Cerrar sesión", action: actions.closeFocused)
                .keyboardShortcut("w")
        }

        CommandMenu("Sesión") {
            Button("Ir a sesión…", action: actions.togglePalette)
                .keyboardShortcut("k")
            Button("Dividir pantalla", action: actions.toggleSplit)
                .keyboardShortcut("d")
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
