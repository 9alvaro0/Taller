import Foundation
import Darwin

public enum UnixSocketError: Error, Equatable, CustomStringConvertible {
    case pathTooLong(path: String, maxBytes: Int)
    case syscall(String, errno: Int32)

    public var description: String {
        switch self {
        case let .pathTooLong(path, maxBytes):
            return "Ruta de socket demasiado larga (\(path.utf8.count) bytes, máximo \(maxBytes)): \(path)"
        case let .syscall(name, code):
            return "\(name) falló: \(String(cString: strerror(code))) (errno \(code))"
        }
    }
}

/// Helpers POSIX compartidos por `HookServer` y `taller-hook`. Solo AF_UNIX.
public enum UnixSocket {
    /// Bytes útiles de `sun_path` (se reserva uno para el NUL final).
    public static var maxPathBytes: Int {
        MemoryLayout.size(ofValue: sockaddr_un().sun_path) - 1
    }

    static func makeAddress(_ path: String) throws -> sockaddr_un {
        let bytes = Array(path.utf8)
        guard bytes.count <= maxPathBytes else {
            throw UnixSocketError.pathTooLong(path: path, maxBytes: maxPathBytes)
        }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
            raw[bytes.count] = 0
        }
        return addr
    }

    static func setNonBlocking(_ fd: Int32) {
        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }
    }

    /// Crea, enlaza (borrando un socket huérfano), restringe a 0600 y pone a escuchar.
    public static func listen(path: String) throws -> Int32 {
        var addr = try makeAddress(path)
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw UnixSocketError.syscall("socket", errno: errno) }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        // Sin tocar el umask: es global al proceso y afectaría a los ficheros que cree cualquier
        // otro hilo durante el bind. Con el umask normal (022) el socket nace sin permiso de
        // escritura para grupo y otros, así que nadie más puede conectar antes del chmod 0600.
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let e = errno; close(fd)
            throw UnixSocketError.syscall("bind", errno: e)
        }
        guard chmod(path, 0o600) == 0 else {
            let e = errno; close(fd); unlink(path)
            throw UnixSocketError.syscall("chmod", errno: e)
        }
        guard Darwin.listen(fd, 64) == 0 else {
            let e = errno; close(fd); unlink(path)
            throw UnixSocketError.syscall("listen", errno: e)
        }
        setNonBlocking(fd)
        return fd
    }

    /// Conecta con timeout. Devuelve un fd no bloqueante o `nil` si falla o expira.
    public static func connect(path: String, timeoutMs: Int32) -> Int32? {
        guard var addr = try? makeAddress(path) else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        setNonBlocking(fd)

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if result == 0 { return fd }
        // EAGAIN en un socket Unix significa cola de conexiones llena: es un fallo, no "en curso".
        guard errno == EINPROGRESS else { close(fd); return nil }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&pfd, 1, timeoutMs) == 1 else { close(fd); return nil }
        var err: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
        guard err == 0 else { close(fd); return nil }
        return fd
    }

    /// Escribe todo `data` en un fd no bloqueante antes de `deadline`.
    public static func writeAll(fd: Int32, data: Data, deadline: Date) -> Bool {
        var offset = 0
        let total = data.count
        return data.withUnsafeBytes { raw -> Bool in
            while offset < total {
                let n = write(fd, raw.baseAddress! + offset, total - offset)
                if n > 0 { offset += n; continue }
                if n < 0 && (errno == EAGAIN || errno == EINTR) {
                    let remaining = Int32(max(0, deadline.timeIntervalSinceNow * 1000))
                    if remaining == 0 { return false }
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    _ = poll(&pfd, 1, remaining)
                    continue
                }
                return false
            }
            return true
        }
    }

    /// Lee hasta EOF, `maxBytes` o `deadline` (lo que ocurra antes). Funciona con fds bloqueantes o no.
    public static func readAll(fd: Int32, maxBytes: Int, deadline: Date) -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while result.count < maxBytes {
            let remaining = Int32(max(0, deadline.timeIntervalSinceNow * 1000))
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, remaining)
            if ready == 0 { break }
            if ready < 0 { if errno == EINTR { continue } else { break } }
            let want = min(buffer.count, maxBytes - result.count)
            let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, want) }
            if n > 0 { result.append(buffer, count: n) }
            else if n == 0 { break }
            else if errno == EAGAIN || errno == EINTR { continue }
            else { break }
        }
        return result
    }
}
