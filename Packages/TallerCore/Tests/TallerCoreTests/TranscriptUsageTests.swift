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
}
