import SwiftUI
import TallerCore

/// Hoja para retomar una conversación guardada de la carpeta de la sesión en una sesión nueva.
struct ConversationsSheet: View {
    let session: SessionModel
    /// Conversaciones que ya están abiertas en alguna sesión (elegirlas lleva a esa sesión).
    let openConversationIDs: Set<String>
    let onResume: (String) -> Void

    @State private var conversations: [ConversationSummary]?
    @State private var selection: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Retomar una conversación de \(session.displayName)")
                .font(.headline)
            Text("Se abre en una sesión nueva con `claude --resume`. Si ya está abierta, vas a su sesión.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            content
                .frame(minHeight: 280)

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(selection.map { openConversationIDs.contains($0) } == true ? "Ir a la sesión" : "Retomar",
                       action: resume)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 560)
        .task {
            let folder = session.record.path
            let list = await Task.detached(priority: .userInitiated) {
                ConversationHistory.list(folder: folder)
            }.value
            conversations = list
            // La más reciente suele ser la de esta misma sesión: se preselecciona la primera que
            // no esté abierta, para que ⌘⇧R y ↵ retomen otra.
            selection = (list.first { !openConversationIDs.contains($0.id) } ?? list.first)?.id
        }
    }

    @ViewBuilder
    private var content: some View {
        if let conversations {
            if conversations.isEmpty {
                Text("No hay conversaciones guardadas de esta carpeta.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(conversations, selection: $selection) { conversation in
                    row(conversation)
                        .tag(conversation.id)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            selection = conversation.id
                            resume()
                        }
                }
                .listStyle(.inset)
            }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ c: ConversationSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(c.topic)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if openConversationIDs.contains(c.id) {
                    Text("abierta")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(Self.relative(c.modified))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            if let last = c.lastPrompt {
                Text(last)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func resume() {
        guard let selection else { return }
        onResume(selection)
        dismiss()
    }
}
