import Foundation
import Testing
@testable import TallerCore

@Suite("ProjectFolders")
struct ProjectFoldersTests {
    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func listaSoloCarpetasVisiblesYNoPaquetes() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        for d in ["A", "b/.git", ".oculta", "X.xcworkspace", "Y.xcodeproj"] {
            try fm.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        try "x".write(to: root.appendingPathComponent("f.txt"), atomically: true, encoding: .utf8)
        let list = ProjectFolders.list(in: root)
        #expect(list.map(\.name) == ["A", "b"])
        #expect(list.map(\.isGitRepo) == [false, true])
        #expect(list[0].path == root.appendingPathComponent("A").path)
    }

    @Test func ramaDesdeGitHEADSinLanzarGit() throws {
        let root = try makeDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let repo = root.appendingPathComponent("r")
        try fm.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try "ref: refs/heads/feature/ACT2-1\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        #expect(ProjectFolders.branch(atRepo: repo.path) == "feature/ACT2-1")

        try "0123456789abcdef\n".write(to: repo.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        #expect(ProjectFolders.branch(atRepo: repo.path) == "0123456")

        // Worktree: .git es un fichero que apunta a su gitdir.
        let wt = root.appendingPathComponent("wt"), gitdir = root.appendingPathComponent("r/.git/worktrees/wt")
        try fm.createDirectory(at: wt, withIntermediateDirectories: true)
        try fm.createDirectory(at: gitdir, withIntermediateDirectories: true)
        try "gitdir: \(gitdir.path)\n".write(to: wt.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        try "ref: refs/heads/feat/x\n".write(to: gitdir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        #expect(ProjectFolders.branch(atRepo: wt.path) == "feat/x")

        #expect(ProjectFolders.branch(atRepo: root.path) == nil)
    }

    @Test func raizInexistenteDaVacio() {
        #expect(ProjectFolders.list(in: URL(fileURLWithPath: "/no/existe/\(UUID())")).isEmpty)
    }

    @Test func recientesAlPrincipioSinRepetirYMax8() {
        let list = (1...8).map { "/p\($0)" }
        let updated = ProjectFolders.addingRecent("/p5", to: list)
        #expect(updated.first == "/p5")
        #expect(updated.count == 8)
        #expect(updated.filter { $0 == "/p5" }.count == 1)
        let withNew = ProjectFolders.addingRecent("/nuevo", to: list)
        #expect(withNew.count == 8)
        #expect(withNew.first == "/nuevo")
        #expect(!withNew.contains("/p8"))
    }

    @Test func nombresConNumeroSoloSiSeRepite() {
        let a1 = SessionRecord(path: "/x/A"), b = SessionRecord(path: "/x/B")
        let a2 = SessionRecord(path: "/x/A"), a3 = SessionRecord(path: "/x/A/")
        let names = ProjectFolders.displayNames([a1, b, a2, a3])
        #expect(names[a1.id] == "A")
        #expect(names[b.id] == "B")
        #expect(names[a2.id] == "A · 2")
        #expect(names[a3.id] == "A · 3")
        let after = ProjectFolders.displayNames([b, a2, a3])
        #expect(after[a2.id] == "A")
        #expect(after[a3.id] == "A · 2")
    }

    @Test func compartidasAlCargarSoloLasQueRepitenCarpeta() {
        let a1 = SessionRecord(path: "/x/A"), b = SessionRecord(path: "/x/B"), a2 = SessionRecord(path: "/x/A/")
        #expect(ProjectFolders.sharedFolderIDs([a1, b, a2]) == [a1.id, a2.id])
        #expect(ProjectFolders.sharedFolderIDs([b]).isEmpty)
    }

    @Test func claveDeCarpetaUnificaSymlinkYBarraFinal() throws {
        let name = "taller-key-\(UUID().uuidString)"
        let real = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(name)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: real) }
        #expect(ProjectFolders.folderKey("/tmp/\(name)/") == ProjectFolders.folderKey(real.path))
        #expect(ProjectFolders.folderKey("/tmp/\(name)") != ProjectFolders.folderKey("/tmp/otra-\(name)"))
    }

    @Test func addNewDuplicaYRecordsAtPathLasDevuelve() throws {
        let name = "taller-repo-\(UUID().uuidString)"
        let real = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(name)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: real) }
        var registry = SessionRegistry()
        let first = registry.addNew(path: "/tmp/\(name)/")
        let second = registry.addNew(path: "/tmp/\(name)")
        #expect(first.id != second.id)
        #expect(second.path == "/tmp/\(name)")
        #expect(registry.records(atPath: real.path).map(\.id) == [first.id, second.id])
        #expect(registry.records(atPath: "/tmp/otro-\(UUID().uuidString)").isEmpty)
    }

    @Test func restoreSinIdYSinContinueEmpiezaDeCero() {
        let r = SessionRecord(path: "/tmp/a", claudeWasRunning: true)
        let command = LaunchCommand.make(record: r, mode: .restore, settingsPath: "/tmp/s.json", allowContinue: false)
        #expect(command == #"claude --settings '/tmp/s.json'; exec "$SHELL" -l"#)
        #expect(LaunchCommand.claudeOnly(record: r, settingsPath: "/tmp/s.json", allowContinue: false)
                == "claude --settings '/tmp/s.json'")
        let withID = SessionRecord(path: "/tmp/a", claudeSessionID: "id1", claudeWasRunning: true)
        #expect(LaunchCommand.make(record: withID, mode: .restore, settingsPath: "/tmp/s.json", allowContinue: false)
                .hasPrefix("claude --resume 'id1'"))
    }
}
