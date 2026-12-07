import Foundation
import Darwin
import os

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
    /// Interno (no privado) para los tests.
    let wakeWriteFD: Int32
    /// Los fds que posee el bucle (escucha y lectura del pipe); solo para comprobar en tests que se cierran.
    let loopOwnedFDs: [Int32]
    private let loopDone = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var stopped = false

    /// Cómo terminó el bucle de accept.
    enum LoopExit: Equatable {
        /// Lo paró `stop()`.
        case stopped
        /// El socket de escucha dejó de servir; el texto dice por qué.
        case failed(String)
    }

    private static let log = Logger(subsystem: "local.taller.core", category: "HookServer")

    /// `onFailure` se llama una vez, desde el hilo del bucle, si el socket de escucha deja
    /// de servir (POLLERR, POLLHUP, POLLNVAL o un error de `poll`). No se llama tras `stop()`.
    public init(socketPath: String, onFailure: (@Sendable (String) -> Void)? = nil) throws {
        self.socketPath = socketPath
        let listenFD = try UnixSocket.listen(path: socketPath)

        var pipeFDs: [Int32] = [0, 0]
        guard pipe(&pipeFDs) == 0 else {
            let e = errno; close(listenFD); unlink(socketPath)
            throw UnixSocketError.syscall("pipe", errno: e)
        }
        for fd in pipeFDs { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        let wakeRead = pipeFDs[0]
        self.loopOwnedFDs = [listenFD, wakeRead]
        self.wakeWriteFD = pipeFDs[1]
        // Si el bucle ya cayó, el extremo de lectura está cerrado: el `write` de `stop()`
        // daría SIGPIPE y mataría la app. Con esto devuelve EPIPE y ya está.
        _ = fcntl(wakeWriteFD, F_SETNOSIGPIPE, 1)

        var cont: AsyncStream<HookEnvelope>.Continuation!
        self.envelopes = AsyncStream(bufferingPolicy: .unbounded) { cont = $0 }
        self.continuation = cont

        let continuation = cont!
        let done = loopDone
        let thread = Thread {
            HookServer.runLoop(listenFD: listenFD, wakeFD: wakeRead, continuation: continuation, onFailure: onFailure)
            done.signal()
        }
        thread.name = "taller.hookserver.accept"
        thread.start()
    }

    deinit { stop() }

    /// Cuerpo del hilo del bucle. Es el dueño de `listenFD` y `wakeFD` y los cierra al
    /// terminar: nadie más puede cerrarlos mientras se usan. Si el bucle cae, lo deja en el
    /// log, termina el stream (nadie más va a escribir en él) y llama a `onFailure`.
    @discardableResult
    static func runLoop(
        listenFD: Int32,
        wakeFD: Int32,
        continuation: AsyncStream<HookEnvelope>.Continuation,
        onFailure: (@Sendable (String) -> Void)?
    ) -> LoopExit {
        let exit = acceptLoop(listenFD: listenFD, wakeFD: wakeFD, continuation: continuation)
        close(listenFD)
        close(wakeFD)
        if case .failed(let reason) = exit {
            log.error("El canal de hooks se ha cerrado: \(reason, privacy: .public)")
            continuation.finish()
            onFailure?(reason)
        }
        return exit
    }

    static func acceptLoop(
        listenFD: Int32,
        wakeFD: Int32,
        continuation: AsyncStream<HookEnvelope>.Continuation
    ) -> LoopExit {
        while true {
            var fds = [
                pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: wakeFD, events: Int16(POLLIN), revents: 0),
            ]
            let ready = poll(&fds, 2, -1)
            if ready < 0 {
                let e = errno
                if e == EINTR { continue }
                return .failed("poll: \(String(cString: strerror(e))) (errno \(e))")
            }
            if fds[1].revents != 0 { return .stopped }
            if fds[0].revents & Int16(POLLIN) == 0 {
                // POLLERR/POLLHUP/POLLNVAL sin datos: el socket de escucha ya no sirve.
                let bad = fds[0].revents & Int16(POLLERR | POLLHUP | POLLNVAL)
                if bad != 0 { return .failed(describe(revents: bad)) }
                continue
            }

            let client = accept(listenFD, nil, nil)
            if client < 0 {
                // Sin descriptores o memoria: pausa breve para no girar al 100 % de CPU.
                let e = errno
                switch e {
                // El fd de escucha no es (o ya no es) un socket de escucha: no se recupera,
                // y reintentar giraría al 100 % de CPU.
                case EBADF, ENOTSOCK, EINVAL:
                    return .failed("accept: \(String(cString: strerror(e))) (errno \(e))")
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

    static func describe(revents: Int16) -> String {
        var names: [String] = []
        if revents & Int16(POLLERR) != 0 { names.append("POLLERR") }
        if revents & Int16(POLLHUP) != 0 { names.append("POLLHUP") }
        if revents & Int16(POLLNVAL) != 0 { names.append("POLLNVAL") }
        return "el socket de escucha devolvió \(names.joined(separator: "|"))"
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
