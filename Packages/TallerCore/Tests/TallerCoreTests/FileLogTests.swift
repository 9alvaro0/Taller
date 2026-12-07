import Foundation
import Testing
import TallerCore

@Suite struct FileLogTests {
    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func escribeUnaLineaPorEntradaConFechaYCategoria() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = FileLog(url: dir.appendingPathComponent("taller.log"))
        log.write("uno", category: "AppModel", date: Date(timeIntervalSince1970: 0))
        log.write("dos\ncon salto", category: "Spotify", date: Date(timeIntervalSince1970: 60))
        let text = try String(contentsOf: log.url, encoding: .utf8)
        #expect(text == "1970-01-01T00:00:00Z [AppModel] uno\n1970-01-01T00:01:00Z [Spotify] dos con salto\n")
    }

    @Test func elFicheroSoloLoLeeElUsuario() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = FileLog(url: dir.appendingPathComponent("taller.log"))
        log.write("x", category: "c")
        let attrs = try FileManager.default.attributesOfItem(atPath: log.url.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func rotaAlPasarDelTamanoYConservaUnaSolaRotacion() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = FileLog(url: dir.appendingPathComponent("taller.log"), maxBytes: 100)
        let msg = String(repeating: "a", count: 40)
        for _ in 0..<10 { log.write(msg, category: "c") }
        let current = try Data(contentsOf: log.url)
        let rotated = try Data(contentsOf: log.rotatedURL)
        #expect(current.count <= 100)
        #expect(rotated.count <= 100)
        #expect(!rotated.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names == ["taller.log", "taller.log.1"])
    }

    @Test func escriturasConcurrentesNoSeMezclan() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = FileLog(url: dir.appendingPathComponent("taller.log"))
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<50 { group.addTask { log.write("mensaje \(i)", category: "c") } }
        }
        let lines = try String(contentsOf: log.url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 50)
        #expect(lines.allSatisfy { $0.contains("[c] mensaje ") })
    }
}
