import Foundation
import Testing
@testable import TallerCore

@Suite("GitWorktree")
struct GitWorktreeTests {
    @Test("Slug de la rama")
    func slug() {
        #expect(GitWorktree.slug("feat/login") == "feat-login")
        #expect(GitWorktree.slug("fix//añadir espacio") == "fix-a-adir-espacio")
        #expect(GitWorktree.slug("-raro-") == "raro")
    }

    @Test("Carpeta hermana del repo")
    func path() {
        #expect(GitWorktree.path(forRepo: "/Users/x/Desarrollo/ACME2", branch: "feat/login")
                == "/Users/x/Desarrollo/ACME2-feat-login")
        #expect(GitWorktree.path(forRepo: "/Users/x/Desarrollo/ACME2/", branch: "dev")
                == "/Users/x/Desarrollo/ACME2-dev")
    }

    @Test("Ahead/behind de rev-list")
    func aheadBehind() {
        #expect(GitInspector.parseAheadBehind("1\t3")! == (ahead: 3, behind: 1))
        #expect(GitInspector.parseAheadBehind("") == nil)
    }

    @Test("Worktree enlazado según rev-parse")
    func linked() {
        #expect(GitInspector.isLinkedWorktree(revParseOutput: ".git\n.git", in: "/tmp/r") == false)
        #expect(GitInspector.isLinkedWorktree(revParseOutput: "/r/.git/worktrees/x\n/r/.git", in: "/x") == true)
        #expect(GitInspector.isLinkedWorktree(revParseOutput: "", in: "/x") == false)
    }

    @Test("Motivo para no quitar un worktree según sus cambios")
    func removalBlocker() {
        #expect(GitWorktree.removalBlocker([]) == nil)
        #expect(GitWorktree.removalBlocker([ChangedFile(path: "a", kind: .untracked)])
                == "El worktree tiene 1 fichero nuevo sin seguimiento (sin `git add`). Haz commit o descártalos antes de eliminarlo.")
        #expect(GitWorktree.removalBlocker([ChangedFile(path: "a", kind: .untracked), ChangedFile(path: "b", kind: .untracked)])
                == "El worktree tiene 2 ficheros nuevos sin seguimiento (sin `git add`). Haz commit o descártalos antes de eliminarlo.")
        #expect(GitWorktree.removalBlocker([ChangedFile(path: "a", kind: .modified)])
                == "El worktree tiene 1 fichero con cambios sin commitear. Haz commit o descártalos antes de eliminarlo.")
        #expect(GitWorktree.removalBlocker([
            ChangedFile(path: "a", kind: .modified), ChangedFile(path: "b", kind: .deleted), ChangedFile(path: "c", kind: .untracked),
        ]) == "El worktree tiene 3 ficheros con cambios sin commitear, 1 de ellos nuevo sin seguimiento. Haz commit o descártalos antes de eliminarlo.")
    }

    private func git(_ args: [String], in dir: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir.path, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main"] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
    }

    @Test("Crear, detectar y quitar un worktree")
    func roundTrip() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = base.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try git(["init"], in: repo)
        try git(["commit", "--allow-empty", "-m", "i"], in: repo)

        #expect(await GitWorktree.create(repoPath: repo.path, branch: "  ") == .failure(.emptyBranch))
        #expect(await GitWorktree.create(repoPath: repo.path, branch: "mal..nombre") == .failure(.invalidBranch("mal..nombre")))

        let created = await GitWorktree.create(repoPath: repo.path, branch: "feat/x")
        let path = try created.get()
        #expect(URL(fileURLWithPath: path).lastPathComponent == "repo-feat-x")
        let info = await GitInspector.inspect(at: URL(fileURLWithPath: path))
        #expect(info?.branch == "feat/x")
        #expect(info?.isLinkedWorktree == true)
        #expect(await GitInspector.inspect(at: repo)?.isLinkedWorktree == false)

        #expect(await GitWorktree.create(repoPath: repo.path, branch: "feat/x") == .failure(.destinationExists(path)))

        _ = try await GitWorktree.remove(path: path).get()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test("Con solo ficheros sin seguimiento git se niega y el aviso previo lo detecta")
    func untrackedBlocksRemoval() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = base.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try git(["init"], in: repo)
        try "ignorado/\n".write(to: repo.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try git(["add", "."], in: repo)
        try git(["commit", "-m", "i"], in: repo)

        let path = try await GitWorktree.create(repoPath: repo.path, branch: "feat/y").get()
        let worktree = URL(fileURLWithPath: path, isDirectory: true)
        let newFile = worktree.appendingPathComponent("nuevo.txt")
        try "x\n".write(to: newFile, atomically: true, encoding: .utf8)

        // `diff --shortstat HEAD` no lo ve; la lista completa de cambios, sí.
        #expect(await GitInspector.inspect(at: worktree)?.files == 0)
        guard case .files(_, let files) = await GitChanges.list(at: worktree) else {
            Issue.record("No se pudo listar los cambios")
            return
        }
        #expect(files.map(\.kind) == [.untracked])
        #expect(GitWorktree.removalBlocker(files) != nil)

        // Y git se niega de verdad: la carpeta sigue ahí.
        guard case .failure(.git(let detail)) = await GitWorktree.remove(path: path) else {
            Issue.record("git debería negarse")
            return
        }
        #expect(detail.contains("untracked"))
        #expect(FileManager.default.fileExists(atPath: newFile.path))

        // Los ignorados no estorban: sin el fichero nuevo, se quita aunque queden ignorados.
        try FileManager.default.removeItem(at: newFile)
        let ignored = worktree.appendingPathComponent("ignorado")
        try FileManager.default.createDirectory(at: ignored, withIntermediateDirectories: true)
        try "x\n".write(to: ignored.appendingPathComponent("f"), atomically: true, encoding: .utf8)
        guard case .files(_, let clean) = await GitChanges.list(at: worktree) else {
            Issue.record("No se pudo listar los cambios")
            return
        }
        #expect(GitWorktree.removalBlocker(clean) == nil)
        _ = try await GitWorktree.remove(path: path).get()
        #expect(!FileManager.default.fileExists(atPath: path))
    }
}
