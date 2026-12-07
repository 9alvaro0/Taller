import Foundation
import TallerCore

/// Shell auxiliar (⌘J), prompts rápidos y tamaño de letra de las terminales.
extension AppModel {
    // MARK: Shell auxiliar (⌘J)

    /// Muestra u oculta la shell auxiliar de la sesión. La primera vez la lanza; al ocultarla
    /// sigue viva (con su scrollback) hasta que se cierre la sesión o se salga de ella.
    func toggleAuxShell(_ id: UUID) {
        guard let s = session(id), !s.folderMissing,
              let record = registry.records.first(where: { $0.id == id }) else { return }
        if s.auxVisible {
            s.auxVisible = false
            s.auxFocused = false
            return
        }
        if s.auxTerminal == nil {
            // Sin TALLER_SOCKET ni --settings: lo que se lance aquí no cambia el estado de la sesión.
            let terminal = TerminalSession(record: record, command: "exec \"${SHELL:-/bin/zsh}\" -l -i", extraEnv: [:])
            terminal.onProcessExit = { [weak s] in
                guard let s else { return }
                s.auxTerminal?.onProcessExit = nil
                s.auxTerminal = nil
                s.auxVisible = false
                s.auxFocused = false
            }
            s.auxTerminal = terminal
            terminal.start()
        }
        s.auxVisible = true
        s.auxFocused = true
    }

    /// Clic en una de las dos terminales del panel: a cuál va el teclado.
    func setAuxFocused(_ focused: Bool, id: UUID) {
        guard let s = session(id) else { return }
        let value = focused && s.auxVisible
        if s.auxFocused != value { s.auxFocused = value }
    }

    // MARK: Prompts rápidos

    /// Escribe el prompt en Claude Code y pulsa ↵. Solo con Claude Code abierto en la terminal.
    func sendPrompt(_ text: String, to id: UUID) {
        guard let s = session(id), canSendPrompt(to: s), let terminal = s.terminal else { return }
        terminal.send(text: QuickPrompts.keystrokes(for: text))
        setAuxFocused(false, id: id)
    }

    /// Como `sendPrompt`, pero para órdenes que cambian la conversación: se comprueba de nuevo
    /// al enviar (si Claude volvió a trabajar o pide permiso desde que se abrió el menú, no se envía).
    func sendCommand(_ command: String, to id: UUID) {
        guard let s = session(id), canSendCommand(to: s) else { return }
        sendPrompt(command, to: id)
    }

    /// Claude Code abierto y sin un permiso o pregunta a la vista (ver `QuickPrompts.acceptsPrompts`).
    func canSendPrompt(to s: SessionModel) -> Bool {
        guard s.terminal != nil, !s.shellExited, !s.folderMissing else { return false }
        return QuickPrompts.acceptsPrompts(s.status)
    }

    /// Órdenes que cambian la conversación (/compact, /clear…): solo con Claude Code parado.
    func canSendCommand(to s: SessionModel) -> Bool {
        canSendPrompt(to: s) && QuickPrompts.acceptsCommands(s.status)
    }

    // MARK: Tamaño de letra

    /// ⌘+ y ⌘−: al siguiente punto entero por arriba o por abajo (13,5 → 14 o 13), dentro de
    /// `TerminalSession.fontSizeRange`.
    func adjustFontSize(by delta: CGFloat) {
        let range = TerminalSession.fontSizeRange
        let current = TerminalSession.fontSize
        let stepped = delta > 0 ? current.rounded(.down) + delta : current.rounded(.up) + delta
        let new = min(max(stepped, range.lowerBound), range.upperBound)
        UserDefaults.standard.set(Double(new), forKey: TerminalSession.fontSizeKey)
    }

    /// ⌘0: tamaño por defecto.
    func resetFontSize() {
        UserDefaults.standard.removeObject(forKey: TerminalSession.fontSizeKey)
    }
}
