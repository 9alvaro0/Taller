import Foundation

/// Órdenes que se ofrecen desde el chip de contexto cuando la conversación se llena.
public struct ContextAction: Equatable, Sendable {
    public let command: String
    public let title: String
    /// Hay que confirmar antes de enviarla (se pierde la conversación en curso).
    public let needsConfirmation: Bool
}

public enum ContextActions {
    /// Desde el 70 % (`warning`) compactar; desde el 85 % (`critical`) también guardar un handoff
    /// (si existe la skill) y empezar de cero, con confirmación.
    public static func actions(level: ContextGauge.Level, handoffAvailable: Bool) -> [ContextAction] {
        guard level >= .warning else { return [] }
        var result = [ContextAction(command: "/compact", title: "Compactar la conversación", needsConfirmation: false)]
        guard level >= .critical else { return result }
        if handoffAvailable {
            result.append(ContextAction(command: "/handoff", title: "Guardar un handoff", needsConfirmation: false))
        }
        result.append(ContextAction(command: "/clear", title: "Empezar conversación nueva", needsConfirmation: true))
        return result
    }

    /// `~/.claude`, de donde Claude Code carga las skills y órdenes del usuario.
    public static var defaultClaudeHome: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude", isDirectory: true)
    }

    /// Si el usuario tiene `/handoff`: una skill (`skills/handoff/SKILL.md`) o una orden
    /// (`commands/handoff.md`). Solo lectura.
    public static func handoffAvailable(claudeHome: URL = defaultClaudeHome) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: claudeHome.appendingPathComponent("skills/handoff/SKILL.md").path)
            || fm.fileExists(atPath: claudeHome.appendingPathComponent("commands/handoff.md").path)
    }
}
