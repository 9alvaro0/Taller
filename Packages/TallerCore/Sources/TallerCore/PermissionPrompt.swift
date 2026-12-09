import Foundation

/// Un permiso que Claude Code está pidiendo en una sesión (el diálogo "Do you want to…").
/// Cada petición tiene su `id`: un botón o un aviso solo responde a la petición para la que se
/// creó, nunca a otra que haya llegado después.
public struct PendingPermission: Equatable, Sendable {
    public let id: UUID
    /// Lo que pide, si se sabe: la actividad del último `PreToolUse` ("Bash · git push").
    public let activity: String?
    /// El texto del aviso de Claude Code ("Claude needs your permission to use Bash").
    public let message: String

    public init(id: UUID = UUID(), activity: String?, message: String) {
        self.id = id
        self.activity = activity
        self.message = message
    }

    /// Nace al llegar el aviso de permiso. `previous` es el estado justo antes: si Claude estaba
    /// con una herramienta, su actividad dice qué pide.
    public static func from(previous: SessionStatus, message: String, id: UUID = UUID()) -> PendingPermission {
        var activity: String?
        if case .working(_, let current) = previous, current != SessionStatus.thinking,
           current != SessionStatus.compacting {
            activity = current
        }
        return PendingPermission(id: id, activity: activity, message: message)
    }

    /// Una línea para la fila y el aviso: la actividad o, sin ella, el mensaje.
    public var summary: String { activity ?? message }
}

/// Respuesta a un permiso desde fuera de la terminal: las mismas teclas que pulsaría el
/// usuario en el diálogo de Claude Code.
public enum PermissionAnswer: String, Sendable {
    case allow
    case deny

    /// ↵ elige la opción resaltada, que al abrirse el diálogo es "Yes" (solo esta vez); Esc es
    /// "No, and tell Claude what to do differently".
    public var keystrokes: String {
        switch self {
        case .allow: "\r"
        case .deny: "\u{1B}"
        }
    }

    /// Solo se responde si la petición sigue siendo la que está pendiente y la sesión sigue
    /// esperando: si ya se contestó en la terminal, o llegó otra, no se escribe nada.
    public static func canAnswer(requestID: UUID, pending: PendingPermission?, status: SessionStatus) -> Bool {
        guard let pending, pending.id == requestID, case .waiting = status else { return false }
        return true
    }
}
