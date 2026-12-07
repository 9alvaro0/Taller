import Foundation
import Testing
@testable import TallerCore

@Suite("CompactWindow")
struct CompactWindowTests {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    @Test("Ventana por modelo")
    func perModel() {
        let json = #"{"autoCompactWindow": 300000, "modelSettings": {"claude-opus-5-5": {"effortLevel": "medium", "autoCompactWindow": 600000}}}"#
        #expect(CompactWindow.resolve(settings: data(json), model: "claude-opus-5-5", environment: [:]) == 600_000)
        #expect(CompactWindow.resolve(settings: data(json), model: "claude-opus-5-5[1m]", environment: [:]) == 600_000)
        #expect(CompactWindow.resolve(settings: data(json), model: "us.anthropic.claude-opus-5-5", environment: [:]) == 600_000)
        #expect(CompactWindow.resolve(settings: data(json), model: "claude-sonnet-5-5", environment: [:]) == 300_000)
    }

    @Test("La variable de entorno manda")
    func environment() {
        let json = #"{"autoCompactWindow": 300000}"#
        #expect(CompactWindow.resolve(settings: data(json), model: nil, environment: ["CLAUDE_CODE_AUTO_COMPACT_WINDOW": "400000"]) == 400_000)
    }

    @Test("Auto, valores pequeños, booleanos o sin ajustes: nada")
    func invalid() {
        #expect(CompactWindow.resolve(settings: data(#"{"autoCompactWindow": "auto"}"#), model: nil, environment: [:]) == nil)
        #expect(CompactWindow.resolve(settings: data(#"{"autoCompactWindow": 5000}"#), model: nil, environment: [:]) == nil)
        #expect(CompactWindow.resolve(settings: data(#"{"autoCompactWindow": true}"#), model: nil, environment: [:]) == nil)
        #expect(CompactWindow.resolve(settings: nil, model: "claude-opus-5-5", environment: [:]) == nil)
        #expect(CompactWindow.resolve(settings: data("no json"), model: nil, environment: [:]) == nil)
    }

    @Test("El caso de la statusline: 251 837 sobre 600k es el 42 %")
    func matchesStatusline() {
        #expect(ContextGauge(context: 251_837, window: 600_000).percent == 42)
    }

    @Test("Nombre canónico del modelo")
    func canonical() {
        #expect(CompactWindow.canonicalModel("claude-opus-4-5@20251101") == "claude-opus-4-5")
        #expect(CompactWindow.canonicalModel("claude-opus-4-5-20251101") == "claude-opus-4-5")
        #expect(CompactWindow.canonicalModel("Claude-Opus-5-5[1M]") == "claude-opus-5-5")
    }
}
