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

    public static func make(record: SessionRecord, mode: LaunchMode, settingsPath: String,
                            allowContinue: Bool = true) -> String {
        let shell = #"exec "$SHELL" -l"#
        let settings = ShellQuote.quote(settingsPath)
        switch mode {
        case .fresh:
            return "claude --settings \(settings)\(extra(record)); \(shell)"
        case .restore:
            guard record.claudeWasRunning else { return shell }
            return "\(resume(record: record, settingsPath: settingsPath, allowContinue: allowContinue)); \(shell)"
        }
    }

    /// Solo la orden de Claude Code en modo `.restore` (retoma la conversación), sin el
    /// `exec "$SHELL" -l` final: para escribirla en una shell que ya está abierta.
    public static func claudeOnly(record: SessionRecord, settingsPath: String, allowContinue: Bool = true) -> String {
        resume(record: record, settingsPath: settingsPath, allowContinue: allowContinue)
    }

    /// `claude --resume <id>` si hay id (un id vacío cuenta como ausente), si no `--continue`.
    /// Con `allowContinue == false` (otra sesión comparte la carpeta) y sin id, conversación
    /// nueva: `--continue` retomaría la misma que la otra sesión.
    private static func resume(record: SessionRecord, settingsPath: String, allowContinue: Bool) -> String {
        let settings = ShellQuote.quote(settingsPath)
        if let id = record.claudeSessionID, !id.isEmpty {
            return "claude --resume \(ShellQuote.quote(id)) --settings \(settings)\(extra(record))"
        }
        guard allowContinue else { return "claude --settings \(settings)\(extra(record))" }
        return "claude --continue --settings \(settings)\(extra(record))"
    }

    /// Argumentos del usuario para este repo, con un espacio delante; vacío si no hay. Van sin
    /// entrecomillar a propósito: son texto de línea de órdenes que escribe él mismo, y la shell
    /// los interpreta (comillas, `$VAR`). Lo que cortaría la orden o ejecutaría otra (también un
    /// `$(…)` o unas comillas invertidas dentro de comillas dobles) no pasa
    /// `SessionRecord.argumentsProblem`; si no son válidos (p. ej. un `sessions.json` editado a
    /// mano) se omiten, para que la sesión siga arrancando.
    private static func extra(_ record: SessionRecord) -> String {
        guard SessionRecord.argumentsProblem(record.claudeArguments) == nil else { return "" }
        return SessionRecord.cleanArguments(record.claudeArguments).map { " \($0)" } ?? ""
    }
}
