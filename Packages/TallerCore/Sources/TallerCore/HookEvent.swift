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
    case stop
    case processExited

    /// Devuelve `nil` si el evento es desconocido o el JSON está roto.
    public static func parse(event: String, payload: Data) -> HookEvent? {
        guard let object = try? JSONSerialization.jsonObject(with: payload),
              let json = object as? [String: Any] else { return nil }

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
            let idle = type == "idle_prompt"
                || message.lowercased().contains("waiting for your input")
            return .notification(message: message, isIdleReminder: idle)
        case "Stop":
            return .stop
        case "SessionEnd":
            // Claude Code ha terminado (p. ej. `/exit`) aunque la shell siga viva.
            // `/clear` también dispara SessionEnd, pero Claude Code sigue abierto.
            if json["reason"] as? String == "clear" { return nil }
            return .processExited
        default:
            return nil
        }
    }

    public static func activity(tool: String, input: [String: Any]) -> String {
        switch tool {
        case "Bash":
            guard let command = input["command"] as? String, !command.isEmpty else { return tool }
            let shown = command.count > 40 ? String(command.prefix(40)) + "…" : command
            return "Bash · \(shown)"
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

    private static func fileName(_ input: [String: Any]) -> String? {
        guard let path = input["file_path"] as? String, !path.isEmpty else { return nil }
        return (path as NSString).lastPathComponent
    }
}
