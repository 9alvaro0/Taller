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

    // MARK: - Lectura a trozos

    @Test func elTamanoDeTrozoNoCambiaElResultado() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        var data = Data()
        for text in [
            line("m0", "2026-12-06T22:59:59.000Z", input: 1000, output: 1000),
            line("m1", "2026-12-06T23:00:00.000Z", input: 10, output: 5, cacheRead: 100, cacheCreation: 20),
            line("m1", "2026-12-06T23:00:00.000Z", input: 10, output: 5, cacheRead: 100, cacheCreation: 20),
            #"{"type":"user","timestamp":"2026-12-07T10:00:00Z","message":{"content":"el \"usage\" del \"assistant\""}}"#,
            "no es json",
            "",
            line("m2", "2026-12-07T13:00:00.5Z", cwd: "/Users/a/Desarrollo/Taller", input: 7, output: 1),
        ] {
            data.append(Data((text + "\n").utf8))
        }
        // UTF-8 inválido con los marcadores dentro: pasa el filtro y se descarta al decodificar.
        data.append(Data([0x7B, 0x22, 0xFF, 0x22] + Array(#""usage" "assistant"}"#.utf8) + [0x0A]))
        try data.write(to: root.appendingPathComponent("p1/sesion.jsonl"))
        try write([line("s1", "2026-12-07T09:00:00Z", input: 3, output: 2, sidechain: true)],
                  to: root.appendingPathComponent("p1/sesion/subagents/agente.jsonl"))

        var expected = DailyUsage()
        expected.total = TokenUsage(input: 20, output: 8, cacheRead: 100, cacheCreation: 20)
        expected.byProject = [
            "ACME2": TokenUsage(input: 13, output: 7, cacheRead: 100, cacheCreation: 20),
            "Taller": TokenUsage(input: 7, output: 1),
        ]
        for chunkSize in [1, 5, 64, 300, ChunkedLineReader.defaultChunkSize] {
            var scanner = DailyUsageScanner(root: root, chunkSize: chunkSize)
            #expect(scanner.update(now: now, calendar: calendar) == expected, "trozos de \(chunkSize)")
            #expect(scanner.update(now: now, calendar: calendar) == expected, "trozos de \(chunkSize), segunda vez")
        }
    }

    @Test func muchasLecturasIncrementalesDanLoMismoQueUnaSola() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let lines = [
            line("a", "2026-12-07T10:00:00Z", input: 1, output: 1),
            #"{"type":"user","timestamp":"2026-12-07T10:00:01Z","message":{"content":"sigue"}}"#,
            line("b", "2026-12-07T11:00:00Z", cwd: "/Users/a/Desarrollo/Taller", input: 5, output: 5, cacheRead: 9),
            line("a", "2026-12-07T10:00:00Z", input: 1, output: 1),
            line("c", "2026-12-07T12:00:00Z", input: 2, output: 3, cacheCreation: 4),
        ]
        let whole = root.appendingPathComponent("p1/entero.jsonl")
        try write(lines, to: whole)
        var single = DailyUsageScanner(root: root)
        let expected = single.update(now: now, calendar: calendar)
        #expect(expected.fresh == 21)
        try FileManager.default.removeItem(at: whole)

        let url = root.appendingPathComponent("p2/poco-a-poco.jsonl")
        try Data().write(to: url)
        let data = Data(lines.map { $0 + "\n" }.joined().utf8)
        var scanner = DailyUsageScanner(root: root, chunkSize: 16)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        var written = 0
        while written < data.count {
            let piece = data[written..<min(written + 37, data.count)]
            try handle.write(contentsOf: piece)
            written += piece.count
            _ = scanner.update(now: now, calendar: calendar)
        }
        #expect(scanner.update(now: now, calendar: calendar) == expected)
    }

    @Test func unaLineaEnormeQueNoInteresaYOtraAMedias() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("p2/x.jsonl")
        let huge = #"{"type":"user","timestamp":"2026-12-07T10:00:00Z","toolUseResult":{"usage":{"input_tokens":9}},"content":""#
            + String(repeating: "x", count: 1_000_000) + #""}"#
        try write([line("a", "2026-12-07T10:00:00Z", input: 1, output: 1), huge,
                   line("b", "2026-12-07T10:00:02Z", input: 2, output: 2)], to: url)

        let handle = try #require(FileHandle(forReadingAtPath: url.path))
        defer { try? handle.close() }
        var count = 0
        let result = ChunkedLineReader.read(handle, from: 0, to: try handle.seekToEnd(), chunkSize: 4096,
                                            filter: DailyUsageScanner.lineFilter) { _ in count += 1 }
        #expect(count == 2)
        #expect(result.largestBuffer <= 4096)
        #expect(result.largestLine == 0)

        var scanner = DailyUsageScanner(root: root, chunkSize: 4096)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 6)

        // Una línea útil más larga que el trozo, escrita en dos veces y sin salto final al principio.
        let big = #"{"type":"assistant","timestamp":"2026-12-07T11:00:00Z","cwd":"/Users/a/Desarrollo/ACME2","message":{"id":"c","content":""#
            + String(repeating: "z", count: 10_000) + #"","usage":{"input_tokens":10,"output_tokens":10}}}"#
        try append(String(big.prefix(7_000)), to: url)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 6, "línea a medias")
        try append(String(big.dropFirst(7_000)), to: url)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 6, "sin salto de línea final")
        try append("\n", to: url)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 26)
    }

    @Test func ficheroReescritoMasCortoSeReleeEntero() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("p2/x.jsonl")
        try write([line("a", "2026-12-07T10:00:00Z", input: 1, output: 1)], to: url)
        try append(String(repeating: "a", count: 600), to: url)
        var scanner = DailyUsageScanner(root: root, chunkSize: 64)
        #expect(scanner.update(now: now, calendar: calendar).fresh == 2)

        // Más corto que lo visto, más largo que la última línea completa: se lee desde el principio.
        let other = #"{"type":"assistant","timestamp":"2026-12-07T12:00:00Z","cwd":"/Users/a/Desarrollo/ACME2","message":{"id":"z","pad":""#
            + String(repeating: "b", count: 200) + #"","usage":{"input_tokens":4,"output_tokens":4}}}"#
        try write([other], to: url)
        // Los ids ya vistos se conservan (como antes): "a" sigue contando y "z" se añade.
        #expect(scanner.update(now: now, calendar: calendar).fresh == 10)
    }
}
