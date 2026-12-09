import AppKit
import Foundation
import TallerCore

/// Estado en vivo: eventos de los hooks de Claude Code, avisos e insignia del Dock.
extension AppModel {
    // MARK: Hooks

    func startHookServer() {
        do {
            let server = try HookServer(socketPath: socketURL.path) { [weak self] reason in
                // Llega desde el hilo del bucle de accept.
                Task { @MainActor in self?.liveStatusLost(reason) }
            }
            hookServer = server
            let stream = server.envelopes
            loops.append(Task { [weak self] in
                for await envelope in stream {
                    guard let self else { return }
                    self.handle(envelope)
                }
            })
        } catch {
            // Sin servidor la app sigue funcionando, sin estado en vivo.
            liveStatusLost("No se pudo arrancar HookServer: \(String(describing: error))")
        }
    }

    private func handle(_ envelope: HookEnvelope) {
        // Siempre por TALLER_SESSION_ID, nunca por el session_id de Claude Code.
        guard let s = session(envelope.tallerSessionID),
              let event = HookEvent.parse(event: envelope.event, payload: envelope.payload) else { return }
        let id = s.id
        // Antes de `setStatus`: el aviso del sistema ya sale con los botones del permiso.
        switch event {
        case .preToolUse(let tool, let activity):
            s.lastTool = (tool, activity)
            s.toolsInFlight += 1
            s.answeredSinceToolStart = false
        case .postToolUse:
            s.toolsInFlight = max(0, s.toolsInFlight - 1)
        case .permissionPrompt(let message):
            setPendingPermission(s, PendingPermission.from(
                message: message, lastTool: s.lastTool, toolsInFlight: s.toolsInFlight,
                answeredSinceToolStart: s.answeredSinceToolStart
            ))
        case .notification(_, isIdleReminder: false):
            setPendingPermission(s, nil)
        case .userPromptSubmit, .stop, .stopFailure, .sessionStart, .processExited:
            // Turno nuevo o terminado: no queda ninguna herramienta en curso.
            s.lastTool = nil
            s.toolsInFlight = 0
            if case .stopFailure = event { setPendingPermission(s, nil) }
        default:
            break
        }
        setStatus(s, s.status.reduce(event, now: Date()))
        // Si el estado no ha pasado a esperar (p. ej. Claude Code ya había salido), `setStatus`
        // no ha cambiado nada y el permiso no se puede contestar: sin botones.
        if case .waiting = s.status {} else { setPendingPermission(s, nil) }
        if let path = TranscriptUsageReader.transcriptPath(fromHookPayload: envelope.payload),
           s.usageReader?.path != path {
            // Otra conversación (sesión nueva, `/clear`, `--resume` de otra): se empieza de cero.
            s.usageReader = TranscriptUsageReader(path: path)
            s.tokenUsage = nil
            s.contextTokens = nil
            s.conversationTitle = nil
            s.lastPrompt = nil
        }

        switch event {
        case .sessionStart(let claudeSessionID):
            registry.update(id: id) { record in
                if let claudeSessionID { record.claudeSessionID = claudeSessionID }
                record.claudeWasRunning = true
            }
            save()
            refreshUsage(id)
        case .userPromptSubmit:
            // El tema de la sesión (último prompt) se ve sin esperar al final de la respuesta.
            refreshUsage(id)
        case .processExited:
            setClaudeWasRunning(false, id: id)
        case .postToolUse:
            refreshGit(id)
        case .stop, .stopFailure:
            refreshGit(id)
            refreshUsage(id)
            dailyUsage.refresh()
        case .postCompact:
            // El contexto acaba de bajar: el chip de % lo refleja sin esperar al `Stop`.
            refreshUsage(id)
        default:
            break
        }
    }

    /// La shell de la terminal ha terminado.
    func claudeExited(_ id: UUID) {
        guard let s = session(id) else { return }
        s.shellExited = true
        setStatus(s, s.status.reduce(.processExited, now: Date()))
        setClaudeWasRunning(false, id: id)
    }

    func setClaudeWasRunning(_ value: Bool, id: UUID) {
        guard registry.records.first(where: { $0.id == id })?.claudeWasRunning != value else { return }
        registry.update(id: id) { $0.claudeWasRunning = value }
        save()
    }

    /// Único punto donde cambia el estado por eventos: compara antes y después para avisar.
    func setStatus(_ s: SessionModel, _ new: SessionStatus) {
        let old = s.status
        guard old != new else { return }
        s.status = new
        switch (old, new) {
        case (.waiting, .waiting): break
        case (_, .waiting): s.waitingSince = Date()
        default:
            s.waitingSince = nil
            // Ya no espera: el permiso se contestó (aquí o en la terminal) o se canceló.
            setPendingPermission(s, nil)
        }
        notifier.notifyIfNeeded(
            session: s, old: old, new: new,
            appIsActive: NSApp.isActive,
            isVisible: visibleIDs.contains(s.id)
        )
        updateDockBadge()
    }

    // MARK: Dock

    /// Número de sesiones que esperan tu respuesta en el icono del Dock (vacío si ninguna).
    func updateDockBadge() {
        let label = SessionText.dockBadge(waitingCount: attention.count)
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
    }
}
