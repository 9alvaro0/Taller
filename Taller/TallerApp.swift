import SwiftUI
import TallerCore

@main
struct TallerApp: App {
    var body: some Scene {
        WindowGroup {
            // TEMPORAL (Task 7): se quita en Task 9
            TerminalTestView()
                .frame(minWidth: 400, minHeight: 300)
        }
    }
}

// TEMPORAL (Task 7): se quita en Task 9
/// Ventana de prueba: abre una sesión de Claude Code en ~/Desarrollo/ACME2.
private struct TerminalTestView: View {
    @State private var session: TerminalSession?

    var body: some View {
        Group {
            if let session {
                TerminalHostView(session: session)
            } else {
                Color(nsColor: TerminalSession.backgroundColor)
            }
        }
        .onAppear {
            guard session == nil else { return }
            let record = SessionRecord(path: NSHomeDirectory() + "/Desarrollo/ACME2")
            let settingsURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("taller-task7-settings.json")
            try? Data("{}".utf8).write(to: settingsURL)
            let command = LaunchCommand.make(record: record, mode: .fresh, settingsPath: settingsURL.path)
            let newSession = TerminalSession(record: record, command: command, extraEnv: [:])
            session = newSession
            newSession.start()
        }
    }
}
