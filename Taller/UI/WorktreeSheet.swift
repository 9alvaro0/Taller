import SwiftUI
import TallerCore

/// Hoja para crear un worktree del repo de la sesión y abrir en él una sesión nueva.
struct WorktreeSheet: View {
    let session: SessionModel
    /// Crea el worktree; devuelve el error que mostrar o `nil` si fue bien.
    let onCreate: (String) async -> String?

    @State private var branch = ""
    @State private var working = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { branch.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var destination: String? {
        trimmed.isEmpty || GitWorktree.slug(trimmed).isEmpty
            ? nil : GitWorktree.path(forRepo: session.record.path, branch: trimmed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nueva sesión en un worktree de \(session.displayName)")
                .font(.headline)
            Text("Otra copia de trabajo del mismo repo, en su propia rama, para tener otra sesión de Claude Code en paralelo sin pisarse. Si la rama no existe, ni en local ni en el remoto, se crea desde la actual (\(session.git?.branch ?? "HEAD")).")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("feat/nueva-funcion", text: $branch)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .disabled(working)
                .onSubmit(create)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } else if let destination {
                Text(destination)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            HStack {
                if working {
                    ProgressView().controlSize(.small)
                    Text("Creando el worktree…").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(working)
                Button("Crear", action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || destination == nil)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onChange(of: branch) { _, _ in error = nil }
    }

    private func create() {
        guard !working, destination != nil else { return }
        working = true
        error = nil
        let name = trimmed
        Task {
            let failure = await onCreate(name)
            working = false
            if let failure {
                error = failure
            } else {
                dismiss()
            }
        }
    }
}
