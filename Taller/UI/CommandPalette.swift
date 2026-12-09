import AppKit
import SwiftUI
import TallerCore

/// Buscador ⌘K: sesiones filtradas y acciones. ↑↓ para moverse, ↵ para elegir, esc para cerrar.
struct CommandPalette: View {
    let model: AppModel
    let actions: AppActions

    @State private var query = ""
    /// Fila resaltada por id (no por índice): si Claude Code termina con ⌘K abierto y aparecen
    /// `/compact`, `/clear`… por delante, ↵ sigue enviando lo que el usuario había elegido.
    @State private var highlightedID: String?
    @State private var keyMonitor = PaletteKeyMonitor()
    @FocusState private var fieldFocused: Bool
    @Environment(\.openWindow) private var openWindow

    private static let newSessionTitle = "Nueva sesión…"

    private enum Entry: Identifiable {
        case session(SessionModel)
        case newSession
        case split
        case worktree
        case resume
        case stats
        case prompt(text: String, title: String?)

        var id: String {
            switch self {
            case .session(let s): s.id.uuidString
            case .newSession: "nueva-sesion"
            case .split: "dividir"
            case .worktree: "worktree"
            case .resume: "retomar"
            case .stats: "estadisticas"
            case .prompt(let text, _): "prompt-" + text
            }
        }

        /// Las filas que escriben en la conversación: a estas solo se llega eligiéndolas.
        var sendsToConversation: Bool {
            if case .prompt = self { true } else { false }
        }
    }

    /// Lo que decide qué filas hay: si cambia el texto, resaltado a la primera; si cambian
    /// solas (acaba un turno, se cierra una sesión), el resaltado sigue a su fila.
    private struct ListState: Equatable {
        var query: String
        var ids: [String]
    }

    private static let worktreeTitle = "Nueva sesión en un worktree…"

    /// Prompts que se pueden enviar ahora: hace falta Claude Code abierto en la sesión con foco.
    private var promptEntries: [Entry] {
        guard let s = actions.focused, actions.canSendPrompt(to: s) else { return [] }
        let user = QuickPrompts.parse(UserDefaults.standard.string(forKey: QuickPrompts.key) ?? "")
        // Las órdenes de Claude Code (/compact, /clear…) solo con Claude Code parado.
        let commands = actions.canSendCommand(to: s) ? QuickPrompts.builtIn : []
        let all: [Entry] = commands.map { Entry.prompt(text: $0.command, title: $0.title) }
            + user.map { Entry.prompt(text: $0, title: nil) }
        return all.filter { entry in
            guard case .prompt(let text, let title) = entry else { return false }
            return PaletteSearch.matches(query, fields: [text, title ?? ""])
        }
    }

    private var sessionEntries: [Entry] {
        model.sessions
            .filter { s in
                PaletteSearch.matches(query, fields: [
                    s.displayName, s.git?.branch ?? "", SessionText.stateLabel(s.status),
                ])
            }
            .map(Entry.session)
    }

    private var actionEntries: [Entry] {
        var result: [Entry] = []
        if PaletteSearch.matches(query, fields: [Self.newSessionTitle]) { result.append(.newSession) }
        // Sin acción de dividir con una sola sesión; ya dividida, "Quitar pantalla dividida".
        if let title = model.splitActionTitle, PaletteSearch.matches(query, fields: [title]) { result.append(.split) }
        if actions.focused?.git != nil, PaletteSearch.matches(query, fields: [Self.worktreeTitle, "worktree"]) {
            result.append(.worktree)
        }
        if actions.focused != nil, PaletteSearch.matches(query, fields: [Self.resumeTitle, "retomar", "resume"]) {
            result.append(.resume)
        }
        if PaletteSearch.matches(query, fields: [Self.statsTitle, "uso", "tokens"]) { result.append(.stats) }
        return result
    }

    private static let resumeTitle = "Retomar conversación…"
    private static let statsTitle = "Estadísticas"

