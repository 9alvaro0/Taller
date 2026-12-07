import Foundation

public enum SessionStatus: Equatable, Sendable {
    case notStarted
    case idle(since: Date)
    case working(since: Date, activity: String, provisionalUntil: Date?)
    case waiting(message: String)
    case claudeExited

    static let thinking = "Pensando"
    static let provisionalInterval: TimeInterval = 5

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
            if case .working(let since, let activity, _) = self {
                return .working(since: since, activity: activity, provisionalUntil: nil)
            }
            return working(activity: Self.thinking, now: now)

        case .notification(let message, let isIdleReminder):
            if isIdleReminder { return self }
            if self == .claudeExited { return self }
            return .waiting(message: message)

        case .stop:
            if self == .claudeExited { return self }
            return .idle(since: now)

        case .processExited:
            return .claudeExited
        }
    }

    /// El usuario pulsa una tecla mientras se espera: se asume que responde.
    public func keypress(now: Date) -> SessionStatus {
        guard case .waiting = self else { return self }
        return .working(
            since: now,
            activity: Self.thinking,
            provisionalUntil: now.addingTimeInterval(Self.provisionalInterval)
        )
    }

    /// Caduca el estado provisional si no llegó ningún evento real.
    public func tick(now: Date) -> SessionStatus {
        if case .working(_, _, let until?) = self, now >= until {
            return .idle(since: now)
        }
        return self
    }

    /// Pasa a `working` conservando `since` si ya estaba trabajando; borra `provisionalUntil`.
    private func working(activity: String, now: Date) -> SessionStatus {
        switch self {
        case .claudeExited:
            return self
        case .working(let since, _, _):
            return .working(since: since, activity: activity, provisionalUntil: nil)
        default:
            return .working(since: now, activity: activity, provisionalUntil: nil)
        }
    }
}
