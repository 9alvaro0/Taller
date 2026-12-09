import SwiftUI
import TallerCore

/// Hoja para darle a una sesión un nombre propio en la barra lateral, los menús y los avisos.
struct RenameSheet: View {
    let session: SessionModel
    let onSave: (String) -> Void

    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(session: SessionModel, initial: String, onSave: @escaping (String) -> Void) {
        self.session = session
        self.onSave = onSave
        _text = State(initialValue: initial)
    }

    private var folder: String { (session.record.path as NSString).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Renombrar \(session.displayName)")
                .font(.headline)
            Text("Solo cambia cómo se ve en Taller; la carpeta sigue siendo \(folder). Déjalo vacío para volver a su nombre.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField(folder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Guardar", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func save() {
        onSave(text)
        dismiss()
    }
}
