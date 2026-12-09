import Foundation
import Testing
@testable import TallerCore

@Suite struct GitChangesTests {
    private func z(_ parts: [String]) -> Data { Data(parts.map { $0 + "\0" }.joined().utf8) }

    @Test func estadosDeGitStatus() {
        let data = z([" M f.txt", " D borrar.txt", "A  bin.dat", "?? con espacio.txt", "UU conflicto.swift",
                      "AA ambos.swift", "MM mezclado.swift", "D  borrado-indice.txt"])
        let parsed = GitChanges.parseStatus(data)
        #expect(parsed.map(\.path) == ["f.txt", "borrar.txt", "bin.dat", "con espacio.txt", "conflicto.swift",
                                       "ambos.swift", "mezclado.swift", "borrado-indice.txt"])
        #expect(parsed.map(\.kind) == [.modified, .deleted, .added, .untracked, .conflicted,
                                       .conflicted, .modified, .deleted])
    }

    @Test func estadoVacioOMalFormado() {
        #expect(GitChanges.parseStatus(Data()).isEmpty)
        #expect(GitChanges.parseStatus(z(["x"])).isEmpty)
    }

    @Test func numstatConBinarios() {
        let parsed = GitChanges.parseNumstat(z(["2\t1\tf.txt", "-\t-\tbin.dat", "0\t1\tborrar.txt"]))
        #expect(parsed["f.txt"]?.added == 2)
        #expect(parsed["f.txt"]?.deleted == 1)
        #expect(parsed["bin.dat"]?.added == nil)
        #expect(parsed["bin.dat"]?.isBinary == true)
        #expect(parsed["borrar.txt"]?.deleted == 1)
    }

    @Test func diffUnificado() {
        let text = """
        diff --git a/f.txt b/f.txt
        index 1111..2222 100644
        --- a/f.txt
        +++ b/f.txt
        @@ -1,2 +1,3 @@
         a
        -b
        +B
        +c
        \\ No newline at end of file
        """
        let diff = GitChanges.parseDiff(text, maxLines: 100)
        #expect(diff.lines.map(\.kind) == [.hunk, .context, .removed, .added, .added, .meta])
        #expect(diff.lines.map(\.text) == ["@@ -1,2 +1,3 @@", "a", "b", "B", "c", "\\ No newline at end of file"])
        #expect(!diff.truncated)
        #expect(!diff.isBinary)
    }

    @Test func diffBinarioYCortado() {
        #expect(GitChanges.parseDiff("diff --git a/x b/x\nBinary files a/x and b/x differ", maxLines: 10).isBinary)
        let many = "@@ -1,5 +1,5 @@\n" + (1...5).map { "+l\($0)" }.joined(separator: "\n")
        let cut = GitChanges.parseDiff(many, maxLines: 3)
        #expect(cut.lines.count == 3)
        #expect(cut.truncated)
    }

    @Test func lineasEnormesSeCortan() {
        let long = String(repeating: "x", count: 5_000)
        let diff = GitChanges.parseDiff("@@ -1 +1 @@\n+" + long, maxLines: 10)
        #expect(diff.lines.last?.text.count == GitChanges.maxLineLength)
        #expect(diff.lines.last?.text.hasSuffix("…") == true)
        #expect(diff.truncated)
        let new = GitChanges.newFileDiff(Data(long.utf8), maxLines: 10)
        #expect(new.lines.first?.text.count == GitChanges.maxLineLength)
        #expect(new.truncated)
    }

    @Test func ficheroNuevoComoAnadido() {
        let diff = GitChanges.newFileDiff(Data("uno\ndos\n".utf8), maxLines: 100)
        #expect(diff.lines.map(\.kind) == [.added, .added])
        #expect(diff.lines.map(\.text) == ["uno", "dos"])
        #expect(GitChanges.newFileDiff(Data([0, 1, 2]), maxLines: 100).isBinary)
        #expect(GitChanges.newFileDiff(Data("a\nb\nc\n".utf8), maxLines: 2).truncated)
    }

    // MARK: Integración con git real

    private func git(_ args: [String], in dir: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir.path, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0, "git \(args)")
    }

    @Test func listaYDiffEnUnRepoReal() async throws {
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: repo) }
        try git(["init"], in: repo)
        try Data("a\nb\n".utf8).write(to: repo.appendingPathComponent("f.txt"))
        try Data("x\n".utf8).write(to: repo.appendingPathComponent("borrar.txt"))
        try git(["add", "."], in: repo)
        try git(["commit", "-m", "i"], in: repo)
        try Data("a\nB\nc\n".utf8).write(to: repo.appendingPathComponent("f.txt"))
        try FileManager.default.removeItem(at: repo.appendingPathComponent("borrar.txt"))
        try Data("nuevo\n".utf8).write(to: repo.appendingPathComponent("con espacio.txt"))

        guard case .files(_, let files) = await GitChanges.list(at: repo) else {
            Issue.record("no devolvió ficheros")
            return
        }
        let byPath = Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0) })
        #expect(byPath["f.txt"]?.kind == .modified)
        #expect(byPath["f.txt"]?.added == 2)
        #expect(byPath["f.txt"]?.deleted == 1)
        #expect(byPath["borrar.txt"]?.kind == .deleted)
        #expect(byPath["con espacio.txt"]?.kind == .untracked)

        let f = try #require(byPath["f.txt"])
        let fDiff = try #require(await GitChanges.diff(root: repo, file: f))
        #expect(fDiff.lines.filter { $0.kind == .added }.map(\.text) == ["B", "c"])
        let new = try #require(byPath["con espacio.txt"])
        let newDiff = try #require(await GitChanges.diff(root: repo, file: new))
        #expect(newDiff.lines.map(\.text) == ["nuevo"])
    }

    @Test func carpetaQueNoEsRepo() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(await GitChanges.list(at: dir) == .notRepo)
    }

    @Test func repoSinCommits() async throws {
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: repo) }
        try git(["init"], in: repo)
        try Data("hola\n".utf8).write(to: repo.appendingPathComponent("a.txt"))
        try git(["add", "a.txt"], in: repo)
        guard case .files(_, let files) = await GitChanges.list(at: repo) else {
            Issue.record("no devolvió ficheros")
            return
        }
        #expect(files.map(\.path) == ["a.txt"])
        #expect(files.first?.kind == .added)
        let first = try #require(files.first)
        let diff = try #require(await GitChanges.diff(root: repo, file: first))
        #expect(diff.lines.map(\.text) == ["hola"])
    }

    /// Sesión abierta en una subcarpeta: las rutas de git son desde la raíz, y un nombre con
    /// corchetes no es un patrón (no debe mezclar el diff con `fa.txt`).
    @Test func sesionEnUnaSubcarpetaYNombresConCorchetes() async throws {
        let repo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = repo.appendingPathComponent("app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: repo) }
        try git(["init"], in: repo)
        try Data("1\n".utf8).write(to: app.appendingPathComponent("f[ab].txt"))
        try Data("1\n".utf8).write(to: app.appendingPathComponent("fa.txt"))
        try git(["add", "."], in: repo)
        try git(["commit", "-m", "i"], in: repo)
        try Data("2\n".utf8).write(to: app.appendingPathComponent("f[ab].txt"))
        try Data("3\n".utf8).write(to: app.appendingPathComponent("fa.txt"))
        try Data("n\n".utf8).write(to: app.appendingPathComponent("nuevo.txt"))

        guard case .files(let root, let files) = await GitChanges.list(at: app) else {
            Issue.record("no devolvió ficheros")
            return
        }
        #expect(root.standardizedFileURL.resolvingSymlinksInPath().path
                == repo.standardizedFileURL.resolvingSymlinksInPath().path)
        #expect(files.map(\.path) == ["app/f[ab].txt", "app/fa.txt", "app/nuevo.txt"])

        let brackets = try #require(files.first)
        let diff = try #require(await GitChanges.diff(root: root, file: brackets))
        #expect(diff.lines.filter { $0.kind == .added }.map(\.text) == ["2"])
        let new = try #require(files.last)
        let newDiff = try #require(await GitChanges.diff(root: root, file: new))
        #expect(newDiff.lines.map(\.text) == ["n"])
    }

    // MARK: Ficheros sin seguimiento que no son ficheros normales

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Un enlace nuevo se enseña como lo guarda git: su destino, no lo que hay al otro lado.
    @Test func enlaceSimbolicoHaciaFueraDelRepoNoSeSigue() async throws {
        let outside = try tempDir()
        let repo = try tempDir()
        defer {
            try? FileManager.default.removeItem(at: outside)
            try? FileManager.default.removeItem(at: repo)
        }
        let secret = outside.appendingPathComponent("secreto.txt")
        try Data("CONTENIDO PRIVADO\n".utf8).write(to: secret)
        try git(["init"], in: repo)
        try FileManager.default.createSymbolicLink(atPath: repo.appendingPathComponent("enlace.txt").path,
                                                   withDestinationPath: secret.path)

        guard case .files(let root, let files) = await GitChanges.list(at: repo) else {
            Issue.record("no devolvió ficheros")
            return
        }
        let link = try #require(files.first { $0.path == "enlace.txt" })
        #expect(link.kind == .untracked)
        let diff = try #require(await GitChanges.diff(root: root, file: link))
        #expect(diff.lines.map(\.kind) == [.meta, .added])
        #expect(diff.lines.last?.text == secret.path)
        #expect(!diff.lines.contains { $0.text.contains("CONTENIDO PRIVADO") })
    }

    @Test func enlaceRotoORelativoSeEnsenaTalCual() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("roto")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../no/existe")
        let diff = try #require(GitChanges.readNewFile(link))
        #expect(diff.lines.last == DiffLine(kind: .added, text: "../no/existe"))
    }

    /// Abrir un FIFO sin escritor no vuelve nunca: no se debe ni intentar.
    @Test(.timeLimit(.minutes(1))) func fifoNoBloquea() async throws {
        let repo = try tempDir()
        defer { try? FileManager.default.removeItem(at: repo) }
        try git(["init"], in: repo)
        let fifo = repo.appendingPathComponent("tubo")
        #expect(mkfifo(fifo.path, 0o644) == 0)

        let direct = try #require(GitChanges.readNewFile(fifo))
        #expect(direct.lines.map(\.kind) == [.meta])
        #expect(direct.lines.first?.text.contains("FIFO") == true)

        // Y por el camino entero, tal como lo pide el panel (git puede o no listar un FIFO).
        let diff = try #require(await GitChanges.diff(root: repo, file: ChangedFile(path: "tubo", kind: .untracked)))
        #expect(diff.lines.map(\.kind) == [.meta])

        // Un enlace a un FIFO tampoco: se enseña el enlace.
        let link = repo.appendingPathComponent("enlace-al-tubo")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: fifo.path)
        let linked = try #require(GitChanges.readNewFile(link))
        #expect(linked.lines.last == DiffLine(kind: .added, text: fifo.path))
    }

    @Test func carpetaYFicheroQueNoExiste() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = try #require(GitChanges.readNewFile(dir))
        #expect(folder.lines.map(\.kind) == [.meta])
        #expect(GitChanges.readNewFile(dir.appendingPathComponent("no-existe")) == nil)
    }

    @Test func ficheroNormalSeSigueLeyendoYCortando() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let small = dir.appendingPathComponent("a.txt")
        try Data("uno\ndos\n".utf8).write(to: small)
        #expect(GitChanges.readNewFile(small)?.lines.map(\.text) == ["uno", "dos"])
        let big = dir.appendingPathComponent("grande.txt")
        try Data(String(repeating: "linea\n", count: GitChanges.maxBytes / 6 + 100).utf8).write(to: big)
        #expect(GitChanges.readNewFile(big)?.truncated == true)
    }
}
