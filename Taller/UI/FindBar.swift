import AppKit
import SwiftUI

/// Barra de ⌘F sobre el panel con foco: busca en el scrollback de la terminal que tiene el
/// teclado (Claude Code o la shell auxiliar). Si el teclado pasa a la otra terminal del panel
/// con la barra abierta, la búsqueda se va con él.
///
/// Empieza por lo más reciente (abajo) y sube: ↵ y ⌘G van a la coincidencia de más arriba,
/// ⇧↵ y ⌘⇧G a la de más abajo. Distingue mayúsculas solo si el texto tiene alguna. esc cierra
/// y devuelve el teclado a la terminal.
struct FindBar: View {
    let terminal: TerminalSession
    let window: WindowState
    let onClose: () -> Void

    @FocusState private var fieldFocused: Bool
    @State private var summary: (index: Int, total: Int) = (0, 0)
    /// Terminal en la que se ha buscado por última vez: al cambiar `terminal` hay que quitarle
    /// el resaltado, y para entonces la vista ya solo conoce la nueva.
    @State private var searched: TerminalSession?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            TextField("Buscar en la terminal", text: Binding(
                get: { window.findQuery },
                set: { window.findQuery = $0 }
            ))
            .textFieldStyle(.plain)
            .font(Theme.chrome(13))
            .frame(width: 200)
            .focused($fieldFocused)
            // ↵ y esc los consume el editor de campo de AppKit: `onSubmit` y `onExitCommand`
            // son los que llegan con seguridad. ⇧ se lee del evento en curso.
            .onSubmit {
                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
                step(backwards: !shift)
                fieldFocused = true
            }
            .onExitCommand(perform: onClose)

            Text(counterText)
                .font(Theme.mono(11))
                .foregroundStyle(summary.total == 0 && !window.findQuery.isEmpty ? Theme.deleted : Theme.mutedText)
                .frame(minWidth: 54, alignment: .trailing)
                .accessibilityLabel(accessibilityCounter)

            iconButton("chevron.up", help: "Coincidencia anterior (más arriba) ↵") { step(backwards: true) }
            iconButton("chevron.down", help: "Coincidencia siguiente (más abajo) ⇧↵") { step(backwards: false) }
            iconButton("xmark", help: "Cerrar esc", action: onClose)
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Theme.paletteBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.paletteBorder))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
        .onAppear {
            fieldFocused = true
            search()
        }
        .onDisappear {
            searched?.clearSearch()
            terminal.clearSearch()
            window.findFieldFocused = false
        }
        // El teclado ha pasado a la otra terminal del panel (clic, o la shell auxiliar se ha
        // ocultado o cerrado): se limpia la anterior y se busca en la nueva. El foco no se toca:
        // sigue en el campo o en la terminal que se acaba de pulsar.
        .onChange(of: ObjectIdentifier(terminal)) { search() }
        .onChange(of: fieldFocused) { _, focused in window.findFieldFocused = focused }
        .onChange(of: window.findQuery) { search() }
        .onChange(of: window.findStep) { _, step in
            guard let step else { return }
            window.findStep = nil
            self.step(backwards: step == .up)
        }
        .onChange(of: window.findFocusRequest) { fieldFocused = true }
    }

    private var counterText: String {
        guard !window.findQuery.isEmpty else { return "" }
        guard summary.total > 0 else { return "Sin coincidencias" }
        let total = summary.total >= 1000 ? "1000+" : "\(summary.total)"
        return summary.index > 0 ? "\(summary.index) de \(total)" : total
    }

    private var accessibilityCounter: String {
        guard !window.findQuery.isEmpty else { return "" }
        guard summary.total > 0 else { return "Sin coincidencias" }
        return "Coincidencia \(summary.index) de \(summary.total)"
    }

    /// Texto nuevo: busca desde lo más reciente hacia arriba.
    private func search() {
        if let searched, searched !== terminal { searched.clearSearch() }
        searched = terminal
        terminal.clearSearch()
        terminal.find(window.findQuery, backwards: true)
        summary = terminal.matchSummary(window.findQuery)
    }

    private func step(backwards: Bool) {
        guard !window.findQuery.isEmpty else { return }
        terminal.find(window.findQuery, backwards: backwards)
        summary = terminal.matchSummary(window.findQuery)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.secondaryText)
        .help(help)
        .accessibilityLabel(help)
    }
}
