import Foundation
import Darwin
import TallerCore

// Reenvía el JSON del hook de Claude Code a la app Taller por socket Unix.
// Nunca debe romper ni retrasar a Claude Code: sale con 0 pase lo que pase y en menos de 1 s.

let start = Date()
let totalBudget: TimeInterval = 0.9
let maxStdin = 1_048_576

func forward() {
    let args = CommandLine.arguments
    let env = ProcessInfo.processInfo.environment
    guard args.count >= 2, !args[1].isEmpty,
          let idString = env["TALLER_SESSION_ID"], let sessionID = UUID(uuidString: idString),
          let socketPath = env["TALLER_SOCKET"], !socketPath.isEmpty else { return }

    let deadline = start.addingTimeInterval(totalBudget)
    var payload = Data()
    if isatty(STDIN_FILENO) == 0 {
        payload = UnixSocket.readAll(fd: STDIN_FILENO, maxBytes: maxStdin, deadline: deadline)
    }

    let envelope = HookEnvelope(tallerSessionID: sessionID, event: args[1], payload: payload)
    guard let message = try? JSONEncoder().encode(envelope) else { return }

    guard let fd = UnixSocket.connect(path: socketPath, timeoutMs: 500) else { return }
    defer { close(fd) }
    let writeDeadline = min(deadline, Date().addingTimeInterval(0.5))
    guard UnixSocket.writeAll(fd: fd, data: message, deadline: writeDeadline) else { return }
    shutdown(fd, SHUT_WR)
}

forward()
exit(0)
