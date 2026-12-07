import SwiftUI
import TallerCore

/// Fila de la barra lateral: icono, nombre, atajo, rama y estado con actividad.
struct SessionRow: View {
    let session: SessionModel
    let shortcut: Int?
    let isSelected: Bool
    /// Está en el panel derecho de la pantalla dividida.
    var isSecondary = false
    /// Se está arrastrando otra fila encima.
    var isDropTarget = false
    let actions: AppActions

    var body: some View {
        Button { actions.select(session.id) } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(activity: activityText(now: context.date))
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Argumentos de Claude Code…") { actions.editArguments(session.id) }
            Divider()
            Button("Cerrar sesión") { actions.requestClose(session.id) }
        }
    }

    private func activityText(now: Date) -> String {
        session.folderMissing
            ? "La carpeta ya no existe"
            : SessionText.activity(session.status, now: now, waitingSince: session.waitingSince)
    }

    private func content(activity: String) -> some View {
        let style = Theme.style(for: session.status)
        return HStack(alignment: .top, spacing: 10) {
            RepoAvatarView(name: session.displayName)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(session.displayName)
                        .font(Theme.chrome(13, .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let shortcut {
                        Text("⌘\(shortcut)")
                            .font(Theme.mono(11))
                            .foregroundStyle(Theme.mutedText)
                    }
                }
                if let branch = session.git?.branch {
                    Text(branch)
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 6) {
                    StatusDot(color: style.dot)
                    Text(activity)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .font(Theme.chrome(12))
                .foregroundStyle(style.activity)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isDropTarget ? Theme.accent : rowBorder, lineWidth: isDropTarget ? 1.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(activity: activity))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Seleccionada: fondo y borde completos. Panel derecho: los mismos a media opacidad.
    private var rowBackground: Color {
        if isSelected { return Theme.selectedRow }
        return isSecondary ? Theme.selectedRow.opacity(0.5) : .clear
    }

    private var rowBorder: Color {
        if isSelected { return Theme.selectedRowBorder }
        return isSecondary ? Theme.selectedRowBorder.opacity(0.5) : .clear
    }

    private func accessibilityText(activity: String) -> String {
        var parts = [session.displayName]
        if let branch = session.git?.branch { parts.append("rama \(branch)") }
        parts.append(activity)
        if let shortcut { parts.append("Comando \(shortcut)") }
        if isSecondary { parts.append("panel derecho") }
        return parts.joined(separator: ", ")
    }
}
