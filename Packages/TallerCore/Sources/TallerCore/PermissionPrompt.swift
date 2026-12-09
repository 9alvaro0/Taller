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

    /// Herramientas cuyo diálogo no es "Yes / No" de una sola vez: en el del plan (`ExitPlanMode`)
    /// ↵ cambiaría el modo de permisos, y en el de preguntas elegiría la primera respuesta. Esas
    /// se contestan en la terminal.
    public static let excludedTools: Set<String> = ["ExitPlanMode", "AskUserQuestion"]

    /// Nace al llegar el aviso de permiso; `nil` si no se puede ofrecer responder desde fuera:
    /// - `answeredSinceToolStart`: el usuario ya pulsó una tecla en la terminal desde la última
    ///   herramienta. Los hooks llegan con retraso: este aviso puede ser de un diálogo que ya
    ///   contestó, y ↵ o Esc caerían en otra cosa. Mejor sin botones que con botones de más.
    /// - La herramienta es una de `excludedTools`.
    ///
    /// La actividad (`Bash · git push`) solo se enseña si no hay duda de que es la que pide
    /// permiso: una sola herramienta en curso y es la que nombra el aviso. Con varias en
    /// paralelo podría ser otra, y es justo lo que se mira para decidir.
    public static func from(
        message: String,
        lastTool: (tool: String, activity: String)?,
        toolsInFlight: Int,
        answeredSinceToolStart: Bool,
        id: UUID = UUID()
    ) -> PendingPermission? {
        guard !answeredSinceToolStart else { return nil }
        let named = toolName(in: message)
        if let named, excludedTools.contains(named) { return nil }
        if let tool = lastTool?.tool, excludedTools.contains(tool) { return nil }
        var activity: String?
        if let lastTool, toolsInFlight == 1, named == nil || named == lastTool.tool {
            activity = lastTool.activity
        }
        return PendingPermission(id: id, activity: activity, message: message)
    }

    /// "Claude needs your permission to use Bash" → "Bash". `nil` si el texto es otro.
    static func toolName(in message: String) -> String? {
        guard let range = message.range(of: "permission to use ") else { return nil }
        let name = message[range.upperBound...].prefix { !$0.isWhitespace && $0 != "." }
        return name.isEmpty ? nil : String(name)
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
