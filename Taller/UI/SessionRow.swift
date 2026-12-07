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
            if session.git != nil {
                Button("Nueva sesión en un worktree…") { actions.newWorktree(from: session.id) }
            }
            Divider()
            Button("Cerrar sesión") { actions.requestClose(session.id) }
            if session.git?.isLinkedWorktree == true {
                Button("Cerrar y eliminar worktree…") { actions.requestRemoveWorktree(session.id) }
            }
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
                    if let gauge = session.contextGauge, gauge.level >= .warning {
                        Text("\(gauge.percent) %")
                            .font(Theme.mono(11, .semibold))
                            .foregroundStyle(Theme.context(gauge.level))
                            .help("Contexto al \(gauge.percent) %: \(gauge.level.advice)")
                    }
                    if let shortcut {
                        Text("⌘\(shortcut)")
                            .font(Theme.mono(11))
                            .foregroundStyle(Theme.mutedText)
                    }
                }
                if let git = session.git {
                    HStack(spacing: 6) {
                        Text(git.branch)
                            .foregroundStyle(Theme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if git.files > 0 {
                            Text("●")
                                .foregroundStyle(Theme.attentionTitle)
                                .help("\(git.files) \(git.files == 1 ? "fichero" : "ficheros") sin commitear")
                        }
                        let sync = SessionText.aheadBehind(ahead: git.ahead, behind: git.behind)
                        if !sync.isEmpty {
                            Text(sync).foregroundStyle(Theme.accentText).fixedSize()
                        }
                    }
                    .font(Theme.mono(11))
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
        if let git = session.git {
            parts.append(git.isLinkedWorktree ? "worktree en la rama \(git.branch)" : "rama \(git.branch)")
            if git.files > 0 { parts.append("cambios sin commitear") }
            let sync = SessionText.aheadBehindSummary(ahead: git.ahead, behind: git.behind)
            if !sync.isEmpty { parts.append(sync) }
        }
        parts.append(activity)
        if let gauge = session.contextGauge, gauge.level >= .warning {
            parts.append("contexto al \(gauge.percent) por ciento")
        }
        if let shortcut { parts.append("Comando \(shortcut)") }
        if isSecondary { parts.append("panel derecho") }
        return parts.joined(separator: ", ")
    }
}
