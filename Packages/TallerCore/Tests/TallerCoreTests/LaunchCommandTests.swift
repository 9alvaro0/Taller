import Foundation
import Testing
@testable import TallerCore

@Suite struct LaunchCommandTests {
    let settings = "/tmp/s.json"

    @Test func fresh() {
        let r = SessionRecord(path: "/tmp/a")
        #expect(LaunchCommand.make(record: r, mode: .fresh, settingsPath: settings)
            == #"claude --settings '/tmp/s.json'; exec "$SHELL" -l"#)
    }

    @Test func restoreConId() {
        let r = SessionRecord(path: "/tmp/a", claudeSessionID: "abc-1", claudeWasRunning: true)
        #expect(LaunchCommand.make(record: r, mode: .restore, settingsPath: settings)
            == #"claude --resume 'abc-1' --settings '/tmp/s.json'; exec "$SHELL" -l"#)
    }

    @Test func restoreSinId() {
        let r = SessionRecord(path: "/tmp/a", claudeWasRunning: true)
        #expect(LaunchCommand.make(record: r, mode: .restore, settingsPath: settings)
            == #"claude --continue --settings '/tmp/s.json'; exec "$SHELL" -l"#)
    }

    @Test func restoreSinClaude() {
        let r = SessionRecord(path: "/tmp/a", claudeSessionID: "abc", claudeWasRunning: false)
        #expect(LaunchCommand.make(record: r, mode: .restore, settingsPath: settings)
            == #"exec "$SHELL" -l"#)
    }

    @Test func idVacioSeTrataComoNil() {
        let r = SessionRecord(path: "/tmp/a", claudeSessionID: "", claudeWasRunning: true)
        #expect(LaunchCommand.make(record: r, mode: .restore, settingsPath: settings)
            == #"claude --continue --settings '/tmp/s.json'; exec "$SHELL" -l"#)
    }

    @Test func soloClaudeSinShellFinal() {
        let conID = SessionRecord(path: "/tmp/a", claudeSessionID: "abc-1", claudeWasRunning: false)
        #expect(LaunchCommand.claudeOnly(record: conID, settingsPath: settings)
            == #"claude --resume 'abc-1' --settings '/tmp/s.json'"#)
        let sinID = SessionRecord(path: "/tmp/a", claudeSessionID: "", claudeWasRunning: false)
        #expect(LaunchCommand.claudeOnly(record: sinID, settingsPath: settings)
            == #"claude --continue --settings '/tmp/s.json'"#)
    }

    @Test func argumentosDelRepoVanTrasSettingsEnTodosLosModos() {
        let args = "--model opus --permission-mode plan"
        let nuevo = SessionRecord(path: "/tmp/a", claudeArguments: args)
        #expect(LaunchCommand.make(record: nuevo, mode: .fresh, settingsPath: settings)
            == #"claude --settings '/tmp/s.json' --model opus --permission-mode plan; exec "$SHELL" -l"#)
        let conID = SessionRecord(path: "/tmp/a", claudeSessionID: "abc", claudeWasRunning: true, claudeArguments: args)
        #expect(LaunchCommand.make(record: conID, mode: .restore, settingsPath: settings)
            == #"claude --resume 'abc' --settings '/tmp/s.json' --model opus --permission-mode plan; exec "$SHELL" -l"#)
        #expect(LaunchCommand.claudeOnly(record: SessionRecord(path: "/tmp/a", claudeArguments: args), settingsPath: settings)
            == #"claude --continue --settings '/tmp/s.json' --model opus --permission-mode plan"#)
    }

    @Test func argumentosSeLimpianAUnaLinea() {
        #expect(SessionRecord.cleanArguments("  --model opus\n--verbose  ") == "--model opus --verbose")
        #expect(SessionRecord.cleanArguments(" \n ") == nil)
        #expect(SessionRecord.cleanArguments(nil) == nil)
        #expect(SessionRecord(path: "/tmp/a", claudeArguments: "   ").claudeArguments == nil)
    }

    @Test(arguments: [
        "--model opus",
        #"--append-system-prompt 'Responde en español; sé breve #1'"#,
        #"--append-system-prompt "di \"hola\" & adiós""#,
        #"--add-dir ruta\ con\ espacios"#,
        "",
    ])
    func argumentosValidos(_ args: String) {
        #expect(SessionRecord.argumentsProblem(args) == nil)
    }

    @Test(arguments: [
        "--model opus; rm -rf x",
        "--model opus & otra",
        "--x | y",
        "--append-system-prompt #x",
        "--x > fichero",
        "--x $(date)",
        "--x `date`",
        "--append-system-prompt 'sin cerrar",
        #"--x "sin cerrar"#,
        #"--x \"#,
    ])
    func argumentosQueRompenLaOrden(_ args: String) {
        #expect(SessionRecord.argumentsProblem(args) != nil)
    }

    @Test func argumentosInvalidosSeOmitenAlLanzar() {
        let r = SessionRecord(path: "/tmp/a", claudeArguments: "--model opus # comentario")
        #expect(LaunchCommand.make(record: r, mode: .fresh, settingsPath: settings)
            == #"claude --settings '/tmp/s.json'; exec "$SHELL" -l"#)
    }

    @Test func registroAntiguoSinArgumentosSeLeeYNuevoSeConserva() throws {
        let id = UUID()
        let old = try JSONDecoder().decode(
            SessionRecord.self, from: Data(#"{"id":"\#(id.uuidString)","path":"/tmp/a"}"#.utf8))
        #expect(old.claudeArguments == nil)
        let r = SessionRecord(path: "/tmp/a", claudeArguments: "--model opus")
        let back = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(r))
        #expect(back == r)
    }

    @Test func entrecomillaRutaConEspaciosYComillas() throws {
        let path = "/tmp/a b/it's.json"
        let r = SessionRecord(path: "/tmp/a")
        let cmd = LaunchCommand.make(record: r, mode: .fresh, settingsPath: path)
        let quoted = String(cmd.dropFirst("claude --settings ".count).prefix(while: { _ in true }))
        let arg = quoted.components(separatedBy: "; exec").first!
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "printf %s \(arg)"]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        #expect(String(decoding: data, as: UTF8.self) == path)
    }
}
