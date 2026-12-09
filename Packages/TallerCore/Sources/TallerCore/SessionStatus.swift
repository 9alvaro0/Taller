import Foundation

public enum SessionStatus: Equatable, Sendable {
    case notStarted
    case idle(since: Date)
    case working(since: Date, activity: String)
    case waiting(message: String)
    case claudeExited

    static let thinking = "Pensando"
    static let compacting = "Compactando"

    public func reduce(_ event: HookEvent, now: Date) -> SessionStatus {
        if event == .processExited { return .claudeExited }

        switch event {
        case .sessionStart:
            switch self {
            case .notStarted, .idle, .claudeExited: return .idle(since: now)
            case .working, .waiting: return self
            }

        case .userPromptSubmit:
            return working(activity: Self.thinking, now: now)

        case .preToolUse(_, let activity):
            return working(activity: activity, now: now)

        case .postToolUse:
            // Un PostToolUse tardío (tras Stop o con Claude cerrado) no reactiva la sesión.
            switch self {
            case .idle, .notStarted, .claudeExited, .working: return self
            case .waiting: return working(activity: Self.thinking, now: now)
            }

        case .notification(let message, let isIdleReminder):
            if isIdleReminder { return self }
            if self == .claudeExited { return self }
            return .waiting(message: message)

        case .permissionPrompt(let message):
            if self == .claudeExited { return self }
            return .waiting(message: message)

        case .stop:
            if self == .claudeExited { return self }
            return .idle(since: now)

        case .preCompact:
            return working(activity: Self.compacting, now: now)

        case .postCompact(let manual):
            // Solo cierra la compactación que abrió `preCompact`: tras `/compact` no sigue
            // ningún turno (y puede no llegar `Stop`); en una automática, Claude Code continúa.
            guard case .working(let since, Self.compacting) = self else { return self }
            return manual ? .idle(since: now) : .working(since: since, activity: Self.thinking)

        case .stopFailure(let message):
            if self == .claudeExited { return self }
            return .waiting(message: message)

        case .processExited:
            return .claudeExited
        }
    }

    /// El usuario pulsa una tecla mientras se espera: se asume que responde. No caduca: el
    /// siguiente evento real (`Stop`, otra `Notification`…) lo corrige.
    public func keypress(now: Date) -> SessionStatus {
        guard case .waiting = self else { return self }
        return .working(since: now, activity: Self.thinking)
    }

    /// Pasa a `working` conservando `since` si ya estaba trabajando.
    private func working(activity: String, now: Date) -> SessionStatus {
        switch self {
        case .claudeExited:
            return self
        case .working(let since, _):
            return .working(since: since, activity: activity)
        default:
            return .working(since: now, activity: activity)
        }
    }
}
