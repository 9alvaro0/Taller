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

    @Test func extraGanaAlBase() {
        let env = TerminalEnvironment.make(base: ["TALLER_SOCKET": "/old", "LANG": "C"], sessionID: id, extra: ["TALLER_SOCKET": "/new"], locale: Locale(identifier: "es_ES"))
        #expect(env["TALLER_SOCKET"] == "/new")
    }
}
