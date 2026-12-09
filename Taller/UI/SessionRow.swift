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

    @State private var hovering = false

    var body: some View {
        // Los botones del permiso van fuera del botón de la fila: dentro de otro botón no
        // siempre reciben el clic.
        VStack(alignment: .leading, spacing: 0) {
            Button { actions.select(session.id) } label: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    content(activity: activityText(now: context.date))
                }
            }
            .buttonStyle(.plain)
            .help(helpText)
            if let permission = session.pendingPermission {
                permissionBar(permission)
            }
        }
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Renombrar…") { actions.rename(session.id) }
            Button("Argumentos de Claude Code…") { actions.editArguments(session.id) }
            Button("Retomar otra conversación…") { actions.resumeConversation(from: session.id) }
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

    /// Ayuda de la fila: el título completo y el último prompt (la fila los corta a una línea).
    private var helpText: String {
        var lines: [String] = []
        // Con nombre propio, la carpeta ya no se ve en la fila.
        let folder = (session.record.path as NSString).lastPathComponent
        if !session.displayName.hasPrefix(folder) {
            lines.append("Carpeta: \(folder)")
        }
        if let title = SessionText.topic(title: session.conversationTitle, lastPrompt: nil) {
            lines.append(title)
        }
        if let prompt = SessionText.topic(title: nil, lastPrompt: session.lastPrompt) {
            lines.append("Último prompt: \(prompt)")
        }
        return lines.joined(separator: "\n")
    }

    private func activityText(now: Date) -> String {
        session.folderMissing
            ? "La carpeta ya no existe"
            : SessionText.activity(session.status, now: now, waitingSince: session.waitingSince)
    }

    private func content(activity: String) -> some View {
        let style = Theme.style(for: session.status)
        return HStack(alignment: .top, spacing: 9) {
            RepoAvatarView(name: session.displayName, size: 22)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(session.displayName)
                        .font(Theme.chrome(13, isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let gauge = session.contextGauge, gauge.level >= .warning {
                        Text("\(gauge.percent) %")
                            .font(Theme.mono(11, .semibold))
                            .foregroundStyle(Theme.context(gauge.level))
                            .help("Contexto al \(gauge.percent) %: \(gauge.level.advice)")
                    }
                    // El atajo solo se ve al pasar el ratón: así la lista no se llena de ⌘1…⌘9.
                    if let shortcut {
                        Text("⌘\(shortcut)")
                            .font(Theme.chrome(11))
                            .foregroundStyle(Theme.mutedText)
                            .opacity(hovering ? 1 : 0)
                    }
                }
                if let topic = session.topic {
                    Text(topic)
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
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
                            Text(sync).foregroundStyle(Theme.tertiaryText).fixedSize()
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
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(activity: activity))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Lo que pide Claude Code y los botones para responder sin ir a la terminal. Alineado con
    /// el texto de la fila (detrás del avatar).
    private func permissionBar(_ permission: PendingPermission) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if permission.activity != nil {
                Text(permission.summary)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .help(permission.message)
            }
            HStack(spacing: 4) {
                permissionButton("Permitir", answer: .allow, permission: permission)
                    .foregroundStyle(Theme.accentText)
                permissionButton("Denegar", answer: .deny, permission: permission)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.leading, 8 + 22 + 9)
        .padding(.trailing, 8)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func permissionButton(_ title: String, answer: PermissionAnswer, permission: PendingPermission) -> some View {
        Button {
            actions.model.answerPermission(answer, requestID: permission.id, in: session.id)
        } label: {
            Text(title)
                .font(Theme.chrome(12, .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .hoverHighlight(cornerRadius: 5)
        }
        .buttonStyle(.plain)
        .help(answer == .allow
              ? "Pulsa ↵ en el diálogo de Claude Code: permitir esta vez"
              : "Pulsa Esc en el diálogo de Claude Code: no permitir")
    }

    /// Seleccionada: fondo plano. Panel derecho: el mismo a media opacidad. Encima: el de hover.
    private var rowBackground: Color {
        if isSelected { return Theme.selectedRow }
        if isSecondary { return Theme.selectedRow.opacity(0.5) }
        return hovering ? Theme.hoverFill : .clear
    }

    private func accessibilityText(activity: String) -> String {
        var parts = [session.displayName]
        if let topic = session.topic { parts.append(topic) }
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
