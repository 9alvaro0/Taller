import Foundation
import Testing
@testable import TallerCore

@Suite struct DailyUsageTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    /// 7 de diciembre de 2026, 15:00 en Madrid (14:00 UTC).
    private let now = Date(timeIntervalSince1970: 1_796_652_000)

    private func line(_ id: String, _ timestamp: String, cwd: String = "/Users/a/Desarrollo/ACME2",
                      input: Int, output: Int, cacheRead: Int = 0, cacheCreation: Int = 0, sidechain: Bool = false) -> String {
        #"{"type":"assistant","isSidechain":\#(sidechain),"timestamp":"\#(timestamp)","cwd":"\#(cwd)","message":{"id":"\#(id)","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_input_tokens":\#(cacheRead),"cache_creation_input_tokens":\#(cacheCreation)}}}"#
    }

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("p1/sesion/subagents"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("p2"), withIntermediateDirectories: true)
        return root
    }

    private func write(_ lines: [String], to url: URL, modified: Date? = nil) throws {
        try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: url)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    @Test func sumaSoloLoDeHoyUnaVezPorMensajeYConSubagentes() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try write([
            line("m0", "2026-12-06T22:59:59.000Z", input: 1000, output: 1000), // ayer en Madrid (23:59:59)
            line("m1", "2026-12-06T23:00:00.000Z", input: 10, output: 5, cacheRead: 100, cacheCreation: 20), // hoy 00:00
            line("m1", "2026-12-06T23:00:00.000Z", input: 10, output: 5, cacheRead: 100, cacheCreation: 20),
            #"{"type":"user","timestamp":"2026-12-07T10:00:00Z","message":{"content":"hola"}}"#,
            "no es json",
        ], to: root.appendingPathComponent("p1/sesion.jsonl"))
        try write([line("s1", "2026-12-07T09:00:00Z", input: 3, output: 2, sidechain: true)],
                  to: root.appendingPathComponent("p1/sesion/subagents/agente.jsonl"))
        try write([line("m2", "2026-12-07T13:00:00.5Z", cwd: "/Users/a/Desarrollo/Taller", input: 7, output: 1)],
                  to: root.appendingPathComponent("p2/otra.jsonl"))

        var scanner = DailyUsageScanner(root: root)
        let usage = scanner.update(now: now, calendar: calendar)
        #expect(usage.total == TokenUsage(input: 20, output: 8, cacheRead: 100, cacheCreation: 20))
        #expect(usage.fresh == 48)
        #expect(usage.byProject["ACME2"] == TokenUsage(input: 13, output: 7, cacheRead: 100, cacheCreation: 20))
        #expect(usage.byProject["Taller"] == TokenUsage(input: 7, output: 1))
        #expect(usage.topProjects(1).map(\.name) == ["ACME2"])
    }

    @Test func leeSoloLoNuevo() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("p2/x.jsonl")
        try write([line("a", "2026-12-07T10:00:00Z", input: 1, output: 1)], to: url)
        var scanner = DailyUsageScanner(root: root)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 2)

        let next = line("b", "2026-12-07T11:00:00Z", input: 5, output: 5)
        try append(String(next.prefix(30)), to: url)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 2, "línea a medias")
        try append(String(next.dropFirst(30)) + "\n", to: url)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 12)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 12, "sin cambios no suma dos veces")
    }

    @Test func ignoraFicherosQueNoSeTocaronHoy() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        // Contenido "de hoy" pero el fichero no se modificó hoy: ni se abre.
        try write([line("a", "2026-12-07T10:00:00Z", input: 9, output: 9)],
                  to: root.appendingPathComponent("p2/viejo.jsonl"), modified: now.addingTimeInterval(-2 * 86_400))
        var scanner = DailyUsageScanner(root: root)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 0)
    }

    @Test func alCambiarDeDiaEmpiezaDeCero() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("p2/x.jsonl")
        try write([line("a", "2026-12-07T10:00:00Z", input: 1, output: 1)], to: url)
        var scanner = DailyUsageScanner(root: root)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 2)

        try append(line("b", "2026-12-08T09:00:00Z", input: 4, output: 4) + "\n", to: url)
        let tomorrow = now.addingTimeInterval(86_400)
        // El fichero se tocó "mañana" (si no, el filtro por fecha de modificación lo saltaría).
        try FileManager.default.setAttributes([.modificationDate: tomorrow], ofItemAtPath: url.path)
        let usage = scanner.update(now: tomorrow, calendar: calendar)
        #expect(usage.fresh == 8)
        #expect(usage.byProject.keys.sorted() == ["ACME2"])
    }

    @Test func sinCarpetaNiRaiz() {
        var scanner = DailyUsageScanner(root: URL(fileURLWithPath: "/no/existe/\(UUID().uuidString)"))
        #expect(scanner.update(now: now, calendar: calendar) == DailyUsage())
    }
}
