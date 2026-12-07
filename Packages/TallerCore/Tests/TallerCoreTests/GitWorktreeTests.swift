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
}
