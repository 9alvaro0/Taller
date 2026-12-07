import Foundation
import os
import Testing
@testable import TallerCore

@Suite(.serialized) struct HookServerTests {
    /// Directorio corto bajo /tmp (sun_path admite ~104 bytes).
    private func shortTempDir() throws -> String {
        var template = Array("/tmp/tlr.XXXXXX".utf8CString)
        guard let ptr = mkdtemp(&template) else { throw CocoaError(.fileWriteUnknown) }
        return String(cString: ptr)
    }

    private static let packageDir: String = {
        // .../Packages/TallerCore/Tests/TallerCoreTests/HookServerTests.swift
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    }()

    /// `swift test` ya compila todos los targets (incluido el ejecutable) y deja `taller-hook`
    /// junto al bundle `.xctest`. No se invoca `swift build --show-bin-path` desde el test:
    /// se queda bloqueado esperando el lock de `.build` que mantiene `swift test`.
    private static let hookBinary: String = {
        var dirs: [String] = []
        for bundle in Bundle.allBundles where bundle.bundlePath.hasSuffix(".xctest") {
            dirs.append(URL(fileURLWithPath: bundle.bundlePath).deletingLastPathComponent().path)
        }
        for arg in CommandLine.arguments {
            if let r = arg.range(of: ".xctest") {
                let bundlePath = String(arg[..<r.lowerBound]) + ".xctest"
                dirs.append(URL(fileURLWithPath: bundlePath).deletingLastPathComponent().path)
            }
        }
        dirs.append(packageDir + "/.build/out/Products/Debug")
        dirs.append(packageDir + "/.build/debug")
        return dirs.map { $0 + "/taller-hook" }
            .first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/nonexistent/taller-hook"
    }()

    private struct HookResult { let status: Int32; let stdout: Data; let elapsed: TimeInterval }

