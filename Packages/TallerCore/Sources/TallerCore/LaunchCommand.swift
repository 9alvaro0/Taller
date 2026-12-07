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
            if let id = record.claudeSessionID {
                return "claude --resume \(ClaudeSettings.shellQuote(id)) --settings \(settings); \(shell)"
            }
            return "claude --continue --settings \(settings); \(shell)"
        }
    }
}
