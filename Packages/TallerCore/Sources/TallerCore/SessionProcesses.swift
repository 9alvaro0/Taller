import Darwin
import Foundation

/// Procesos de una sesión POSIX (`getsid`), para matar todo lo que cuelga de una terminal.
///
/// La shell de cada terminal es líder de su sesión (`forkpty` hace `setsid`), así que todo
/// lo que se lanza dentro del PTY comparte `sid == pid de la shell`. No pasa lo mismo con el
/// grupo de procesos: con `-i`, zsh activa el control de trabajos y pone cada orden (Claude
/// Code incluido) en un grupo propio, por lo que `kill(-pgid_de_la_shell)` no les llega.
///
/// Un proceso que llame a `setsid()` por su cuenta sale de la sesión; mientras siga colgando
/// (por `ppid`) de un proceso de la sesión, `escapedDescendants(ofSession:)` lo encuentra.
/// Lo que se desliga del todo (doble `fork` + `setsid`, como un demonio) queda fuera.
public enum SessionProcesses {
    /// Un proceso concreto: el pid más su hora de arranque, para no confundirlo con otro que
    /// reutilice el pid cuando el original ya ha muerto.
    public struct Identity: Hashable, Sendable {
        public let pid: pid_t
        let startSeconds: UInt64
        let startMicroseconds: UInt64
    }

    /// Descendientes (por `ppid`, a cualquier profundidad) de los procesos de la sesión `sid`
    /// que ya no pertenecen a ella porque llamaron a `setsid()`. Hay que tomarlos **antes** de
    /// matar la sesión: si su padre muere, launchd los adopta y dejan de colgar de ella.
    public static func escapedDescendants(ofSession sid: pid_t) -> [Identity] {
        guard sid > 1 else { return [] }
        let own = getpid()
        var infos: [pid_t: proc_bsdinfo] = [:]
        for pid in allPids() where pid > 1 && pid != own {
            if let info = bsdInfo(pid), info.pbi_status != UInt32(SZOMB) { infos[pid] = info }
        }
        var children: [pid_t: [pid_t]] = [:]
        for (pid, info) in infos { children[pid_t(info.pbi_ppid), default: []].append(pid) }

        var queue = infos.keys.filter { getsid($0) == sid }
        var visited = Set(queue)
        var escaped: [Identity] = []
        while let pid = queue.popLast() {
            for child in children[pid] ?? [] where !visited.contains(child) {
                visited.insert(child)
                queue.append(child)
                if getsid(child) != sid, let info = infos[child] {
                    escaped.append(identity(child, info))
                }
            }
        }
        return escaped
    }

    /// Identidad actual del proceso `pid`, o `nil` si no existe o es un zombi.
    public static func identity(of pid: pid_t) -> Identity? {
        guard pid > 0, let info = bsdInfo(pid), info.pbi_status != UInt32(SZOMB) else { return nil }
        return identity(pid, info)
    }

    /// `false` si el pid `sid` lo tiene ahora **otro** proceso (no `leader`): el sid guardado ha
    /// caducado y lo que hoy tenga ese sid es ajeno. `true` si el líder sigue siendo el mismo o
    /// ya no hay nadie con ese pid (sus hijos pueden seguir en la sesión).
    public static func sessionIsStillOurs(_ sid: pid_t, leader: Identity) -> Bool {
        guard let current = identity(of: sid) else { return true }
        return current == leader
    }

    /// Los que siguen vivos (mismo pid y misma hora de arranque, sin ser zombis).
    public static func alive(_ processes: [Identity]) -> [Identity] {
        processes.filter { p in
            guard let info = bsdInfo(p.pid), info.pbi_status != UInt32(SZOMB) else { return false }
            return identity(p.pid, info) == p
        }
    }

    /// Envía `signal` a cada proceso que siga siendo el mismo.
    public static func signal(_ processes: [Identity], _ signal: Int32) {
        for p in alive(processes) where p.pid > 1 && p.pid != getpid() {
            kill(p.pid, signal)
        }
    }

    /// Pids vivos (no zombis) cuya sesión es `sid`. Nunca incluye 0, 1 ni el propio proceso;
    /// `[]` si `sid <= 1`.
    public static func pids(inSession sid: pid_t) -> [pid_t] {
        guard sid > 1 else { return [] }
        let own = getpid()
        return allPids().filter { pid in
            pid > 1 && pid != own && getsid(pid) == sid && !isZombie(pid)
        }
    }

    /// Envía `signal` a cada proceso de la sesión y a cada grupo distinto entre ellos
    /// (`kill(-pgid)`, por si algo nace entre la enumeración y la señal). Nunca toca el grupo
    /// del propio proceso ni los grupos 0 y 1.
    public static func signalSession(_ sid: pid_t, _ signal: Int32) {
        let pids = pids(inSession: sid)
        guard !pids.isEmpty else { return }
        let ownGroup = getpgrp()
        var groups = Set<pid_t>()
        for pid in pids {
            // Se vuelve a comprobar justo antes de actuar: el pid puede haber muerto y
            // haberse reutilizado desde la enumeración.
            guard getsid(pid) == sid else { continue }
            let pgid = getpgid(pid)
            if pgid > 1, pgid != ownGroup { groups.insert(pgid) }
            kill(pid, signal)
        }
        for pgid in groups {
            kill(-pgid, signal)
        }
    }

    /// Espera hasta `timeout` a que se vacíen las sesiones y manda `SIGKILL` a lo que quede.
    /// Bloquea al llamante: pensado para la salida de la app, que no puede esperar al
    /// temporizador de `TerminalSession`. `true` si todo terminó antes del plazo.
    @discardableResult
    public static func killSurvivors(
        inSessions sids: [pid_t], escaped: [Identity] = [], timeout: TimeInterval,
        pollInterval: TimeInterval = 0.05
    ) -> Bool {
        let sids = sids.filter { $0 > 1 }
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let aliveSessions = sids.filter { !pids(inSession: $0).isEmpty }
            let aliveEscaped = alive(escaped)
            if aliveSessions.isEmpty && aliveEscaped.isEmpty { return true }
            if Date() >= deadline {
                aliveSessions.forEach { signalSession($0, SIGKILL) }
                signal(aliveEscaped, SIGKILL)
                return false
            }
            usleep(useconds_t(max(pollInterval, 0.001) * 1_000_000))
        }
    }

    // MARK: libproc

    private static func allPids() -> [pid_t] {
        // El número de procesos puede crecer entre las dos llamadas: se deja margen y, si el
        // búfer se llena del todo (puede haberse truncado), se repite con uno mayor.
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var capacity = Int(estimate) + 64
        var buffer: [pid_t] = []
        var count: Int32 = 0
        for _ in 0..<4 {
            buffer = [pid_t](repeating: 0, count: capacity)
            count = buffer.withUnsafeMutableBytes { raw in
                proc_listallpids(raw.baseAddress, Int32(raw.count))
            }
            guard count > 0 else { return [] }
            if Int(count) < capacity { break }
            capacity *= 2
        }
        return Array(buffer.prefix(min(Int(count), buffer.count)))
    }

    /// Un zombi ya no ejecuta nada (solo espera a que lo recojan) y no se puede matar.
    private static func isZombie(_ pid: pid_t) -> Bool {
        bsdInfo(pid)?.pbi_status == UInt32(SZOMB)
    }

    private static func bsdInfo(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    private static func identity(_ pid: pid_t, _ info: proc_bsdinfo) -> Identity {
        Identity(pid: pid, startSeconds: info.pbi_start_tvsec, startMicroseconds: info.pbi_start_tvusec)
    }
}
