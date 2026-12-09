import Foundation

/// Entorno de la shell de cada terminal.
public enum TerminalEnvironment {
    static let fallbackLANG = "en_US.UTF-8"
    /// Valor de `TERM_PROGRAM` en cada terminal.
    public static let termProgram = "Taller"

    /// Parte de `base` (el entorno de la app) y:
    /// - quita del entorno heredado las variables internas de una sesión de Claude Code
    ///   (`CLAUDECODE`, `CLAUDE_PID`, `CLAUDE_EFFORT`, `CLAUDE_CODE_*`, `CLAUDE_AGENT_SDK_*`,
    ///   `CLAUDE_PREVIEW_*`): si Taller se lanza desde una sesión de Claude Code, el `claude`
    ///   de cada terminal se creería una sesión hija/SDK con auth delegada en el host y diría
    ///   "Not logged in". No se quitan `ANTHROPIC_*` ni `CLAUDE_CONFIG_DIR` (configuración
    ///   legítima del usuario). Tampoco `extra`, que se aplica después;
    /// - quita `DYLD_*`;
    /// - quita las marcas de identidad de otro emulador de terminal, multiplexor o IDE (ver
    ///   `isForeignTerminalVariable`): si Taller se lanza desde Xcode o desde una shell dentro
    ///   de otra terminal, los programas de cada terminal (Claude Code incluido) se creerían
    ///   dentro de esa otra y activarían funciones que la vista de SwiftTerm no tiene. No se
    ///   quita configuración del usuario que no sea una marca de identidad (`TERMINFO`,
    ///   `EDITOR`, `GIT_*`…), salvo `GIT_ASKPASS` cuando es el de VS Code
    ///   (`VSCODE_GIT_ASKPASS_MAIN` presente): ese script depende de las `VSCODE_*` que se quitan;
    /// - fija `TERM`, `COLORTERM`, `TALLER_SESSION_ID` y `TERM_PROGRAM=Taller`; con `appVersion`
    ///   fija también `TERM_PROGRAM_VERSION` y con `bundleIdentifier`, `__CFBundleIdentifier`
    ///   (macOS lo hereda de la app que lanzó el proceso, y Claude Code lo mira antes que
    ///   `TERM_PROGRAM` para reconocer algunos IDE). Sin ellos, la versión heredada se quita y
    ///   `__CFBundleIdentifier` se deja como esté;
    /// - si no hay `LANG`, pone `<locale>.UTF-8`, o `en_US.UTF-8` si el identificador no
    ///   tiene la forma `ll_RR` o ese locale no está instalado;
    /// - aplica `extra` encima de todo.
    public static func make(
        base: [String: String],
        sessionID: UUID,
        extra: [String: String],
        locale: Locale,
        appVersion: String? = nil,
        bundleIdentifier: String? = nil,
        localeExists: (String) -> Bool = TerminalEnvironment.isInstalled
    ) -> [String: String] {
        let vscodeAskpass = base["VSCODE_GIT_ASKPASS_MAIN"] != nil
        var env = base.filter { key, _ in
            !key.hasPrefix("DYLD_") && !isClaudeSessionVariable(key) && !isForeignTerminalVariable(key)
                && !(vscodeAskpass && key == "GIT_ASKPASS")
        }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TALLER_SESSION_ID"] = sessionID.uuidString
        env["TERM_PROGRAM"] = termProgram
        if let appVersion, !appVersion.isEmpty { env["TERM_PROGRAM_VERSION"] = appVersion }
        if let bundleIdentifier, !bundleIdentifier.isEmpty { env["__CFBundleIdentifier"] = bundleIdentifier }
        if env["LANG"].map({ $0.isEmpty }) ?? true {
            env["LANG"] = lang(for: locale, localeExists: localeExists)
        }
        env.merge(extra) { _, new in new }
        return env
    }

    static func isClaudeSessionVariable(_ key: String) -> Bool {
        ["CLAUDECODE", "CLAUDE_PID", "CLAUDE_EFFORT"].contains(key)
            || ["CLAUDE_CODE_", "CLAUDE_AGENT_SDK_", "CLAUDE_PREVIEW_"].contains { key.hasPrefix($0) }
    }

    /// Marcas con las que una terminal, un multiplexor o la terminal integrada de un IDE se
    /// identifican ante los programas que corren dentro. Nombres exactos:
    /// - `TERM_PROGRAM`, `TERM_PROGRAM_VERSION`, `TERM_SESSION_ID`: Terminal.app, iTerm2 y otras;
    /// - `ITERM_SESSION_ID`, `ITERM_PROFILE`, `LC_TERMINAL`, `LC_TERMINAL_VERSION`: iTerm2;
    /// - `TERMINAL_EMULATOR`: terminal de los IDE de JetBrains;
    /// - `CURSOR_TRACE_ID`, `ZED_TERM`: terminales integradas de Cursor y Zed;
    /// - `TMUX`, `TMUX_PANE`, `STY`, `ZELLIJ`, `ZELLIJ_SESSION_NAME`, `ZELLIJ_PANE_ID`: sesión
    ///   de tmux, screen o zellij desde la que se lanzó la app (la terminal de Taller no está
    ///   dentro de ella).
    ///
    /// Y prefijos, que esas terminales reservan para sí: `KITTY_`, `WEZTERM_`, `GHOSTTY_`,
    /// `WARP_`, `ALACRITTY_` y `VSCODE_` (terminal integrada de VS Code y derivados).
    static func isForeignTerminalVariable(_ key: String) -> Bool {
        foreignTerminalNames.contains(key) || foreignTerminalPrefixes.contains { key.hasPrefix($0) }
    }

    static let foreignTerminalNames: Set<String> = [
        "TERM_PROGRAM", "TERM_PROGRAM_VERSION", "TERM_SESSION_ID",
        "ITERM_SESSION_ID", "ITERM_PROFILE", "LC_TERMINAL", "LC_TERMINAL_VERSION",
        "TERMINAL_EMULATOR", "CURSOR_TRACE_ID", "ZED_TERM",
        "TMUX", "TMUX_PANE", "STY", "ZELLIJ", "ZELLIJ_SESSION_NAME", "ZELLIJ_PANE_ID",
    ]

    static let foreignTerminalPrefixes = ["KITTY_", "WEZTERM_", "GHOSTTY_", "WARP_", "ALACRITTY_", "VSCODE_"]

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
