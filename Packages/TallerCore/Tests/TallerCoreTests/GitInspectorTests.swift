import Foundation
import Testing
@testable import TallerCore

@Suite("GitInspector")
struct GitInspectorTests {
    @Test func entornoQuitaVariablesGitHeredadas() {
        let base = [
            "GIT_DIR": "/x", "GIT_WORK_TREE": "/y", "GIT_INDEX_FILE": "/z",
            "GIT_CEILING_DIRECTORIES": "/c", "HOME": "/h",
        ]
        let env = GitInspector.makeEnvironment(from: base)
        #expect(env["GIT_DIR"] == nil)
        #expect(env["GIT_WORK_TREE"] == nil)
        #expect(env["GIT_INDEX_FILE"] == nil)
        #expect(env["GIT_CEILING_DIRECTORIES"] == nil)
        #expect(env["HOME"] == "/h")
        #expect(env["GIT_OPTIONAL_LOCKS"] == "0")
        #expect(env["LC_ALL"] == "C")
    }

    // MARK: parseShortstat

    @Test func parseaTresFicheros() {
        let r = GitInspector.parseShortstat(" 3 files changed, 65 insertions(+), 9 deletions(-)")
        #expect(r == (3, 65, 9))
    }

    @Test func parseaSoloInserciones() {
        let r = GitInspector.parseShortstat(" 1 file changed, 1 insertion(+)")
        #expect(r == (1, 1, 0))
    }

    @Test func parseaSoloBorrados() {
        let r = GitInspector.parseShortstat(" 1 file changed, 2 deletions(-)")
        #expect(r == (1, 0, 2))
    }

    @Test func parseaVacio() {
        let r = GitInspector.parseShortstat("")
        #expect(r == (0, 0, 0))
    }

    // MARK: integración

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taller-git-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    private func git(_ args: [String], in dir: URL) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", dir.path,
                       "-c", "user.name=Test", "-c", "user.email=test@example.com",
                       "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @Test func noRepoDevuelveNil() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(await GitInspector.inspect(at: dir) == nil)
    }

    @Test func checkDistingueNoRepoDeRepo() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(await GitInspector.check(at: dir) == .notRepo)
        try git(["init"], in: dir)
        #expect(await GitInspector.check(at: dir) == .repo(GitInfo(branch: "main", files: 0, added: 0, deleted: 0)))
    }

    @Test func aplicarResultadoConservaSiNoDisponible() {
        let old = GitInfo(branch: "main", files: 1, added: 2, deleted: 3)
        let new = GitInfo(branch: "dev", files: 0, added: 0, deleted: 0)
        #expect(GitInspection.unavailable.applied(to: old) == old)
        #expect(GitInspection.notRepo.applied(to: old) == nil)
        #expect(GitInspection.repo(new).applied(to: old) == new)
    }

    @Test func repoSinCommitsDevuelveRamaYCeros() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try git(["init"], in: dir)
        let info = await GitInspector.inspect(at: dir)
        #expect(info == GitInfo(branch: "main", files: 0, added: 0, deleted: 0))
    }

    @Test func conCommitYFicheroModificado() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try git(["init"], in: dir)
        let file = dir.appendingPathComponent("a.txt")
        try "uno\ndos\ntres\n".write(to: file, atomically: true, encoding: .utf8)
        try git(["add", "."], in: dir)
        try git(["commit", "-m", "inicial"], in: dir)
        try "uno\ncuatro\ntres\ncinco\n".write(to: file, atomically: true, encoding: .utf8)
        let info = await GitInspector.inspect(at: dir)
        #expect(info == GitInfo(branch: "main", files: 1, added: 2, deleted: 1))
    }

    @Test func headSeparadoDevuelveShaCorto() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try git(["init"], in: dir)
        try "x\n".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try git(["add", "."], in: dir)
        try git(["commit", "-m", "inicial"], in: dir)
        let sha = try git(["rev-parse", "--short", "HEAD"], in: dir)
        try git(["checkout", "--detach"], in: dir)
        let info = await GitInspector.inspect(at: dir)
        #expect(info?.branch == sha)
        #expect(info?.files == 0)
    }

    // MARK: tuberías heredadas por procesos que git deja vivos

    /// Ejecuta `script` con el `sh` que git lanza para un alias `!…`: es git de verdad quien
    /// crea los procesos que heredan stdout y stderr.
    private func runAlias(_ script: String, timeout: TimeInterval)
        -> (result: GitInspector.GitDataResult, stderr: String, elapsed: Duration) {
        var output: (result: GitInspector.GitDataResult, stderr: String) = (.failed, "")
        let elapsed = ContinuousClock().measure {
            output = GitInspector.runGitData(["-c", "alias.prueba=!\(script)", "prueba"], timeout: timeout)
        }
        return (output.result, output.stderr, elapsed)
    }

    /// Mata el proceso en segundo plano cuyo pid dejó el script en la primera línea de stderr.
    private func killBackground(pidIn stderr: String) {
        let first = stderr.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if let pid = Int32(first), pid > 1 { kill(pid, SIGKILL) }
    }

    @Test func tiempoExcedidoVuelveAunqueUnNietoRetengaLasTuberias() {
        // El `sleep` hereda stdout y stderr y sobrevive a git: nunca llega el fin de fichero.
        // Ignora SIGTERM porque `Process.terminate()` alcanza a todo el grupo de procesos de git;
        // un proceso que lo ignora (o que cambió de grupo) es el que retiene las tuberías.
        let run = runAlias("(trap '' TERM; exec sleep 6) & echo $! >&2; wait", timeout: 0.3)
        killBackground(pidIn: run.stderr)
        guard case .timedOut = run.result else {
            Issue.record("se esperaba .timedOut, salió \(run.result)")
            return
        }
        #expect(run.elapsed < .seconds(3))
        // Lo recogido antes del límite se devuelve.
        #expect(Int32(run.stderr) != nil)
    }

    @Test func gitTerminadoVuelveAunqueUnNietoRetengaLasTuberias() {
        // git acaba enseguida y bien, pero deja un proceso con las tuberías abiertas.
        let run = runAlias("sleep 6 & echo $! >&2; echo listo", timeout: 10)
        killBackground(pidIn: run.stderr)
        guard case .ok(let data) = run.result else {
            Issue.record("se esperaba .ok, salió \(run.result)")
            return
        }
        #expect(String(decoding: data, as: UTF8.self) == "listo\n")
        #expect(run.elapsed < .seconds(3))
    }

    @Test func salidaMayorQueElBufferDeLaTuberiaLlegaEntera() {
        let run = runAlias("head -c 300000 /dev/zero; echo aviso >&2", timeout: 10)
        guard case .ok(let data) = run.result else {
            Issue.record("se esperaba .ok, salió \(run.result)")
            return
        }
        #expect(data.count == 300_000)
        #expect(run.stderr == "aviso")
    }

    @Test func codigoDeSalidaDistintoDeCeroEsFallo() {
        let run = runAlias("echo mal >&2; exit 3", timeout: 10)
        guard case .failed = run.result else {
            Issue.record("se esperaba .failed, salió \(run.result)")
            return
        }
        #expect(run.stderr == "mal")
    }

    @Test func tiempoExcedidoSinNietosDevuelveTimedOut() {
        let run = runAlias("exec sleep 6", timeout: 0.3)
        guard case .timedOut = run.result else {
            Issue.record("se esperaba .timedOut, salió \(run.result)")
            return
        }
        #expect(run.elapsed < .seconds(3))
    }
}
