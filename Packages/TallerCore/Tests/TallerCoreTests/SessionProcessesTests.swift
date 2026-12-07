import Darwin
import Foundation
import Testing
@testable import TallerCore

/// Lanza procesos reales en una sesión nueva (`POSIX_SPAWN_SETSID`), como hace `forkpty` con
/// la shell de cada terminal, y con un hijo en otro grupo de procesos, como hace zsh con
/// control de trabajos (`-i`) al lanzar Claude Code.
@Suite struct SessionProcessesTests {
    /// Sesión de prueba: un `sleep` líder de sesión y otro `sleep` hijo suyo en un grupo propio.
    /// `ignoreHUP` hace que ambos ignoren `SIGHUP` (la disposición se hereda tras `exec`).
    private final class SpawnedSession {
        let sid: pid_t
        private var seen: Set<pid_t> = []

        init(ignoreHUP: Bool = false) throws {
            let hup = ignoreHUP ? "$SIG{HUP} = 'IGNORE'; " : ""
            let script = hup + #"if (fork() == 0) { setpgrp(0, 0); exec("/bin/sleep", "30"); } exec("/bin/sleep", "30");"#
            var attr: posix_spawnattr_t?
            posix_spawnattr_init(&attr)
            defer { posix_spawnattr_destroy(&attr) }
            posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
            let args = ["/usr/bin/perl", "-e", script]
            var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
            defer { argv.forEach { free($0) } }
            var envp: [UnsafeMutablePointer<CChar>?] = [nil]
            var pid: pid_t = 0
            let rc = posix_spawn(&pid, "/usr/bin/perl", nil, &attr, &argv, &envp)
            guard rc == 0 else { throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .EINVAL) }
            sid = pid
        }

        /// Espera a que el hijo haya cambiado de grupo. Devuelve los pids de la sesión.
        func waitForTwoGroups(timeout: TimeInterval = 2) -> [pid_t] {
            let deadline = Date().addingTimeInterval(timeout)
            var pids: [pid_t] = []
            repeat {
                pids = SessionProcesses.pids(inSession: sid)
                seen.formUnion(pids)
                if pids.count >= 2, pids.contains(where: { getpgid($0) != sid }) { break }
                usleep(20_000)
            } while Date() < deadline
            return pids
        }

        func waitUntilEmpty(timeout: TimeInterval = 2) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            repeat {
                if SessionProcesses.pids(inSession: sid).isEmpty { return true }
                usleep(20_000)
            } while Date() < deadline
            return SessionProcesses.pids(inSession: sid).isEmpty
        }

        /// Limpieza aunque el test falle: mata todo lo visto y recoge al hijo directo.
        deinit {
            for pid in seen.union(SessionProcesses.pids(inSession: sid)) where pid > 1 && pid != getpid() {
                kill(pid, SIGKILL)
            }
            kill(sid, SIGKILL)
            var status: Int32 = 0
            waitpid(sid, &status, 0)
        }
    }

    @Test func sinSesionValidaDevuelveVacio() {
        #expect(SessionProcesses.pids(inSession: 0).isEmpty)
        #expect(SessionProcesses.pids(inSession: 1).isEmpty)
        #expect(SessionProcesses.pids(inSession: -5).isEmpty)
    }

    @Test func nuncaIncluyeElPropioProceso() {
        let own = getsid(0)
        #expect(!SessionProcesses.pids(inSession: own).contains(getpid()))
    }

    @Test func encuentraProcesosDeLaSesionEnOtrosGrupos() throws {
        let session = try SpawnedSession()
        let pids = session.waitForTwoGroups()
        #expect(pids.count >= 2)
        #expect(pids.contains(session.sid))
        #expect(pids.contains { getpgid($0) != session.sid })
        #expect(!pids.contains(getpid()))
    }

    @Test func signalSessionMataTambienLosGruposQueNoSonElDeLaShell() throws {
        let session = try SpawnedSession()
        let pids = session.waitForTwoGroups()
        try #require(pids.contains { getpgid($0) != session.sid })
        SessionProcesses.signalSession(session.sid, SIGKILL)
        #expect(session.waitUntilEmpty())
    }

    @Test func signalSessionNoTocaOtraSesion() throws {
        let target = try SpawnedSession()
        let other = try SpawnedSession()
        try #require(target.waitForTwoGroups().count >= 2)
        let otherPids = other.waitForTwoGroups()
        try #require(otherPids.count >= 2)

        SessionProcesses.signalSession(target.sid, SIGKILL)
        #expect(target.waitUntilEmpty())
        usleep(100_000)
        let stillAlive = SessionProcesses.pids(inSession: other.sid)
        #expect(Set(stillAlive) == Set(otherPids))
        #expect(otherPids.allSatisfy { kill($0, 0) == 0 })
    }

    @Test func killSurvivorsRematanLoQueIgnoraSIGHUP() throws {
        let session = try SpawnedSession(ignoreHUP: true)
        let pids = session.waitForTwoGroups()
        try #require(pids.count >= 2)
        SessionProcesses.signalSession(session.sid, SIGHUP)
        usleep(100_000)
        #expect(SessionProcesses.pids(inSession: session.sid).count >= 2)

        let clean = SessionProcesses.killSurvivors(inSessions: [session.sid], timeout: 0.3)
        #expect(clean == false)
        #expect(session.waitUntilEmpty())
    }

    @Test func killSurvivorsSinSupervivientesVuelveEnseguida() {
        let start = Date()
        #expect(SessionProcesses.killSurvivors(inSessions: [0, 1], timeout: 2))
        #expect(Date().timeIntervalSince(start) < 0.5)
    }
}
