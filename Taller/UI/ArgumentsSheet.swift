import SwiftUI
import TallerCore

/// Hoja para los argumentos extra de `claude` en un repo (p. ej. `--model opus`).
struct ArgumentsSheet: View {
    let session: SessionModel
    let onSave: (String) -> Void

    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(session: SessionModel, initial: String, onSave: @escaping (String) -> Void) {
        self.session = session
        self.onSave = onSave
        _text = State(initialValue: initial)
    }

    private var preview: String {
        let args = SessionRecord.cleanArguments(text).map { " \($0)" } ?? ""
        return "claude --settings …\(args)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Argumentos de Claude Code en \(session.displayName)")
                .font(.headline)
            Text("Se añaden a la orden `claude` de este repo, tal cual, igual que en la terminal. Se aplican la próxima vez que se abra Claude Code en la sesión.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("--model opus --permission-mode plan", text: $text)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
            } else {
                Text(preview)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Guardar", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private var problem: String? { SessionRecord.argumentsProblem(text) }

    private func save() {
        guard problem == nil else { return }
        onSave(text)
        dismiss()
    }
}
