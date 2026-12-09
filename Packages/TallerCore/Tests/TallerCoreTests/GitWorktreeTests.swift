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

    private func gitOutput(_ args: [String], in dir: URL) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir.path] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Un "remoto" bare con `main` y la rama `remoteBranch` (un commit por delante de `main`), y
    /// un clon que tiene esa rama solo como `refs/remotes/<remote>/<remoteBranch>`.
    private func makeClone(in base: URL, remote: String = "origin", remoteBranch: String) throws -> URL {
        let seed = base.appendingPathComponent("seed")
        let bare = base.appendingPathComponent("\(remote).git")
        let clone = base.appendingPathComponent("clone")
        try FileManager.default.createDirectory(at: seed, withIntermediateDirectories: true)
        try git(["init"], in: seed)
        try git(["commit", "--allow-empty", "-m", "i"], in: seed)
        try git(["checkout", "-b", remoteBranch], in: seed)
        try git(["commit", "--allow-empty", "-m", "remoto"], in: seed)
        try git(["checkout", "main"], in: seed)
        try git(["clone", "--bare", seed.path, bare.path], in: base)
        try git(["clone", "--origin", remote, "--branch", "main", bare.path, clone.path], in: base)
        return clone
    }

    @Test("Rama solo en el remoto: el worktree parte de ella y la sigue")
    func remoteOnlyBranch() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let clone = try makeClone(in: base, remoteBranch: "feat/colega")
        #expect(try gitOutput(["rev-parse", "--verify", "--quiet", "refs/heads/feat/colega"], in: clone).isEmpty)
        let remoteCommit = try gitOutput(["rev-parse", "refs/remotes/origin/feat/colega"], in: clone)
        #expect(remoteCommit != (try gitOutput(["rev-parse", "HEAD"], in: clone)))

        let path = try await GitWorktree.create(repoPath: clone.path, branch: "feat/colega").get()
        let worktree = URL(fileURLWithPath: path)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "HEAD"], in: worktree) == "feat/colega")
        #expect(try gitOutput(["rev-parse", "HEAD"], in: worktree) == remoteCommit)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "feat/colega@{upstream}"], in: worktree) == "origin/feat/colega")
    }

    @Test("Rama en varios remotos: gana origin; sin origin, rama nueva desde HEAD")
    func severalRemotes() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let clone = try makeClone(in: base, remoteBranch: "feat/colega")
        let head = try gitOutput(["rev-parse", "HEAD"], in: clone)
        let originCommit = try gitOutput(["rev-parse", "refs/remotes/origin/feat/colega"], in: clone)
        // Otros dos remotos con la misma rama, apuntando a otro commit (el de `main`).
        for remote in ["fork", "otro"] {
            try git(["update-ref", "refs/remotes/\(remote)/feat/colega", head], in: clone)
            try git(["update-ref", "refs/remotes/\(remote)/feat/compartida", head], in: clone)
            try git(["config", "remote.\(remote).url", base.appendingPathComponent("origin.git").path], in: clone)
            try git(["config", "remote.\(remote).fetch", "+refs/heads/*:refs/remotes/\(remote)/*"], in: clone)
        }

        let preferred = try await GitWorktree.create(repoPath: clone.path, branch: "feat/colega").get()
        let preferredURL = URL(fileURLWithPath: preferred)
        #expect(try gitOutput(["rev-parse", "HEAD"], in: preferredURL) == originCommit)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "feat/colega@{upstream}"], in: preferredURL) == "origin/feat/colega")

        // En dos remotos y ninguno es origin: no se adivina, rama nueva desde HEAD y sin upstream.
        let ambiguous = try await GitWorktree.create(repoPath: clone.path, branch: "feat/compartida").get()
        let ambiguousURL = URL(fileURLWithPath: ambiguous)
        #expect(try gitOutput(["rev-parse", "HEAD"], in: ambiguousURL) == head)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "feat/compartida@{upstream}"], in: ambiguousURL).isEmpty)
    }

    @Test("Rama local o inexistente: como siempre, aunque haya remoto")
    func localOrNewBranch() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let clone = try makeClone(in: base, remoteBranch: "feat/colega")
        let head = try gitOutput(["rev-parse", "HEAD"], in: clone)
        let remoteCommit = try gitOutput(["rev-parse", "refs/remotes/origin/feat/colega"], in: clone)

        // Local con el mismo nombre que la remota pero en otro commit: se usa la local tal cual.
        try git(["branch", "--no-track", "feat/colega", head], in: clone)
        let local = try await GitWorktree.create(repoPath: clone.path, branch: "feat/colega").get()
        let localURL = URL(fileURLWithPath: local)
        #expect(try gitOutput(["rev-parse", "HEAD"], in: localURL) == head)
        #expect(head != remoteCommit)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "feat/colega@{upstream}"], in: localURL).isEmpty)

        // Ni local ni remota: rama nueva desde HEAD, sin upstream.
        let new = try await GitWorktree.create(repoPath: clone.path, branch: "feat/nueva").get()
        let newURL = URL(fileURLWithPath: new)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "HEAD"], in: newURL) == "feat/nueva")
        #expect(try gitOutput(["rev-parse", "HEAD"], in: newURL) == head)
        #expect(try gitOutput(["rev-parse", "--abbrev-ref", "feat/nueva@{upstream}"], in: newURL).isEmpty)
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
