import Foundation
import Testing
@testable import TallerCore

@Suite struct ConversationHistoryTests {
    static let idA = "11111111-1111-4111-8111-111111111111"
    static let idB = "22222222-2222-4222-8222-222222222222"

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
        ], to: project.appendingPathComponent("\(Self.idA).jsonl"), modified: now.addingTimeInterval(-7_200))
        try write([user("mira el fallo del build")],
                  to: project.appendingPathComponent("\(Self.idB).jsonl"), modified: now.addingTimeInterval(-60))
        // Vacía (solo metadatos), un subagente y algo que no es .jsonl: fuera.
        try write([#"{"type":"custom-title","customTitle":"x"}"#],
                  to: project.appendingPathComponent("\(UUID().uuidString).jsonl"), modified: now)
        try write([user("subagente")], to: project.appendingPathComponent("sub/subagents/s.jsonl"), modified: now)
        try write([user("nota")], to: project.appendingPathComponent("notas.txt"), modified: now)

        let list = ConversationHistory.list(folder: folder, root: root)
        #expect(list.map(\.id) == [Self.idB, Self.idA])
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
        try write(lines, to: project.appendingPathComponent("\(UUID().uuidString).jsonl"), modified: Date())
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
        // Un id que empieza por `-` se leería como opción de `claude`.
        #expect(!ConversationHistory.isSafeID("--dangerously-skip-permissions"))
        #expect(!ConversationHistory.isSafeID("aaaa"))
    }

    /// Claude Code guarda bajo la ruta real (sin enlaces simbólicos).
    @Test func carpetaEnlazadaUsaLaRutaReal() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let real = base.appendingPathComponent("real/repo")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = base.appendingPathComponent("enlace")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let root = base.appendingPathComponent("projects")
        let realPath = real.resolvingSymlinksInPath().path
        let project = root.appendingPathComponent(ConversationHistory.encodedFolderName(realPath))
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try write([user("hola")], to: project.appendingPathComponent("\(Self.idA).jsonl"), modified: Date())

        #expect(ConversationHistory.list(folder: link.path, root: root).map(\.id) == [Self.idA])
    }

    /// Más de 200 caracteres: Claude Code corta y añade `-<hash>`; se confirma por el `cwd`.
    @Test func rutaLargaCortadaConHash() throws {
        let folder = "/Users/a/" + String(repeating: "carpeta-larga/", count: 18) + "repo"
        let encoded = ConversationHistory.encodedFolderName(folder)
        #expect(encoded.count > 200)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let mine = root.appendingPathComponent(String(encoded.prefix(200)) + "-abc123")
        let other = root.appendingPathComponent(String(encoded.prefix(200)) + "-zzz999")
        try FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let cwd = #"{"type":"user","cwd":"\#(folder)","message":{"role":"user","content":"mío"}}"#
        let otherCwd = #"{"type":"user","cwd":"\#(folder)-otra","message":{"role":"user","content":"de otra"}}"#
        try write([cwd], to: mine.appendingPathComponent("\(Self.idA).jsonl"), modified: Date())
        try write([otherCwd], to: other.appendingPathComponent("\(Self.idB).jsonl"), modified: Date())

        let list = ConversationHistory.list(folder: folder, root: root)
        #expect(list.map(\.id) == [Self.idA])
    }
}
