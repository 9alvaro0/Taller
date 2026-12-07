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
}
