import Foundation
import Darwin

/// Servidor local sobre socket Unix. Una conexión = un `HookEnvelope` en JSON, hasta EOF.
/// Los datos no decodificables se descartan sin avisar. Las conexiones se procesan en
/// orden de llegada, así que los envelopes salen por `envelopes` en ese mismo orden.
public final class HookServer: @unchecked Sendable {
    /// Límite por mensaje: 1 MB de payload en base64 más el sobre.
    static let maxMessageBytes = 4 * 1024 * 1024
    static let readTimeout: TimeInterval = 2

    public let envelopes: AsyncStream<HookEnvelope>

    private let socketPath: String
    private let continuation: AsyncStream<HookEnvelope>.Continuation
    private let wakeWriteFD: Int32
    private let loopDone = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var stopped = false

    public init(socketPath: String) throws {
        self.socketPath = socketPath
        let listenFD = try UnixSocket.listen(path: socketPath)

        var pipeFDs: [Int32] = [0, 0]
        guard pipe(&pipeFDs) == 0 else {
            let e = errno; close(listenFD); unlink(socketPath)
            throw UnixSocketError.syscall("pipe", errno: e)
        }
        for fd in pipeFDs { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        let wakeRead = pipeFDs[0]
        self.wakeWriteFD = pipeFDs[1]

        var cont: AsyncStream<HookEnvelope>.Continuation!
        self.envelopes = AsyncStream(bufferingPolicy: .unbounded) { cont = $0 }
        self.continuation = cont

        let continuation = cont!
        let done = loopDone
        let thread = Thread {
            HookServer.acceptLoop(listenFD: listenFD, wakeFD: wakeRead, continuation: continuation)
            // El hilo del bucle es el dueño de estos fds: nadie más puede cerrarlos mientras se usan.
            close(listenFD)
            close(wakeRead)
            done.signal()
        }
        thread.name = "taller.hookserver.accept"
        thread.start()
    }

    deinit { stop() }

    private static func acceptLoop(
        listenFD: Int32,
        wakeFD: Int32,
        continuation: AsyncStream<HookEnvelope>.Continuation
    ) {
        while true {
            var fds = [
                pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: wakeFD, events: Int16(POLLIN), revents: 0),
            ]
            let ready = poll(&fds, 2, -1)
            if ready < 0 { if errno == EINTR { continue } else { return } }
            if fds[1].revents != 0 { return }
            if fds[0].revents & Int16(POLLIN) == 0 {
                // POLLERR/POLLHUP/POLLNVAL sin datos: el socket de escucha ya no sirve.
                if fds[0].revents & Int16(POLLERR | POLLHUP | POLLNVAL) != 0 { return }
                continue
            }

            let client = accept(listenFD, nil, nil)
            if client < 0 {
                // Sin descriptores o memoria: pausa breve para no girar al 100 % de CPU.
                switch errno {
                case EMFILE, ENFILE, ENOBUFS, ENOMEM: usleep(100_000)
                default: break
                }
                continue
            }
            _ = fcntl(client, F_SETFD, FD_CLOEXEC)
            UnixSocket.setNonBlocking(client)
            // Lectura en el propio hilo de accept: preserva el orden de llegada.
            let data = UnixSocket.readAll(
                fd: client,
                maxBytes: maxMessageBytes,
                deadline: Date().addingTimeInterval(readTimeout)
            )
            close(client)
            if let envelope = try? JSONDecoder().decode(HookEnvelope.self, from: data) {
                continuation.yield(envelope)
            }
        }
    }

    /// Para el bucle, espera a que cierre sus fds, borra el socket y termina el stream.
    public func stop() {
        lock.lock()
        if stopped { lock.unlock(); return }
        stopped = true
        lock.unlock()
        var byte: UInt8 = 1
        _ = write(wakeWriteFD, &byte, 1)
        loopDone.wait()
        close(wakeWriteFD)
        unlink(socketPath)
        continuation.finish()
    }
}
