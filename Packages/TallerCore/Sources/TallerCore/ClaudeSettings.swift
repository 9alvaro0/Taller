import Foundation

/// Genera el fichero de settings que se pasa a `claude --settings`
/// para registrar los hooks de Taller.
public enum ClaudeSettings {
    public static let hookEvents = [
        "SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop",
        "SessionEnd",
    ]

    private static let eventsWithMatcher: Set<String> = ["PreToolUse", "PostToolUse"]

    /// Entrecomilla con comillas simples POSIX, escapando las comillas simples internas.
    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func tallerHooks(hookPath: String) -> [String: Any] {
        let quoted = shellQuote(hookPath)
        var hooks: [String: Any] = [:]
        for event in hookEvents {
            var entry: [String: Any] = [
                "hooks": [["type": "command", "command": "\(quoted) \(event)"]],
            ]
            if eventsWithMatcher.contains(event) {
                entry["matcher"] = "*"
            }
            hooks[event] = [entry]
        }
        return ["hooks": hooks]
    }

    public static func writeSessionSettings(hookPath: String, to url: URL) throws {
        let data = try JSONSerialization.data(
            withJSONObject: tallerHooks(hookPath: hookPath),
            options: [.prettyPrinted, .sortedKeys]
        )
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}
