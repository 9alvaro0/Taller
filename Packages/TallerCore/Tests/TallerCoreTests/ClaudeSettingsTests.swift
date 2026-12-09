import Foundation
import Testing
@testable import TallerCore

@Suite struct ClaudeSettingsTests {
    private func commands(_ settings: [String: Any], event: String) -> [String] {
        let hooks = settings["hooks"] as? [String: Any]
        let entries = hooks?[event] as? [[String: Any]] ?? []
        return entries.flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
    }

    @Test func tieneUnaClavePorEvento() {
        let settings = ClaudeSettings.tallerHooks(hookPath: "/x/taller-hook")
        let hooks = settings["hooks"] as? [String: Any]
        #expect(Set(hooks?.keys.map { $0 } ?? []) == Set(ClaudeSettings.hookEvents))
        #expect(ClaudeSettings.hookEvents.count == 10)
    }

    @Test func matcherSoloEnPreYPostToolUse() {
        let settings = ClaudeSettings.tallerHooks(hookPath: "/x/taller-hook")
        let hooks = settings["hooks"] as! [String: Any]
        for event in ClaudeSettings.hookEvents {
            let entry = (hooks[event] as! [[String: Any]])[0]
            if event == "PreToolUse" || event == "PostToolUse" {
                #expect(entry["matcher"] as? String == "*")
            } else {
                #expect(entry["matcher"] == nil)
            }
            let inner = (entry["hooks"] as! [[String: Any]])[0]
            #expect(inner["type"] as? String == "command")
        }
    }

    @Test func commandEmpiezaPorLaRutaEntrecomilladaConEspacios() {
        let path = "/Users/x/Library/Application Support/Taller/taller-hook"
        let settings = ClaudeSettings.tallerHooks(hookPath: path)
        for event in ClaudeSettings.hookEvents {
            #expect(commands(settings, event: event) == ["'\(path)' \(event)"])
        }
    }

    @Test func rutaConEspacioYComillaSimpleSeEscapa() {
        let path = "/Users/o'brien/App Support/taller-hook"
        let settings = ClaudeSettings.tallerHooks(hookPath: path)
        #expect(commands(settings, event: "Stop") == ["'/Users/o'\\''brien/App Support/taller-hook' Stop"])
    }

    @Test func comandoEscapadoEsEjecutableConSh() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("o'b rien \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("taller-hook")
        try "#!/bin/sh\necho \"arg=$1\"\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let settings = ClaudeSettings.tallerHooks(hookPath: script.path)
        let command = commands(settings, event: "Stop")[0]
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(out == "arg=Stop\n")
    }

    @Test func writeSessionSettingsEscribeJSONValidoYCreaDirectorio() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("sub")
        let url = dir.appendingPathComponent("settings.json")
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

        try ClaudeSettings.writeSessionSettings(hookPath: "/a b/taller-hook", to: url)
        let data = try Data(contentsOf: url)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let hooks = obj?["hooks"] as? [String: Any]
        #expect(hooks?.count == ClaudeSettings.hookEvents.count)
        #expect(commands(obj ?? [:], event: "SessionStart") == ["'/a b/taller-hook' SessionStart"])

        // Sobrescribir funciona.
        try ClaudeSettings.writeSessionSettings(hookPath: "/c/taller-hook", to: url)
        let again = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(commands(again ?? [:], event: "Stop") == ["'/c/taller-hook' Stop"])
    }
}
