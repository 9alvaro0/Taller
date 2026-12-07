import Foundation

/// Entorno de la shell de cada terminal.
public enum TerminalEnvironment {
    static let fallbackLANG = "en_US.UTF-8"

    /// Parte de `base` (el entorno de la app) y:
    /// - quita `CLAUDECODE` (si no, Claude Code cree que corre dentro de otro) y `DYLD_*`;
    /// - fija `TERM`, `COLORTERM` y `TALLER_SESSION_ID`;
    /// - si no hay `LANG`, pone `<locale>.UTF-8`, o `en_US.UTF-8` si el identificador no
    ///   tiene la forma `ll_RR` o ese locale no está instalado;
    /// - aplica `extra` encima de todo.
    public static func make(
        base: [String: String],
        sessionID: UUID,
        extra: [String: String],
        locale: Locale,
        localeExists: (String) -> Bool = TerminalEnvironment.isInstalled
    ) -> [String: String] {
        var env = base.filter { key, _ in key != "CLAUDECODE" && !key.hasPrefix("DYLD_") }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TALLER_SESSION_ID"] = sessionID.uuidString
        if env["LANG"].map({ $0.isEmpty }) ?? true {
            env["LANG"] = lang(for: locale, localeExists: localeExists)
        }
        env.merge(extra) { _, new in new }
        return env
    }

    static func lang(for locale: Locale, localeExists: (String) -> Bool) -> String {
        // "es_ES@rg=uszzzz" → "es_ES".
        let id = locale.identifier.split(separator: "@", maxSplits: 1).first.map(String.init) ?? ""
        guard id.wholeMatch(of: /[a-z]{2,3}_[A-Z]{2}/) != nil else { return fallbackLANG }
        let candidate = id + ".UTF-8"
        return localeExists(candidate) ? candidate : fallbackLANG
    }

    /// `true` si existe `/usr/share/locale/<name>`.
    public static func isInstalled(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: "/usr/share/locale/" + name)
    }
}
