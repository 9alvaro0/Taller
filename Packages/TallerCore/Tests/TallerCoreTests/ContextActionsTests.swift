import Foundation
import Testing
@testable import TallerCore

@Suite struct ContextActionsTests {
    @Test func sinAccionesPorDebajoDelSetenta() {
        #expect(ContextActions.actions(level: .normal, handoffAvailable: true).isEmpty)
        #expect(ContextActions.actions(level: .notice, handoffAvailable: true).isEmpty)
    }

    @Test func alSetentaSoloCompactar() {
        let actions = ContextActions.actions(level: .warning, handoffAvailable: true)
        #expect(actions.map(\.command) == ["/compact"])
        #expect(actions.allSatisfy { !$0.needsConfirmation })
    }

    @Test func alOchentaYCincoHandoffYClear() {
        let actions = ContextActions.actions(level: .critical, handoffAvailable: true)
        #expect(actions.map(\.command) == ["/compact", "/handoff", "/clear"])
        #expect(actions.first { $0.command == "/clear" }?.needsConfirmation == true)
        #expect(actions.first { $0.command == "/handoff" }?.needsConfirmation == false)
    }

    @Test func sinSkillDeHandoffNoSeOfrece() {
        let actions = ContextActions.actions(level: .critical, handoffAvailable: false)
        #expect(actions.map(\.command) == ["/compact", "/clear"])
    }

    @Test func detectaLaSkillDeHandoff() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(!ContextActions.handoffAvailable(claudeHome: home))

        let skill = home.appendingPathComponent("skills/handoff")
        try FileManager.default.createDirectory(at: skill, withIntermediateDirectories: true)
        #expect(!ContextActions.handoffAvailable(claudeHome: home), "carpeta sin SKILL.md")
        try Data("---\nname: handoff\n---\n".utf8).write(to: skill.appendingPathComponent("SKILL.md"))
        #expect(ContextActions.handoffAvailable(claudeHome: home))

        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: other) }
        let commands = other.appendingPathComponent("commands")
        try FileManager.default.createDirectory(at: commands, withIntermediateDirectories: true)
        try Data("Haz un handoff".utf8).write(to: commands.appendingPathComponent("handoff.md"))
        #expect(ContextActions.handoffAvailable(claudeHome: other))
    }
}
