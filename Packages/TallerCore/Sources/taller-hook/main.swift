import Foundation
import Darwin
import TallerCore

// Reenvía el JSON del hook de Claude Code a la app Taller por socket Unix.
// Nunca debe romper ni retrasar a Claude Code: sale con 0 pase lo que pase y en menos de 1 s.

let start = Date()
/// Presupuesto total; todos los timeouts se calculan a partir de lo que queda.
let deadline = start.addingTimeInterval(0.8)
let stdinSlice: TimeInterval = 0.35
let maxStdin = 1_048_576

func remainingMs() -> Int32 { Int32(max(0, deadline.timeIntervalSinceNow * 1000)) }

func forward() {
    let args = CommandLine.arguments
    let env = ProcessInfo.processInfo.environment
    guard args.count >= 2, !args[1].isEmpty,
          let idString = env["TALLER_SESSION_ID"], let sessionID = UUID(uuidString: idString),
          let socketPath = env["TALLER_SOCKET"], !socketPath.isEmpty else { return }

    // Conectar primero: si la app no está, se sale rápido sin esperar a stdin.
    guard let fd = UnixSocket.connect(path: socketPath, timeoutMs: min(500, remainingMs())) else { return }
    defer { close(fd) }

    var payload = Data()
    if isatty(STDIN_FILENO) == 0 {
        let stdinDeadline = min(deadline, Date().addingTimeInterval(stdinSlice))
        payload = UnixSocket.readAll(fd: STDIN_FILENO, maxBytes: maxStdin, deadline: stdinDeadline)
    }

    let envelope = HookEnvelope(tallerSessionID: sessionID, event: args[1], payload: payload)
    guard let message = try? JSONEncoder().encode(envelope) else { return }
    guard UnixSocket.writeAll(fd: fd, data: message, deadline: deadline) else { return }
    shutdown(fd, SHUT_WR)
}

forward()
exit(0)
