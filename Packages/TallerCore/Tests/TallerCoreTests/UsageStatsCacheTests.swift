import Foundation
import Testing
@testable import TallerCore

@Suite struct UsageStatsCacheTests {
    private let now = Date(timeIntervalSince1970: 1_796_824_800)

    private func assistant(_ id: String, output: Int) -> String {
        let time = now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        return #"{"type":"assistant","sessionId":"s1","timestamp":"\#(time)","cwd":"/Users/a/acme2","message":{"id":"\#(id)","model":"claude-opus-5-5","content":[{"type":"tool_use","id":"t-\#(id)","name":"Bash","input":{}}],"usage":{"input_tokens":1,"output_tokens":\#(output),"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
    }

    private func user(_ uuid: String) -> String {
        let time = now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        return #"{"type":"user","uuid":"\#(uuid)","sessionId":"s1","timestamp":"\#(time)","cwd":"/Users/a/acme2","message":{"role":"user","content":"Hola"}}"#
    }

    private func makeDirs() throws -> (root: URL, cache: URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = base.appendingPathComponent("projects/p1")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (base.appendingPathComponent("projects"), base.appendingPathComponent(UsageStatsScanner.cacheFileName))
    }

    private func write(_ lines: [String], to url: URL) throws {
        try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: url)
    }

    private func append(_ line: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((line + "\n").utf8))
        try handle.close()
    }

    @Test("La caché guarda lo leído y, al cargarla, solo se lee lo añadido después")
    func guardaYSigue() throws {
        let (root, cache) = try makeDirs()
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let file = root.appendingPathComponent("p1/s1.jsonl")
        try write([user("u1"), assistant("m1", output: 10)], to: file)

        var first = UsageStatsScanner(root: root)
        first.update()
        try first.saveCache(to: cache)
        let permissions = try FileManager.default.attributesOfItem(atPath: cache.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)

        var loaded = try #require(UsageStatsScanner(cacheAt: cache, root: root))
        #expect(loaded.data == first.data)
        // Sin cambios en los transcripts no hay nada que releer ni que volver a guardar.
        let unchanged = loaded.update()
        #expect(!unchanged)

        try append(assistant("m2", output: 5), to: file)
        let changed = loaded.update()
        #expect(changed)
        #expect(loaded.data.messages.count == 2)
        #expect(loaded.data.messages["m1"]?.tools.values.first == "Bash")
        #expect(loaded.data.prompts.count == 1)
    }

    @Test("Un fichero sustituido por otro más grande se relee desde el principio")
    func ficheroSustituido() throws {
        let (root, cache) = try makeDirs()
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let file = root.appendingPathComponent("p1/s1.jsonl")
        try write([assistant("m1", output: 10)], to: file)
        var scanner = UsageStatsScanner(root: root)
        scanner.update()
        try scanner.saveCache(to: cache)

        // Otro fichero (otro inodo) en la misma ruta, con una línea nueva al principio.
        try FileManager.default.removeItem(at: file)
        try write([assistant("m0", output: 1), assistant("m1", output: 10), assistant("m2", output: 2)], to: file)
        var loaded = try #require(UsageStatsScanner(cacheAt: cache, root: root))
        loaded.update()
        #expect(Set(loaded.data.messages.keys) == ["m0", "m1", "m2"])
    }

    @Test("Se ignora una caché que no existe, rota o de otra carpeta de transcripts")
    func cacheInvalida() throws {
        let (root, cache) = try makeDirs()
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        #expect(UsageStatsScanner(cacheAt: cache, root: root) == nil)
        try Data("no es un plist".utf8).write(to: cache)
        #expect(UsageStatsScanner(cacheAt: cache, root: root) == nil)

        try write([assistant("m1", output: 10)], to: root.appendingPathComponent("p1/s1.jsonl"))
        var scanner = UsageStatsScanner(root: root)
        scanner.update()
        try scanner.saveCache(to: cache)
        #expect(UsageStatsScanner(cacheAt: cache, root: root.appendingPathComponent("p1")) == nil)
        #expect(UsageStatsScanner(cacheAt: cache, root: root) != nil)
    }
}
