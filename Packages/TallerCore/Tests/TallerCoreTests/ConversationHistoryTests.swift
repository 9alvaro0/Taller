import Foundation
import Testing
@testable import TallerCore

@Suite struct ConversationHistoryTests {
    @Test func carpetaCodificadaComoClaudeCode() {
        #expect(ConversationHistory.encodedFolderName("/Users/a/Desarrollo/Taller") == "-Users-a-Desarrollo-Taller")
        #expect(ConversationHistory.encodedFolderName("/Users/a/Desarrollo/Taller/.claude/worktrees/x-1")
                == "-Users-a-Desarrollo-Taller--claude-worktrees-x-1")
        #expect(ConversationHistory.encodedFolderName("/Users/a/Library/Application Support/Ñu")
                == "-Users-a-Library-Application-Support--u")
    }

    private func makeRoot(folder: String) throws -> (root: URL, project: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let project = root.appendingPathComponent(ConversationHistory.encodedFolderName(folder))
        try FileManager.default.createDirectory(at: project.appendingPathComponent("sub/subagents"),
                                                withIntermediateDirectories: true)
        return (root, project)
    }

    private func write(_ lines: [String], to url: URL, modified: Date) throws {
        try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    private func user(_ text: String, meta: Bool = false) -> String {
        let escaped = text.replacingOccurrences(of: "\"", with: "\\\"")
        return #"{"type":"user","isMeta":\#(meta),"message":{"role":"user","content":"\#(escaped)"}}"#
    }

    @Test func listaOrdenadaConTemaYUltimoPrompt() throws {
        let folder = "/Users/a/Desarrollo/ACME2"
        let (root, project) = try makeRoot(folder: folder)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        try write([
            user("<command-name>/clear</command-name>"),
            user("contexto", meta: true),
            user("arregla el login"),
            #"{"type":"ai-title","aiTitle":"Arreglar el login"}"#,
            #"{"type":"last-prompt","lastPrompt":"y ahora los tests"}"#,
        ], to: project.appendingPathComponent("aaaa.jsonl"), modified: now.addingTimeInterval(-7_200))
        try write([user("mira el fallo del build")],
                  to: project.appendingPathComponent("bbbb.jsonl"), modified: now.addingTimeInterval(-60))
        // Vacía (solo metadatos), un subagente y algo que no es .jsonl: fuera.
        try write([#"{"type":"custom-title","customTitle":"x"}"#],
                  to: project.appendingPathComponent("vacia.jsonl"), modified: now)
        try write([user("subagente")], to: project.appendingPathComponent("sub/subagents/s.jsonl"), modified: now)
        try write([user("nota")], to: project.appendingPathComponent("notas.txt"), modified: now)

        let list = ConversationHistory.list(folder: folder, root: root)
        #expect(list.map(\.id) == ["bbbb", "aaaa"])
        #expect(list[0].topic == "mira el fallo del build")
        #expect(list[0].lastPrompt == nil)
        #expect(list[1].topic == "Arreglar el login")
        #expect(list[1].lastPrompt == "y ahora los tests")
    }

    @Test func ficheroGrandeLeeElFinal() throws {
        let folder = "/Users/a/p"
        let (root, project) = try makeRoot(folder: folder)
        defer { try? FileManager.default.removeItem(at: root) }
        let filler = #"{"type":"assistant","message":{"content":"\#(String(repeating: "z", count: 1_000))"}}"#
        var lines = [user("primer prompt")]
        lines += Array(repeating: filler, count: 600)  // ~600 KB: el título no está en la cabeza
        lines.append(#"{"type":"custom-title","customTitle":"Título al final"}"#)
        try write(lines, to: project.appendingPathComponent("grande.jsonl"), modified: Date())
        let list = ConversationHistory.list(folder: folder, root: root)
        #expect(list.first?.topic == "Título al final")
    }

    @Test func carpetaSinConversaciones() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(ConversationHistory.list(folder: "/no/existe", root: root).isEmpty)
    }

    @Test func idsQueNoSonSegurosSeDescartan() {
        #expect(ConversationHistory.isSafeID("340df4a8-476e-4726-a9c2-0059acadc6a3"))
        #expect(!ConversationHistory.isSafeID("a b"))
        #expect(!ConversationHistory.isSafeID("$(rm)"))
        #expect(!ConversationHistory.isSafeID(""))
    }
}
