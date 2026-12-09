import Foundation

/// Formato que viaja por el socket entre `taller-hook` y la app.
public struct HookEnvelope: Codable, Sendable {
    public let tallerSessionID: UUID
    public let event: String
    /// JSON original del hook (en base64 al codificar a JSON).
    public let payload: Data

    public init(tallerSessionID: UUID, event: String, payload: Data) {
        self.tallerSessionID = tallerSessionID
        self.event = event
        self.payload = payload
    }

    enum CodingKeys: String, CodingKey {
        case tallerSessionID = "taller_session"
        case event
        case payload
    }
}

public enum HookEvent: Equatable, Sendable {
    case sessionStart(claudeSessionID: String?)
    case userPromptSubmit
    case preToolUse(tool: String, activity: String)
    case postToolUse
    case notification(message: String, isIdleReminder: Bool)
    /// Claude Code enseña el diálogo de permiso de una herramienta y espera la respuesta.
    case permissionPrompt(message: String)
    case stop
    /// Claude Code va a compactar la conversación (`/compact` o automático).
    case preCompact
    /// Ha terminado de compactar; `manual` si fue con `/compact` (no sigue ningún turno).
    case postCompact(manual: Bool)
    /// El turno terminó por un error de la API (límite de uso, autenticación…).
    case stopFailure(message: String)
    case processExited

    /// Devuelve `nil` si el evento es desconocido o el JSON está roto.
    public static func parse(event: String, payload: Data) -> HookEvent? {
        let decoded = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]

        // `taller-hook` corta stdin en 1 MB: un payload enorme llega como JSON inválido.
        // Los eventos que no necesitan campos se aceptan igualmente.
        guard let json = decoded else {
            switch event {
            case "PostToolUse": return .postToolUse
            case "Stop": return .stop
            case "UserPromptSubmit": return .userPromptSubmit
            case "SessionEnd": return .processExited
            case "PreCompact": return .preCompact
            case "PostCompact": return .postCompact(manual: false)
            case "StopFailure": return .stopFailure(message: failureMessage(nil))
            default: return nil
            }
        }

        switch event {
        case "SessionStart":
            return .sessionStart(claudeSessionID: json["session_id"] as? String)
        case "UserPromptSubmit":
            return .userPromptSubmit
        case "PreToolUse":
            let tool = json["tool_name"] as? String ?? "Herramienta"
            let input = json["tool_input"] as? [String: Any] ?? [:]
            return .preToolUse(tool: tool, activity: activity(tool: tool, input: input))
        case "PostToolUse":
            return .postToolUse
        case "Notification":
            let message = json["message"] as? String ?? ""
            let type = json["notification_type"] as? String
            if let type {
                // Lista blanca: solo los tipos que piden atención o son el recordatorio.
                switch type {
                case "permission_prompt":
                    return .permissionPrompt(message: message)
                case "elicitation_dialog":
                    return .notification(message: message, isIdleReminder: false)
                case "idle_prompt":
                    return .notification(message: message, isIdleReminder: true)
                default:
                    return nil
                }
            }
            // Versiones sin `notification_type`: se distingue por el texto.
            let lower = message.lowercased()
            if lower.contains("needs your permission") { return .permissionPrompt(message: message) }
            let idle = lower.contains("waiting for your input")
            return .notification(message: message, isIdleReminder: idle)
        case "Stop":
            return .stop
        case "PreCompact":
            return .preCompact
        case "PostCompact":
            return .postCompact(manual: json["trigger"] as? String == "manual")
        case "StopFailure":
            return .stopFailure(message: failureMessage(json["error"] as? String))
        case "SessionEnd":
            // Claude Code ha terminado (p. ej. `/exit`) aunque la shell siga viva.
            // `/clear` también dispara SessionEnd, pero Claude Code sigue abierto.
            if json["reason"] as? String == "clear" { return nil }
            return .processExited
        default:
            return nil
        }
    }

    /// Texto del aviso para el `error` de `StopFailure`.
    static func failureMessage(_ error: String?) -> String {
        switch error {
        case nil, "": return "La respuesta falló"
        case "rate_limit": return "Has llegado al límite de uso"
        case "authentication_failed": return "Falló la autenticación con Anthropic"
        case "billing_error": return "Hay un problema con la facturación de tu cuenta"
        case "server_error": return "Error en los servidores de Anthropic"
        case "invalid_request": return "Anthropic rechazó la petición"
        case "max_output_tokens": return "La respuesta superó el máximo de tokens de salida"
        case let other?: return "La respuesta falló (\(other))"
        }
    }

    public static func activity(tool: String, input: [String: Any]) -> String {
        switch tool {
        case "Bash":
            guard let command = input["command"] as? String else { return tool }
            let (shown, truncated) = collapsedPrefix(command, limit: 40)
            guard !shown.isEmpty else { return tool }
            return "Bash · \(shown)" + (truncated ? "…" : "")
        case "Edit", "MultiEdit", "Write":
            guard let name = fileName(input) else { return tool }
            return "Editando \(name)"
        case "Read":
            guard let name = fileName(input) else { return tool }
            return "Leyendo \(name)"
        default:
            return tool
        }
    }

    /// Los primeros `limit` caracteres de `s` con cada racha de espacios y saltos de línea
    /// reducida a un espacio, sin espacios al principio ni al final. Recorre solo lo justo,
    /// así que un comando enorme no cuesta más que uno corto.
    static func collapsedPrefix(_ s: String, limit: Int) -> (text: String, truncated: Bool) {
        var out = ""
        var count = 0
        var pendingSpace = false
        for c in s {
            if c.isWhitespace {
                pendingSpace = count > 0
                continue
            }
            let needed = pendingSpace ? 2 : 1
            if count + needed > limit {
                if pendingSpace && count < limit { out.append(" ") }
                return (out, true)
            }
            if pendingSpace { out.append(" "); count += 1; pendingSpace = false }
            out.append(c)
            count += 1
        }
        return (out, false)
    }

    private static func fileName(_ input: [String: Any]) -> String? {
        guard let path = input["file_path"] as? String, !path.isEmpty else { return nil }
        return (path as NSString).lastPathComponent
    }
}
