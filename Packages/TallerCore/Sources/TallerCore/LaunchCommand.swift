import Foundation

public enum LaunchMode: Sendable {
    case fresh, restore
}

/// Construye el comando que se ejecuta con `$SHELL -l -i -c "<command>"`.
public enum LaunchCommand {
    /// Si el comando de `make(record:mode:settingsPath:)` arranca Claude Code (y no solo la shell).
    public static func launchesClaude(record: SessionRecord, mode: LaunchMode) -> Bool {
        mode == .fresh || record.claudeWasRunning
    }

    public static func make(record: SessionRecord, mode: LaunchMode, settingsPath: String) -> String {
        let shell = #"exec "$SHELL" -l"#
        let settings = ClaudeSettings.shellQuote(settingsPath)
        switch mode {
        case .fresh:
            return "claude --settings \(settings); \(shell)"
        case .restore:
            guard record.claudeWasRunning else { return shell }
            return "\(resume(record: record, settingsPath: settingsPath)); \(shell)"
        }
    }

    /// Solo la orden de Claude Code en modo `.restore` (retoma la conversación), sin el
    /// `exec "$SHELL" -l` final: para escribirla en una shell que ya está abierta.
    public static func claudeOnly(record: SessionRecord, settingsPath: String) -> String {
        resume(record: record, settingsPath: settingsPath)
    }

    /// `claude --resume <id>` si hay id (un id vacío cuenta como ausente), si no `--continue`.
    private static func resume(record: SessionRecord, settingsPath: String) -> String {
        let settings = ClaudeSettings.shellQuote(settingsPath)
        if let id = record.claudeSessionID, !id.isEmpty {
            return "claude --resume \(ClaudeSettings.shellQuote(id)) --settings \(settings)"
        }
        return "claude --continue --settings \(settings)"
    }
}
