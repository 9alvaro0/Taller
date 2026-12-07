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
