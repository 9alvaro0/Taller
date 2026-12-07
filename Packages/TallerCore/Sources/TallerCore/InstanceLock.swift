import Darwin
import Foundation

/// Cerrojo de instancia única: `flock(LOCK_EX | LOCK_NB)` sobre un fichero. El cerrojo dura
/// lo que viva el objeto (el fd queda abierto, con `FD_CLOEXEC` para que no lo hereden las
/// shells de las terminales). Como `flock` va por descripción de fichero abierto, un segundo
/// `acquire` en el mismo proceso, con otro `open`, también falla.
public final class InstanceLock: Sendable {
    private let fd: Int32

    private init(fd: Int32) {
        self.fd = fd
    }

    deinit {
        flock(fd, LOCK_UN)
        close(fd)
    }

    /// `nil` si otro proceso (u otra descripción en este) ya tiene el cerrojo, o si no se
    /// puede abrir el fichero.
    public static func acquire(at url: URL) -> InstanceLock? {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        return InstanceLock(fd: fd)
    }
}
