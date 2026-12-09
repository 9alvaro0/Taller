import Foundation
import Testing
@testable import TallerCore

@Suite struct TranscriptUsageTests {
    private func assistant(_ id: String, input: Int, output: Int, cacheRead: Int = 0, cacheCreation: Int = 0) -> String {
        #"{"type":"assistant","message":{"id":"\#(id)","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_input_tokens":\#(cacheRead),"cache_creation_input_tokens":\#(cacheCreation)}}}"#
    }

    private func makeFile(_ lines: [String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jsonl")
        try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: url)
        return url
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    @Test func sumaMensajesYCuentaUnaVezCadaId() throws {
        let url = try makeFile([
            #"{"type":"user","message":{"content":"hola"}}"#,
            assistant("m1", input: 10, output: 5, cacheRead: 100),
            assistant("m1", input: 10, output: 5, cacheRead: 100),
            assistant("m2", input: 3, output: 7, cacheCreation: 50),
            "no es json",
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        let opened = reader.update()
        #expect(opened)
        #expect(reader.total == TokenUsage(input: 13, output: 12, cacheRead: 100, cacheCreation: 50))
        #expect(reader.total.total == 175)
        #expect(reader.last?.context == 53)
    }

    @Test func ignoraMensajesDeSubagentes() throws {
        let sidechain = #"{"type":"assistant","isSidechain":true,"message":{"id":"s1","usage":{"input_tokens":999,"output_tokens":999}}}"#
        let url = try makeFile([assistant("m1", input: 10, output: 5), sidechain])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        reader.update()
        #expect(reader.total == TokenUsage(input: 10, output: 5))
        #expect(reader.last?.context == 10)
    }

    @Test func leeSoloLoNuevoYEsperaALineasCompletas() throws {
        let url = try makeFile([assistant("m1", input: 1, output: 1)])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        reader.update()
        #expect(reader.total.total == 2)

        let line = assistant("m2", input: 10, output: 10)
        try append(String(line.prefix(20)), to: url)
        reader.update()
        #expect(reader.total.total == 2)
        try append(String(line.dropFirst(20)) + "\n", to: url)
        reader.update()
        #expect(reader.total.total == 22)
    }

    @Test func ficheroReescritoMasCortoEmpiezaDeCero() throws {
        let url = try makeFile([assistant("m1", input: 100, output: 100), assistant("m2", input: 100, output: 100)])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        reader.update()
        try Data((assistant("m3", input: 1, output: 2) + "\n").utf8).write(to: url)
        reader.update()
        #expect(reader.total == TokenUsage(input: 1, output: 2))
    }

    @Test func ficheroInexistenteNoRevienta() {
        var reader = TranscriptUsageReader(path: "/no/existe.jsonl")
        let opened = reader.update()
        #expect(opened == false)
        #expect(reader.total.total == 0)
        #expect(reader.last == nil)
    }

    @Test func rutaDelTranscriptDelHook() {
        let ok = Data(#"{"session_id":"x","transcript_path":"/Users/a/.claude/projects/p/x.jsonl"}"#.utf8)
        #expect(TranscriptUsageReader.transcriptPath(fromHookPayload: ok) == "/Users/a/.claude/projects/p/x.jsonl")
        #expect(TranscriptUsageReader.transcriptPath(fromHookPayload: Data(#"{"transcript_path":"rel.jsonl"}"#.utf8)) == nil)
        #expect(TranscriptUsageReader.transcriptPath(fromHookPayload: Data(#"{"transcript_path":"/etc/passwd"}"#.utf8)) == nil)
        #expect(TranscriptUsageReader.transcriptPath(fromHookPayload: Data("roto".utf8)) == nil)
    }

    @Test func recogeElUltimoTituloYElUltimoPrompt() throws {
        let url = try makeFile([
            #"{"type":"custom-title","customTitle":"Primer título","sessionId":"s"}"#,
            #"{"type":"last-prompt","lastPrompt":"hola","sessionId":"s"}"#,
            assistant("m1", input: 1, output: 1),
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        reader.update()
        #expect(reader.title == "Primer título")
        #expect(reader.lastPrompt == "hola")

        try append(#"{"type":"custom-title","customTitle":"Arreglar el login"}"# + "\n"
                   + #"{"type":"last-prompt","lastPrompt":""}"# + "\n", to: url)
        reader.update()
        #expect(reader.title == "Arreglar el login")
        // Un prompt vacío no borra el anterior.
        #expect(reader.lastPrompt == "hola")
    }

    @Test func elTituloPuestoGanaAlAutomatico() throws {
        let url = try makeFile([
            #"{"type":"ai-title","aiTitle":"HANDOFF.md paso 1","sessionId":"s"}"#,
            #"{"type":"last-prompt","lastPrompt":"dale"}"#,
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        reader.update()
        #expect(reader.title == "HANDOFF.md paso 1")

        try append(#"{"type":"custom-title","customTitle":"Login"}"# + "\n", to: url)
        reader.update()
        #expect(reader.title == "Login")
        // Un ai-title posterior no pisa el que puso el usuario (o Claude Code) a mano.
        try append(#"{"type":"ai-title","aiTitle":"Otro automático"}"# + "\n", to: url)
        reader.update()
        #expect(reader.title == "Login")
    }

    @Test func sinTituloNiPromptSonNil() throws {
        let url = try makeFile([assistant("m1", input: 1, output: 1)])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path)
        reader.update()
        #expect(reader.title == nil)
        #expect(reader.lastPrompt == nil)
    }

    @Test func temaDeLaSesion() {
        #expect(SessionText.topic(title: "Arreglar login", lastPrompt: "x") == "Arreglar login")
        #expect(SessionText.topic(title: nil, lastPrompt: "  mira\n el   fallo\tdel test ") == "mira el fallo del test")
        #expect(SessionText.topic(title: "   ", lastPrompt: "usa el prompt") == "usa el prompt")
        #expect(SessionText.topic(title: nil, lastPrompt: nil) == nil)
        #expect(SessionText.topic(title: nil, lastPrompt: " \n ") == nil)
        let long = String(repeating: "a", count: 200)
        let cut = SessionText.topic(title: long, lastPrompt: nil)
        #expect(cut?.count == 120)
        #expect(cut?.hasSuffix("…") == true)
    }

    @Test func tokensAbreviados() {
        #expect(SessionText.tokens(0) == "0")
        #expect(SessionText.tokens(850) == "850")
        #expect(SessionText.tokens(1_000) == "1 k")
        #expect(SessionText.tokens(12_345) == "12,3 k")
        #expect(SessionText.tokens(999_949) == "999,9 k")
        #expect(SessionText.tokens(999_999) == "1 M")
        #expect(SessionText.tokens(1_234_567) == "1,2 M")
        #expect(SessionText.tokens(-5) == "0")
    }

    // MARK: - Lectura a trozos

    private func write(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jsonl")
        try data.write(to: url)
        return url
    }

    /// Lo que la app lee del lector, para comparar dos lecturas.
    private func state(_ reader: TranscriptUsageReader) -> String {
        "\(reader.total) | \(String(describing: reader.last)) | \(reader.lastModel ?? "-") | \(reader.title ?? "-") | \(reader.lastPrompt ?? "-")"
    }

    /// Transcript sintético con un poco de todo: títulos, prompts, mensajes repetidos, subagentes,
    /// líneas rotas, UTF-8 inválido, líneas vacías y texto que menciona los marcadores sin serlo.
    private func sample() -> Data {
        var data = Data()
        func add(_ line: String) { data.append(Data((line + "\n").utf8)) }
        add(#"{"type":"custom-title","customTitle":"Uno"}"#)
        add(#"{"type":"user","message":{"content":"hola"}}"#)
        add(#"{"type":"assistant","message":{"id":"m1","model":"claude-test-1","usage":{"input_tokens":10,"output_tokens":5,"cache_read_input_tokens":100}}}"#)
        add(#"{"type":"assistant","message":{"id":"m1","model":"claude-test-1","usage":{"input_tokens":10,"output_tokens":5,"cache_read_input_tokens":100}}}"#)
        add("no es json")
        data.append(Data([0x7B, 0x22, 0xFF, 0xFE, 0x22] + Array(#""usage" "assistant" "last-prompt"}"#.utf8) + [0x0A]))
        add("")
        add(#"{"type":"ai-title","aiTitle":"Automático"}"#)
        add(#"{"type":"assistant","isSidechain":true,"message":{"id":"s1","usage":{"input_tokens":999,"output_tokens":999}}}"#)
        add(#"{"type":"last-prompt","lastPrompt":"segundo prompt"}"#)
        add(#"{"type":"user","message":{"content":"el \"usage\" del \"assistant\" y el \"custom-title\""}}"#)
        add(#"{"type":"assistant","message":{"id":"m2","model":"<synthetic>","usage":{"input_tokens":3,"output_tokens":7,"cache_creation_input_tokens":50}}}"#)
        // JSON válido con letras escapadas: el filtro por bytes no puede descartarlo.
        add(#"{"type":"assistant","message":{"id":"m3","usage":{"input_tokens":1,"output_tokens":1}}}"#)
        add(#"{"type":"custom-title","customTitle":"Dos"}"#)
        return data
    }

    private let sampleState = "TokenUsage(input: 14, output: 13, cacheRead: 100, cacheCreation: 50) | Optional(TallerCore.TokenUsage(input: 1, output: 1, cacheRead: 0, cacheCreation: 0)) | claude-test-1 | Dos | segundo prompt"

    @Test func elTamanoDeTrozoNoCambiaElResultado() throws {
        let url = try write(sample())
        defer { try? FileManager.default.removeItem(at: url) }
        for chunkSize in [1, 2, 7, 16, 64, 100, 4096, ChunkedLineReader.defaultChunkSize] {
            var reader = TranscriptUsageReader(path: url.path, chunkSize: chunkSize)
            reader.update()
            #expect(state(reader) == sampleState, "trozos de \(chunkSize)")
        }
    }

    @Test func muchasLecturasIncrementalesDanLoMismoQueUnaSola() throws {
        let data = sample()
        for chunkSize in [5, 64, ChunkedLineReader.defaultChunkSize] {
            let url = try write(Data())
            defer { try? FileManager.default.removeItem(at: url) }
            var reader = TranscriptUsageReader(path: url.path, chunkSize: chunkSize)
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            var written = 0
            while written < data.count {
                let piece = data[written..<min(written + 13, data.count)]
                try handle.write(contentsOf: piece)
                written += piece.count
                reader.update()
            }
            #expect(state(reader) == sampleState, "trozos de \(chunkSize)")
        }
    }

    @Test func unaLineaEnormeQueNoInteresaNoSeGuardaEnMemoria() throws {
        let first = assistant("m1", input: 1, output: 1)
        let last = assistant("m2", input: 2, output: 2)
        let huge = #"{"type":"user","message":{"content":""# + String(repeating: "x", count: 1_000_000) + #""}}"#
        // Lleva "usage" pero no "assistant": tampoco pasa el filtro.
        let hugeWithUsage = #"{"type":"user","toolUseResult":{"usage":{"input_tokens":9}},"content":""# + String(repeating: "y", count: 300_000) + #""}"#
        let url = try makeFile([first, huge, hugeWithUsage, last])
        defer { try? FileManager.default.removeItem(at: url) }

        let handle = try #require(FileHandle(forReadingAtPath: url.path))
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        var lines: [String] = []
        let result = ChunkedLineReader.read(handle, from: 0, to: size, chunkSize: 4096,
                                            filter: TranscriptUsageReader.lineFilter) {
            lines.append(String(decoding: $0, as: UTF8.self))
        }
        #expect(lines == [first, last])
        #expect(result.largestBuffer <= 4096)
        #expect(result.largestLine == 0)
        #expect(result.lineEnd == size)
        #expect(result.scannedEnd == size)

        var reader = TranscriptUsageReader(path: url.path, chunkSize: 4096)
        reader.update()
        #expect(reader.total == TokenUsage(input: 3, output: 3))
    }

    @Test func unaLineaUtilMasLargaQueElTrozoSeLeeEntera() throws {
        // Con cada relleno el marcador "usage" cae en un sitio distinto respecto al corte de trozo.
        for padding in 0..<70 {
            let big = #"{"type":"assistant","pad":""# + String(repeating: "p", count: padding)
                + #"","message":{"id":"big","model":"claude-test-2","content":""# + String(repeating: "z", count: 300)
                + #"","usage":{"input_tokens":40,"output_tokens":2}}}"#
            let url = try makeFile([assistant("m1", input: 1, output: 1), big, assistant("m2", input: 2, output: 2)])
            defer { try? FileManager.default.removeItem(at: url) }

            let handle = try #require(FileHandle(forReadingAtPath: url.path))
            defer { try? handle.close() }
            var count = 0
            let result = ChunkedLineReader.read(handle, from: 0, to: try handle.seekToEnd(), chunkSize: 64,
                                                filter: TranscriptUsageReader.lineFilter) { _ in count += 1 }
            #expect(count == 3)
            #expect(result.largestBuffer <= 64)
            #expect(result.largestLine == big.utf8.count)

            var reader = TranscriptUsageReader(path: url.path, chunkSize: 64)
            reader.update()
            #expect(reader.total == TokenUsage(input: 43, output: 5), "relleno \(padding)")
            #expect(reader.last == TokenUsage(input: 2, output: 2))
            #expect(reader.lastModel == "claude-test-2")
        }
    }

    @Test func unaUltimaLineaLargaAMediasSeRecogeCuandoSeCompleta() throws {
        let url = try makeFile([assistant("m1", input: 1, output: 1)])
        defer { try? FileManager.default.removeItem(at: url) }
        var reader = TranscriptUsageReader(path: url.path, chunkSize: 32)
        reader.update()

        let line = #"{"type":"assistant","message":{"id":"m2","content":""# + String(repeating: "c", count: 500)
            + #"","usage":{"input_tokens":10,"output_tokens":10}}}"#
        try append(String(line.prefix(400)), to: url)
        reader.update()
        #expect(reader.total.total == 2)
        reader.update()
        #expect(reader.total.total == 2, "sin cambios no hace nada")
        try append(String(line.dropFirst(400)), to: url)
        reader.update()
        #expect(reader.total.total == 2, "sin salto de línea final la línea aún no cuenta")
        try append("\n" + #"{"type":"last-prompt","lastPrompt":"sigue"}"#, to: url)
        reader.update()
        #expect(reader.total.total == 22)
        #expect(reader.lastPrompt == nil)
        try append("\n", to: url)
        reader.update()
        #expect(reader.lastPrompt == "sigue")
    }

    @Test func reescritoMasCortoQueLoVistoPeroMasLargoQueLaUltimaLineaCompleta() throws {
        let url = try makeFile([assistant("m1", input: 100, output: 100)])
        defer { try? FileManager.default.removeItem(at: url) }
        try append(String(repeating: "a", count: 400), to: url)
        var reader = TranscriptUsageReader(path: url.path, chunkSize: 64)
        reader.update()
        #expect(reader.total.total == 200)

        // Más corto que lo visto (línea + 400 bytes a medias), más largo que la línea completa.
        let other = #"{"type":"assistant","message":{"id":"m9","pad":""# + String(repeating: "b", count: 200)
            + #"","usage":{"input_tokens":1,"output_tokens":2}}}"#
        try Data((other + "\n").utf8).write(to: url)
        reader.update()
        #expect(reader.total == TokenUsage(input: 1, output: 2))
    }
}
