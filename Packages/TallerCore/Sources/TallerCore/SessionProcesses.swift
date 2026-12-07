import Darwin
import Foundation

/// Procesos de una sesión POSIX (`getsid`), para matar todo lo que cuelga de una terminal.
///
/// La shell de cada terminal es líder de su sesión (`forkpty` hace `setsid`), así que todo
/// lo que se lanza dentro del PTY comparte `sid == pid de la shell`. No pasa lo mismo con el
/// grupo de procesos: con `-i`, zsh activa el control de trabajos y pone cada orden (Claude
/// Code incluido) en un grupo propio, por lo que `kill(-pgid_de_la_shell)` no les llega.
///
/// Limitación: un proceso que llame a `setsid()` por su cuenta sale de la sesión y no se ve.
public enum SessionProcesses {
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
        inSessions sids: [pid_t], timeout: TimeInterval, pollInterval: TimeInterval = 0.05
    ) -> Bool {
        let sids = sids.filter { $0 > 1 }
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let alive = sids.filter { !pids(inSession: $0).isEmpty }
            if alive.isEmpty { return true }
            if Date() >= deadline {
                alive.forEach { signalSession($0, SIGKILL) }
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
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
        return info.pbi_status == UInt32(SZOMB)
    }
}