    private var entries: [Entry] { sessionEntries + actionEntries + promptEntries }

    private var highlightedIndex: Int? {
        highlightedID.flatMap { id in entries.firstIndex { $0.id == id } }
    }

    private func listChanged(from old: ListState, to new: ListState) {
        if old.query != new.query {
            highlightedID = new.ids.first
            return
        }
        let list = entries
        highlightedID = PaletteSearch.retainedSelection(
            current: highlightedID, previous: old.ids, now: new.ids,
            canFallBack: { id in list.contains { $0.id == id && !$0.sendsToConversation } }
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.scrim
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .accessibilityHidden(true)

            card
                .padding(.top, 120)
                .padding(.horizontal, 16)
        }
        .onAppear {
            fieldFocused = true
            highlightedID = entries.first?.id
            keyMonitor.start(window: actions.window.mainWindowRef ?? NSApp.keyWindow, handle)
        }
        .onDisappear { keyMonitor.stop() }
        .onChange(of: ListState(query: query, ids: entries.map(\.id))) { old, new in
            listChanged(from: old, to: new)
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
                TextField("Buscar sesión o acción…", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.chrome(15))
                    .foregroundStyle(Theme.text)
                    .focused($fieldFocused)
                    .accessibilityLabel("Buscar sesión o acción")
                Button(action: close) {
                    Text("esc")
                        .font(Theme.mono(11, .medium))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.paletteBorder))
                }
                .buttonStyle(.plain)
                .help("Cerrar")
                .accessibilityLabel("Cerrar")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.paletteDivider).frame(height: 1)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    list
                        .padding(8)
                }
                .scrollIndicators(.never)
                .frame(maxHeight: 420)
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: highlightedID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
        .frame(width: 560)
        .background(Theme.paletteBackground, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.paletteBorder))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
    }

    @ViewBuilder
    private var list: some View {
        let sessions = sessionEntries
        let actionsList = actionEntries
        let prompts = promptEntries
        VStack(alignment: .leading, spacing: 0) {
            if !sessions.isEmpty {
                sectionTitle("Sesiones abiertas")
                ForEach(sessions) { row($0) }
            }
            if !actionsList.isEmpty {
                sectionTitle("Acciones")
                    .padding(.top, sessions.isEmpty ? 0 : 4)
                ForEach(actionsList) { row($0) }
            }
            if !prompts.isEmpty {
                sectionTitle("Enviar a \(actions.focused?.displayName ?? "la sesión")")
                    .padding(.top, sessions.isEmpty && actionsList.isEmpty ? 0 : 4)
                ForEach(prompts) { row($0) }
            }
            if sessions.isEmpty && actionsList.isEmpty && prompts.isEmpty {
                Text("Sin resultados")
                    .font(Theme.chrome(13))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(10)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.chrome(12))
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ entry: Entry) -> some View {
        let isHighlighted = highlightedID == entry.id
        return Button { activate(entry) } label: {
            HStack(spacing: 10) {
                rowContent(entry)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHighlighted ? Theme.paletteHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(entry.id)
        .onHover { inside in if inside { highlightedID = entry.id } }
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    @ViewBuilder
    private func rowContent(_ entry: Entry) -> some View {
        switch entry {
        case .session(let s):
            let style = Theme.style(for: s.status)
            RepoAvatarView(name: s.displayName, size: 24)
            Text(s.displayName)
                .font(Theme.chrome(14, .medium))
                .lineLimit(1)
            if let branch = s.git?.branch {
                Text(branch)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                StatusDot(color: style.dot)
                Text(SessionText.stateLabel(s.status))
            }
            .font(Theme.chrome(12))
            .foregroundStyle(style.activity)
            Text(model.shortcutNumber(for: s.id).map { "⌘\($0)" } ?? "")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.mutedText)
                .frame(width: 28, alignment: .trailing)
        case .newSession:
            actionRow(Self.newSessionTitle, shortcut: "⌘N")
        case .split:
            actionRow(model.splitActionTitle ?? "", shortcut: "⌘D")
        case .worktree:
            actionRow(Self.worktreeTitle, shortcut: "")
        case .resume:
            actionRow(Self.resumeTitle, shortcut: "⌘⇧R")
        case .stats:
            actionRow(Self.statsTitle, shortcut: "⌘⇧U")
        case .prompt(let text, let title):
            Image(systemName: "arrow.turn.down.left")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.mutedText)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.mono(13))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if let title {
                Text(title)
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func actionRow(_ title: String, shortcut: String) -> some View {
        Text(title)
            .font(Theme.chrome(14))
            .foregroundStyle(Theme.text)
        Spacer(minLength: 8)
        Text(shortcut)
            .font(Theme.mono(11))
            .foregroundStyle(Theme.mutedText)
    }

    // MARK: Teclado

    private func handle(_ key: PaletteKeyMonitor.Key) -> Bool {
        let list = entries
        switch key {
        case .up:
            highlightedID = PaletteSearch.step(from: highlightedIndex, by: -1, count: list.count).map { list[$0].id }
        case .down:
            highlightedID = PaletteSearch.step(from: highlightedIndex, by: 1, count: list.count).map { list[$0].id }
        case .enter, .commandEnter:
            // Por id: si la fila resaltada ya no está, ↵ no hace nada en vez de caer en otra.
            if let entry = list.first(where: { $0.id == highlightedID }) {
                activate(entry)
            }
        case .left, .right:
            // Aquí no hay nada que desplegar: las flechas mueven el cursor del campo.
            return false
        case .escape:
            close()
        }
        return true
    }

    private func activate(_ entry: Entry) {
        // Antes de la acción: "Nueva sesión" abre un panel modal y el monitor no debe verlo.
        keyMonitor.stop()
        switch entry {
        case .session(let s): actions.select(s.id)
        case .newSession: actions.newSession()
        case .split: actions.toggleSplit()
        case .worktree:
            if let id = actions.focusedID { actions.newWorktree(from: id) }
        case .resume:
            if let id = actions.focusedID { actions.resumeConversation(from: id) }
        case .stats:
            close()
            openWindow(id: StatsWindow.id)
        case .prompt(let text, _): actions.sendPrompt(text)
        }
    }

    private func close() {
        actions.window.paletteOpen = false
    }
}

/// Intercepta ↑↓, ←→, ↵ y esc mientras ⌘K está abierto: el campo de texto de AppKit se
/// quedaría con las flechas y el escape antes de que llegaran a SwiftUI.
@MainActor
final class PaletteKeyMonitor {
    enum Key { case up, down, left, right, enter, commandEnter, escape }

    private var monitor: Any?

    /// Solo actúa sobre eventos de `window` (la ventana de ⌘K): nunca sobre los de un panel
    /// modal como el de "Nueva sesión", que también pasan por los monitores locales.
    func start(window: NSWindow?, _ handler: @escaping @MainActor (Key) -> Bool) {
        stop()
        guard let windowNumber = window?.windowNumber else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Los monitores locales se ejecutan en el hilo principal.
            guard event.windowNumber == windowNumber, let key = Self.key(for: event) else { return event }
            // Durante una composición de IME, ↵ y esc son del método de entrada.
            let composing = (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true
            if composing { return event }
            let handled = MainActor.assumeIsolated { handler(key) }
            return handled ? nil : event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    private static func key(for event: NSEvent) -> Key? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command, event.keyCode == 36 || event.keyCode == 76 { return .commandEnter }
        guard flags.isEmpty else { return nil }
        switch event.keyCode {
        case 126: return .up
        case 125: return .down
        case 123: return .left
        case 124: return .right
        case 36, 76: return .enter
        case 53: return .escape
        default: return nil
        }
    }
}