    private func runHook(_ args: [String], env: [String: String], stdin: String?, closeStdin: Bool = true) throws -> HookResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.hookBinary)
        process.arguments = args
        process.environment = env
        let inPipe = Pipe(), outPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = outPipe
        let start = Date()
        try process.run()
        if let stdin { inPipe.fileHandleForWriting.write(Data(stdin.utf8)) }
        if closeStdin { try? inPipe.fileHandleForWriting.close() }
        let out = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try? inPipe.fileHandleForWriting.close()
        return HookResult(status: process.terminationStatus, stdout: out, elapsed: Date().timeIntervalSince(start))
    }

    private func firstEnvelope(_ server: HookServer, timeout: TimeInterval = 3) async -> HookEnvelope? {
        await withTaskGroup(of: HookEnvelope?.self) { group in
            group.addTask {
                for await e in server.envelopes { return e }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeout))
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    @Test func envioLlegaAlServidor() async throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        let server = try HookServer(socketPath: path)
        defer { server.stop() }
        let id = UUID()

        let result = try runHook(["PreToolUse"],
                                 env: ["TALLER_SESSION_ID": id.uuidString, "TALLER_SOCKET": path],
                                 stdin: #"{"tool_name":"Read"}"#)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)

        let envelope = await firstEnvelope(server)
        #expect(envelope?.event == "PreToolUse")
        #expect(envelope?.tallerSessionID == id)
        #expect(envelope.map { String(decoding: $0.payload, as: UTF8.self) } == #"{"tool_name":"Read"}"#)
    }

    @Test func sinEntornoSaleCero() throws {
        let result = try runHook(["PreToolUse"], env: [:], stdin: "{}")
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1)
    }

    @Test func servidorCaidoSaleCero() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let result = try runHook(["Stop"],
                                 env: ["TALLER_SESSION_ID": UUID().uuidString, "TALLER_SOCKET": dir + "/no.sock"],
                                 stdin: "{}")
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1)
    }

    @Test func socketConPermisos0600() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        let server = try HookServer(socketPath: path)
        defer { server.stop() }
        let attrs = try FileManager.default.attributesOfItem(atPath: path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func rutaDemasiadoLargaLanza() throws {
        let path = "/tmp/" + String(repeating: "a", count: 120) + ".sock"
        #expect(throws: (any Error).self) { _ = try HookServer(socketPath: path) }
    }

    @Test func eliminaSocketHuerfanoYStopLoBorra() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        FileManager.default.createFile(atPath: path, contents: Data())
        let server = try HookServer(socketPath: path)
        #expect(FileManager.default.fileExists(atPath: path))
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    // MARK: - Presupuesto de tiempo con stdin abierto

    @Test func stdinAbiertoSinServidorSaleCeroRapido() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let result = try runHook(["Stop"],
                                 env: ["TALLER_SESSION_ID": UUID().uuidString, "TALLER_SOCKET": dir + "/no.sock"],
                                 stdin: nil, closeStdin: false)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1)
    }

    @Test func stdinAbiertoConServidorSaleCeroRapido() async throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        let server = try HookServer(socketPath: path)
        defer { server.stop() }
        let id = UUID()
        let result = try runHook(["Stop"],
                                 env: ["TALLER_SESSION_ID": id.uuidString, "TALLER_SOCKET": path],
                                 stdin: nil, closeStdin: false)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1)
        // El servidor no se queda colgado: sigue entregando.
        let envelope = await firstEnvelope(server)
        #expect(envelope?.tallerSessionID == id)
    }

    // MARK: - Entradas inválidas

    @Test func socketHuerfanoSaleCero() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/orphan.sock"
        let fd = try UnixSocket.listen(path: path)
        close(fd) // el fichero queda, pero nadie escucha
        #expect(FileManager.default.fileExists(atPath: path))
        let result = try runHook(["Stop"],
                                 env: ["TALLER_SESSION_ID": UUID().uuidString, "TALLER_SOCKET": path],
                                 stdin: "{}")
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1)
    }

    @Test func uuidInvalidoNoEnvia() async throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        let server = try HookServer(socketPath: path)
        defer { server.stop() }
        let result = try runHook(["Stop"],
                                 env: ["TALLER_SESSION_ID": "no-es-uuid", "TALLER_SOCKET": path],
                                 stdin: "{}")
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(await firstEnvelope(server, timeout: 0.5) == nil)
    }

    @Test func sinEventoNoEnvia() async throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        let server = try HookServer(socketPath: path)
        defer { server.stop() }
        let result = try runHook([],
                                 env: ["TALLER_SESSION_ID": UUID().uuidString, "TALLER_SOCKET": path],
                                 stdin: "{}")
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(await firstEnvelope(server, timeout: 0.5) == nil)
    }

    // MARK: - Orden

    @Test func envelopesLlegaEnOrden() async throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let path = dir + "/s.sock"
        let server = try HookServer(socketPath: path)
        let id = UUID()
        let events = (0..<30).map { "E\($0)" }
        for event in events {
            let message = try JSONEncoder().encode(HookEnvelope(tallerSessionID: id, event: event, payload: Data()))
            let fd = try #require(UnixSocket.connect(path: path, timeoutMs: 500))
            #expect(UnixSocket.writeAll(fd: fd, data: message, deadline: Date().addingTimeInterval(1)))
            shutdown(fd, SHUT_WR)
            close(fd)
        }
        var received: [String] = []
        for await e in server.envelopes {
            received.append(e.event)
            if received.count == events.count { break }
        }
        server.stop()
        #expect(received == events)
    }

    // MARK: Salida del bucle de accept

    private func makePipe() throws -> (read: Int32, write: Int32) {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return (fds[0], fds[1])
    }

    @Test func bucleConSocketInvalidoTerminaConFallo() throws {
        let wake = try makePipe()
        defer { close(wake.read); close(wake.write) }
        // Un descriptor que no está abierto (y que nadie cierra): poll devuelve POLLNVAL.
        let unopened: Int32 = 9_999
        try #require(fcntl(unopened, F_GETFD) == -1)
        let (_, cont) = AsyncStream<HookEnvelope>.makeStream()
        let exit = HookServer.acceptLoop(listenFD: unopened, wakeFD: wake.read, continuation: cont)
        guard case .failed(let reason) = exit else {
            Issue.record("Se esperaba .failed y llegó \(exit)")
            return
        }
        #expect(reason.contains("POLLNVAL"))
    }

    @Test func bucleDespertadoTerminaSinFallo() throws {
        let wake = try makePipe()
        defer { close(wake.read); close(wake.write) }
        let listen = try makePipe()
        defer { close(listen.read); close(listen.write) }
        var byte: UInt8 = 1
        _ = write(wake.write, &byte, 1)
        let (_, cont) = AsyncStream<HookEnvelope>.makeStream()
        #expect(HookServer.acceptLoop(listenFD: listen.read, wakeFD: wake.read, continuation: cont) == .stopped)
    }

    @Test func falloDelBucleAvisaYTerminaElStream() async throws {
        let wake = try makePipe()
        defer { close(wake.write) }
        // Extremo de escritura de un pipe cuyo lector se cerró: `accept` falla con ENOTSOCK y el
        // bucle termina con .failed (la rama POLLERR/POLLHUP/POLLNVAL la cubre bucleConSocketInvalido).
        // El bucle es dueño de `dead.write` (lo cierra); el test no lo cierra.
        let dead = try makePipe()
        close(dead.read)
        let (stream, cont) = AsyncStream<HookEnvelope>.makeStream()
        let failures = OSAllocatedUnfairLock<[String]>(initialState: [])
        let exit = HookServer.runLoop(listenFD: dead.write, wakeFD: wake.read, continuation: cont) { reason in
            failures.withLock { $0.append(reason) }
        }
        #expect(exit != .stopped)
        #expect(failures.withLock { $0 }.count == 1)
        var received = 0
        for await _ in stream { received += 1 }  // Termina porque el stream se ha cerrado.
        #expect(received == 0)
    }

    @Test func escribirEnElPipeDeDespertarNoDaSIGPIPE() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let server = try HookServer(socketPath: dir + "/s.sock")
        defer { server.stop() }
        #expect(fcntl(server.wakeWriteFD, F_GETNOSIGPIPE) == 1)
    }

    private func isClosed(_ fd: Int32) -> Bool {
        fcntl(fd, F_GETFD) == -1 && errno == EBADF
    }

    /// Determinista: comprueba solo los fds de cada servidor, no el recuento global del proceso
    /// (otros tests abren y cierran fds en paralelo).
    @Test func pararServidoresCierraTodosSusDescriptores() throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        for i in 0..<8 {
            let server = try HookServer(socketPath: dir + "/s\(i).sock")
            let fds = server.loopOwnedFDs + [server.wakeWriteFD]
            #expect(fds.allSatisfy { !isClosed($0) })
            server.stop()
            server.stop()  // Un segundo stop no cierra nada más.
            #expect(fds.allSatisfy { isClosed($0) })
        }
    }

    @Test func stopNormalNoAvisaDeFallo() async throws {
        let dir = try shortTempDir()
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let failures = OSAllocatedUnfairLock<[String]>(initialState: [])
        let server = try HookServer(socketPath: dir + "/s.sock") { reason in
            failures.withLock { $0.append(reason) }
        }
        server.stop()
        #expect(failures.withLock { $0 }.isEmpty)
    }
}
