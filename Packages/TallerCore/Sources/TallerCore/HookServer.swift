import Foundation
import Darwin

/// Servidor local sobre socket Unix. Una conexión = un `HookEnvelope` en JSON, hasta EOF.
/// Los datos no decodificables se descartan sin avisar.
public final class HookServer: @unchecked Sendable {
    /// Límite por mensaje: 1 MB de payload en base64 más el sobre.
    static let maxMessageBytes = 4 * 1024 * 1024
    static let readTimeout: TimeInterval = 2

    public let envelopes: AsyncStream<HookEnvelope>

    private let socketPath: String
    private let listenFD: Int32
    private let continuation: AsyncStream<HookEnvelope>.Continuation
    private let lock = NSLock()
    private var stopped = false
    private let handlers = DispatchQueue(label: "taller.hookserver.conn", attributes: .concurrent)

    public init(socketPath: String) throws {
        self.socketPath = socketPath
        self.listenFD = try UnixSocket.listen(path: socketPath)
        var cont: AsyncStream<HookEnvelope>.Continuation!
        self.envelopes = AsyncStream(bufferingPolicy: .unbounded) { cont = $0 }
        self.continuation = cont

        let fd = listenFD
        let thread = Thread { [weak self] in self?.acceptLoop(fd: fd) }
        thread.name = "taller.hookserver.accept"
        thread.start()
    }

    deinit { stop() }

    private var isStopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    private func acceptLoop(fd: Int32) {
        while !isStopped {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, 200)
            if ready <= 0 { continue }
            let client = accept(fd, nil, nil)
            if client < 0 { continue }
            UnixSocket.setNonBlocking(client)
            let continuation = self.continuation
            handlers.async {
                defer { close(client) }
                let data = UnixSocket.readAll(
                    fd: client,
                    maxBytes: Self.maxMessageBytes,
                    deadline: Date().addingTimeInterval(Self.readTimeout)
                )
                if let envelope = try? JSONDecoder().decode(HookEnvelope.self, from: data) {
                    continuation.yield(envelope)
                }
            }
        }
    }

    public func stop() {
        lock.lock()
        if stopped { lock.unlock(); return }
        stopped = true
        lock.unlock()
        close(listenFD)
        unlink(socketPath)
        continuation.finish()
    }
}
