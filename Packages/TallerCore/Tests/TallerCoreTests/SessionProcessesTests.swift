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

    /// Líder de sesión con un hijo que hace `setsid()` (sale de la sesión) y queda dormido.
    /// Devuelve el sid y el pid del escapado, que el hijo escribe en una tubería.
    private func spawnWithEscapee() throws -> (sid: pid_t, escapee: pid_t) {
        let script = #"pipe(R, W); if (fork() == 0) { close R; POSIX::setsid(); print W "$$\n"; close W; exec("/bin/sleep", "30"); } close W; my $p = <R>; print STDOUT $p; exec("/bin/sleep", "30");"#
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw POSIXError(.EIO) }
        posix_spawn_file_actions_adddup2(&actions, fds[1], STDOUT_FILENO)
        posix_spawn_file_actions_addclose(&actions, fds[0])
        let args = ["/usr/bin/perl", "-MPOSIX", "-e", script]
        var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var envp: [UnsafeMutablePointer<CChar>?] = [nil]
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, "/usr/bin/perl", &actions, &attr, &argv, &envp)
        close(fds[1])
        defer { close(fds[0]) }
        guard rc == 0 else { throw POSIXError(POSIXErrorCode(rawValue: rc) ?? .EINVAL) }
        let line = FileHandle(fileDescriptor: fds[0], closeOnDealloc: false).availableData
        let escapee = pid_t(String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        return (pid, escapee)
    }

    @Test func encuentraYMataLoQueSeEscapoConSetsid() throws {
        let (sid, escapee) = try spawnWithEscapee()
        defer {
            kill(escapee, SIGKILL)
            kill(sid, SIGKILL)
            var status: Int32 = 0
            waitpid(sid, &status, 0)
        }
        try #require(escapee > 1)
        #expect(getsid(escapee) == escapee)
        #expect(!SessionProcesses.pids(inSession: sid).contains(escapee))

        let escaped = SessionProcesses.escapedDescendants(ofSession: sid)
        #expect(escaped.map(\.pid) == [escapee])
        #expect(SessionProcesses.alive(escaped).count == 1)

        // Aunque muera la sesión (y launchd adopte al escapado), la identidad sigue valiendo.
        SessionProcesses.signalSession(sid, SIGKILL)
        var status: Int32 = 0
        waitpid(sid, &status, 0)
        #expect(SessionProcesses.escapedDescendants(ofSession: sid).isEmpty)
        #expect(SessionProcesses.killSurvivors(inSessions: [sid], escaped: escaped, timeout: 0.2) == false)
        let deadline = Date().addingTimeInterval(2)
        while !SessionProcesses.alive(escaped).isEmpty && Date() < deadline { usleep(20_000) }
        #expect(SessionProcesses.alive(escaped).isEmpty)
    }

    @Test func sesionCaducadaSeDetectaPorLaIdentidadDelLider() throws {
        let session = try SpawnedSession()
        _ = session.waitForTwoGroups()
        let leader = try #require(SessionProcesses.identity(of: session.sid))
        #expect(SessionProcesses.sessionIsStillOurs(session.sid, leader: leader))
        // Otro proceso con el mismo pid (hora de arranque distinta): ya no es nuestra.
        let impostor = try #require(SessionProcesses.identity(of: getpid()))
        let fake = SessionProcesses.Identity(pid: session.sid, startSeconds: impostor.startSeconds &+ 1, startMicroseconds: 0)
        #expect(!SessionProcesses.sessionIsStillOurs(session.sid, leader: fake))
        // Sin nadie con ese pid, los hijos que queden siguen siendo nuestros.
        #expect(SessionProcesses.identity(of: 999_999) == nil)
        #expect(SessionProcesses.sessionIsStillOurs(999_999, leader: fake))
    }

    @Test func sinEscapadosDevuelveVacio() throws {
        let session = try SpawnedSession()
        _ = session.waitForTwoGroups()
        #expect(SessionProcesses.escapedDescendants(ofSession: session.sid).isEmpty)
        #expect(SessionProcesses.escapedDescendants(ofSession: 1).isEmpty)
    }

    @Test func killSurvivorsSinSupervivientesVuelveEnseguida() {
        let start = Date()
        #expect(SessionProcesses.killSurvivors(inSessions: [0, 1], timeout: 2))
        #expect(Date().timeIntervalSince(start) < 0.5)
    }
}
