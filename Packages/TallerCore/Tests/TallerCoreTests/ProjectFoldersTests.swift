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

    // MARK: Raíz configurable

    @Test(arguments: [nil, "", "   ", "\n"] as [String?])
    func raizSinValorOVaciaEsLaPorDefecto(_ stored: String?) {
        #expect(ProjectFolders.root(stored: stored) == ProjectFolders.defaultRoot)
        #expect(ProjectFolders.defaultRoot.path == NSHomeDirectory() + "/Desarrollo")
    }

    @Test(arguments: ["proyectos", "./proyectos", "~otro/proyectos"])
    func raizQueNoEsRutaAbsolutaVuelveALaPorDefecto(_ stored: String) {
        #expect(ProjectFolders.root(stored: stored) == ProjectFolders.defaultRoot)
    }

    @Test func raizExpandeLaTilde() {
        #expect(ProjectFolders.root(stored: "~/code").path == NSHomeDirectory() + "/code")
        #expect(ProjectFolders.root(stored: "~").path == NSHomeDirectory())
    }

    @Test func raizSinBarraFinalNiPuntos() {
        #expect(ProjectFolders.root(stored: "/tmp/proyectos/").path == "/tmp/proyectos")
        #expect(ProjectFolders.root(stored: "  /tmp/a/../proyectos/./ ").path == "/tmp/proyectos")
        #expect(ProjectFolders.root(stored: "/").path == "/")
    }

    @Test func raizLeidaDeUserDefaults() throws {
        let suite = "ProjectFoldersTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ProjectFolders.root(defaults: defaults) == ProjectFolders.defaultRoot)
        defaults.set("~/code/", forKey: ProjectFolders.rootKey)
        #expect(ProjectFolders.root(defaults: defaults).path == NSHomeDirectory() + "/code")
        defaults.set("", forKey: ProjectFolders.rootKey)
        #expect(ProjectFolders.root(defaults: defaults) == ProjectFolders.defaultRoot)
    }

    @Test func raizQueNoExisteOEsUnFicheroNoListaNada() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("fichero.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        #expect(ProjectFolders.list(in: ProjectFolders.root(stored: file.path)).isEmpty)
        #expect(ProjectFolders.list(in: ProjectFolders.root(stored: dir.path + "/no-existe")).isEmpty)
    }

    @Test func raizConBarraFinalOSymlinkNoDuplicaLosRecientes() throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let real = dir.appendingPathComponent("real")
        try fm.createDirectory(at: real.appendingPathComponent("App"), withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("enlace")
        try fm.createSymbolicLink(at: link, withDestinationURL: real)
        let recentKey = ProjectFolders.folderKey(real.appendingPathComponent("App").path)

        for stored in [real.path + "/", link.path, link.path + "/"] {
            let listed = ProjectFolders.list(in: ProjectFolders.root(stored: stored))
            #expect(listed.map(\.name) == ["App"])
            #expect(listed.map { ProjectFolders.folderKey($0.path) } == [recentKey])
        }
    }

    @Test func esLaRaizPorDefectoAunqueSeEscribaDeOtraForma() {
        #expect(ProjectFolders.isDefaultRoot(ProjectFolders.root(stored: nil)))
        #expect(ProjectFolders.isDefaultRoot(ProjectFolders.root(stored: "~/Desarrollo/")))
        #expect(!ProjectFolders.isDefaultRoot(ProjectFolders.root(stored: "~/code")))
    }

    @Test func rutaParaMostrarAbreviaLaCarpetaDeUsuario() {
        #expect(ProjectFolders.displayPath(ProjectFolders.defaultRoot) == "~/Desarrollo")
        #expect(ProjectFolders.displayPath(URL(fileURLWithPath: "/tmp/proyectos")) == "/tmp/proyectos")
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

    @Test func nombrePropioSustituyeAlDeCarpetaYNoCuentaParaElNumero() {
        let a1 = SessionRecord(path: "/x/A", customName: "Login")
        let a2 = SessionRecord(path: "/x/A"), a3 = SessionRecord(path: "/x/A")
        let names = ProjectFolders.displayNames([a1, a2, a3])
        #expect(names[a1.id] == "Login")
        #expect(names[a2.id] == "A")
        #expect(names[a3.id] == "A · 2")
    }

    @Test func nombrePropioSeLimpia() {
        #expect(SessionRecord.cleanName("  Login\nnuevo  ") == "Login nuevo")
        #expect(SessionRecord.cleanName("   ") == nil)
        #expect(SessionRecord.cleanName(nil) == nil)
        #expect(SessionRecord.cleanName(String(repeating: "x", count: 200))?.count == SessionRecord.maxNameLength)
        #expect(SessionRecord(path: "/x/A", customName: " ").customName == nil)
    }

    @Test func nombrePropioSobreviveAlGuardarYFaltaEnFicherosAntiguos() throws {
        let r = SessionRecord(path: "/x/A", customName: "Login")
        let decoded = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(r))
        #expect(decoded.customName == "Login")
        let old = #"{"id":"\#(UUID().uuidString)","path":"/x/A"}"#
        #expect(try JSONDecoder().decode(SessionRecord.self, from: Data(old.utf8)).customName == nil)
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
