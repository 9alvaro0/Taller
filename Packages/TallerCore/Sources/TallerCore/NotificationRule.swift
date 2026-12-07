import Foundation

public enum NotificationKind: Equatable, Sendable {
    case waiting(message: String)
    case finished
}

/// Cuándo una transición de estado merece una notificación del sistema.
public enum NotificationRule {
    public static func shouldNotify(
        old: SessionStatus,
        new: SessionStatus,
        appIsActive: Bool,
        isVisible: Bool,
        enabled: Bool
    ) -> NotificationKind? {
        guard enabled, !appIsActive || !isVisible else { return nil }
        switch (old, new) {
        case (.waiting, .waiting):
            return nil
        case (_, .waiting(let message)):
            return .waiting(message: message)
        case (.working(_, _, let provisionalUntil), .idle):
            // Un `working` provisional que caduca no es un final real.
            return provisionalUntil == nil ? .finished : nil
        default:
            return nil
        }
    }
}
