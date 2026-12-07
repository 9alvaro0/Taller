import AppKit
import SwiftUI
import TallerCore

@main
struct TallerApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            // TEMPORAL: se sustituye en Task 9
            TemporaryRootView(model: model)
                .frame(minWidth: 600, minHeight: 400)
        }
    }
}

// TEMPORAL: se sustituye en Task 9
/// Raíz mínima: lista de sesiones con su estado, botón para abrir carpeta y la terminal
/// de la sesión seleccionada.
private struct TemporaryRootView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                List(model.sessions) { session in
                    Button {
                        model.select(session.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.displayName)
                                .fontWeight(session.id == model.selectedID ? .bold : .regular)
                            Text(Self.describe(session.status))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let git = session.git {
                                Text("\(git.branch) +\(git.added) −\(git.deleted) · \(git.files)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    Button("Abrir carpeta…", action: openFolder)
                    Button(model.isSplit ? "Unir" : "Dividir") { model.toggleSplit() }
                    if let id = model.selectedID {
                        Button("Cerrar") { model.close(id) }
                    }
                }
                .padding(8)
            }
            .frame(width: 240)

            if let session = model.selected, let terminal = session.terminal {
                TerminalHostView(session: terminal)
                    .id(session.record.id)
            } else {
                Color(nsColor: TerminalSession.backgroundColor)
            }
        }
    }

    private func openFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desarrollo")
        if panel.runModal() == .OK, let url = panel.url {
            model.openFolder(url)
        }
    }

    private static func describe(_ status: SessionStatus) -> String {
        switch status {
        case .notStarted: "Sin lanzar"
        case .idle: "Listo"
        case .working(_, let activity, _): "Trabajando · \(activity)"
        case .waiting(let message): "Esperando tu respuesta · \(message)"
        case .claudeExited: "Claude Code cerrado"
        }
    }
}
