import Foundation
import Testing
@testable import TallerCore

@Suite struct TerminalEnvironmentTests {
    let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    @Test func fijaTerminalYSesion() {
        let env = TerminalEnvironment.make(base: ["PATH": "/bin", "LANG": "C"], sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        #expect(env["PATH"] == "/bin")
        #expect(env["TERM"] == "xterm-256color")
        #expect(env["COLORTERM"] == "truecolor")
        #expect(env["TALLER_SESSION_ID"] == id.uuidString)
    }

    @Test func respetaLANGHeredado() {
        let env = TerminalEnvironment.make(base: ["LANG": "C"], sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        #expect(env["LANG"] == "C")
    }

    @Test func sinLANGUsaElLocaleActual() {
        let env = TerminalEnvironment.make(base: [:], sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        #expect(env["LANG"] == "es_ES.UTF-8")
    }

    @Test func LANGVacioCuentaComoAusente() {
        let env = TerminalEnvironment.make(base: ["LANG": ""], sessionID: id, extra: [:], locale: Locale(identifier: "pt_PT"))
        #expect(env["LANG"] == "pt_PT.UTF-8")
    }

    @Test func localeNoValidoUsaEnUS() {
        for raw in ["", "es", "x y"] {
            let env = TerminalEnvironment.make(base: [:], sessionID: id, extra: [:], locale: Locale(identifier: raw))
            #expect(env["LANG"] == "en_US.UTF-8", "locale \(raw)")
        }
    }

    @Test func quitaModificadoresDelIdentificador() {
        let env = TerminalEnvironment.make(base: [:], sessionID: id, extra: [:], locale: Locale(identifier: "es_ES@rg=uszzzz"))
        #expect(env["LANG"] == "es_ES.UTF-8")
    }

    @Test func localeNoInstaladoUsaEnUS() {
        let env = TerminalEnvironment.make(
            base: [:], sessionID: id, extra: [:], locale: Locale(identifier: "en_ES"),
            localeExists: { $0 != "en_ES.UTF-8" }
        )
        #expect(env["LANG"] == "en_US.UTF-8")
    }

    @Test func quitaCLAUDECODEyDYLD() {
        let base = ["CLAUDECODE": "1", "DYLD_LIBRARY_PATH": "/x", "DYLD_INSERT_LIBRARIES": "/y", "HOME": "/h", "LANG": "C"]
        let env = TerminalEnvironment.make(base: base, sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        #expect(env["CLAUDECODE"] == nil)
        #expect(!env.keys.contains { $0.hasPrefix("DYLD_") })
        #expect(env["HOME"] == "/h")
    }

    @Test func quitaVariablesDeSesionDeClaude() {
        let sesion = [
            "CLAUDECODE": "1", "CLAUDE_PID": "123", "CLAUDE_EFFORT": "high",
            "CLAUDE_CODE_CHILD_SESSION": "1", "CLAUDE_CODE_SIMPLE": "1",
            "CLAUDE_CODE_SDK_HAS_HOST_AUTH_REFRESH": "1", "CLAUDE_CODE_SESSION_ID": "s",
            "CLAUDE_CODE_MESSAGING_SOCKET": "/s", "CLAUDE_CODE_MESSAGING_TOKEN": "t",
            "CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_CODE_EXECPATH": "/c", "CLAUDE_CODE_HOST_X": "h",
            "CLAUDE_AGENT_SDK_MCP_NO_PREFIX": "1", "CLAUDE_AGENT_SDK_VERSION": "1",
            "CLAUDE_PREVIEW_CLASSIFIER_FLOOR": "1",
        ]
        let propias = ["ANTHROPIC_BASE_URL": "https://gw", "CLAUDE_CONFIG_DIR": "/cfg", "HOME": "/h", "PATH": "/bin"]
        let env = TerminalEnvironment.make(base: sesion.merging(propias) { a, _ in a }, sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        for key in sesion.keys { #expect(env[key] == nil, "\(key) debería quitarse") }
        for (key, value) in propias { #expect(env[key] == value, "\(key) debería conservarse") }
    }

    @Test func extraConservaClavesClaudeCode() {
        let env = TerminalEnvironment.make(
            base: ["CLAUDE_CODE_SESSION_ID": "heredada"], sessionID: id,
            extra: ["CLAUDE_CODE_FOO": "mia", "CLAUDE_PID": "7"], locale: Locale(identifier: "es_ES"))
        #expect(env["CLAUDE_CODE_SESSION_ID"] == nil)
        #expect(env["CLAUDE_CODE_FOO"] == "mia")
        #expect(env["CLAUDE_PID"] == "7")
    }

    @Test func extraGanaAlBase() {
        let env = TerminalEnvironment.make(base: ["TALLER_SOCKET": "/old", "LANG": "C"], sessionID: id, extra: ["TALLER_SOCKET": "/new"], locale: Locale(identifier: "es_ES"))
        #expect(env["TALLER_SOCKET"] == "/new")
    }

    @Test func seIdentificaComoTaller() {
        let env = TerminalEnvironment.make(base: ["LANG": "C"], sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        #expect(env["TERM_PROGRAM"] == "Taller")
        #expect(env["TERM_PROGRAM_VERSION"] == nil)
        #expect(env["__CFBundleIdentifier"] == nil)
    }

    @Test func quitaLaIdentidadDeOtraTerminal() {
        let ajenas = [
            "TERM_PROGRAM": "iTerm.app", "TERM_PROGRAM_VERSION": "3.6.6", "TERM_SESSION_ID": "w0t0p0:ABC",
            "ITERM_SESSION_ID": "w0t0p0:ABC", "ITERM_PROFILE": "Default",
            "LC_TERMINAL": "iTerm2", "LC_TERMINAL_VERSION": "3.6.6",
            "KITTY_WINDOW_ID": "1", "KITTY_PID": "42", "KITTY_LISTEN_ON": "unix:/k",
            "WEZTERM_PANE": "0", "WEZTERM_EXECUTABLE": "/w", "GHOSTTY_RESOURCES_DIR": "/g", "GHOSTTY_BIN_DIR": "/g",
            "WARP_IS_LOCAL_SHELL_SESSION": "1", "ALACRITTY_LOG": "/a", "ALACRITTY_WINDOW_ID": "9",
            "VSCODE_INJECTION": "1", "VSCODE_GIT_IPC_HANDLE": "/v", "VSCODE_GIT_ASKPASS_MAIN": "/cursor/askpass-main.js",
            "GIT_ASKPASS": "/cursor/askpass.sh",
            "CURSOR_TRACE_ID": "t", "ZED_TERM": "true", "TERMINAL_EMULATOR": "JetBrains-JediTerm",
            "TMUX": "/tmp/tmux-501/default,1,0", "TMUX_PANE": "%0", "STY": "1.tty", "ZELLIJ": "0",
            "ZELLIJ_SESSION_NAME": "s", "ZELLIJ_PANE_ID": "1",
        ]
        let env = TerminalEnvironment.make(base: ajenas.merging(["LANG": "C"]) { a, _ in a }, sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        for key in ajenas.keys where key != "TERM_PROGRAM" { #expect(env[key] == nil, "\(key) debería quitarse") }
        #expect(env["TERM_PROGRAM"] == "Taller")
    }

    @Test func conservaLoQueNoEsIdentidadDeTerminal() {
        let propias = [
            "PATH": "/bin", "HOME": "/h", "SHELL": "/bin/zsh", "EDITOR": "code -w", "TERMINFO": "/ti",
            "TERMINFO_DIRS": "/tis", "GIT_ASKPASS": "/usr/local/bin/askpass", "GIT_EDITOR": "vim",
            "LC_ALL": "es_ES.UTF-8", "LC_CTYPE": "UTF-8", "TERMINAL": "kitty", "KITTYCONF": "x", "WARPDRIVE": "x",
            "__CFBundleIdentifier": "com.googlecode.iterm2", "SSH_AUTH_SOCK": "/s", "LANG": "C",
        ]
        let env = TerminalEnvironment.make(base: propias, sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"))
        for (key, value) in propias { #expect(env[key] == value, "\(key) debería conservarse") }
    }

    @Test func fijaVersionYBundleDeLaApp() {
        let base = ["TERM_PROGRAM_VERSION": "3.6.6", "__CFBundleIdentifier": "com.googlecode.iterm2", "LANG": "C"]
        let env = TerminalEnvironment.make(
            base: base, sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"),
            appVersion: "1.0", bundleIdentifier: "local.taller.app")
        #expect(env["TERM_PROGRAM_VERSION"] == "1.0")
        #expect(env["__CFBundleIdentifier"] == "local.taller.app")
    }

    @Test func versionVaciaNoSeFija() {
        let env = TerminalEnvironment.make(
            base: ["TERM_PROGRAM_VERSION": "3.6.6", "LANG": "C"], sessionID: id, extra: [:], locale: Locale(identifier: "es_ES"),
            appVersion: "", bundleIdentifier: "")
        #expect(env["TERM_PROGRAM_VERSION"] == nil)
        #expect(env["__CFBundleIdentifier"] == nil)
    }

    @Test func extraGanaALaIdentidad() {
        let env = TerminalEnvironment.make(
            base: ["TERM_PROGRAM": "iTerm.app", "LANG": "C"], sessionID: id,
            extra: ["TERM_PROGRAM": "Otra", "TERM_PROGRAM_VERSION": "9", "KITTY_WINDOW_ID": "3"],
            locale: Locale(identifier: "es_ES"), appVersion: "1.0")
        #expect(env["TERM_PROGRAM"] == "Otra")
        #expect(env["TERM_PROGRAM_VERSION"] == "9")
        #expect(env["KITTY_WINDOW_ID"] == "3")
    }
}
