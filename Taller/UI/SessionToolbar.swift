import SwiftUI
import TallerCore

/// Barra superior de la sesión con foco: nombre, rama, diff, estado y botones.
struct SessionToolbar: View {
    let session: SessionModel
    let isSplit: Bool
    let sessionCount: Int
    let actions: AppActions

    /// Sesión en la que hay un `/clear` pendiente de confirmar (el diálogo la recuerda aunque
    /// entretanto cambie la sesión con foco).
    @State private var clearTarget: ClearTarget?

    private struct ClearTarget: Identifiable {
        let id: UUID
        let name: String
    }

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 14) {
                Text(session.displayName)
                    .font(Theme.chrome(14, .semibold))
                    .lineLimit(1)
                if let git = session.git {
                    branchChip(git.branch, worktree: git.isLinkedWorktree)
                    Button(action: actions.toggleChanges) {
                        diff(git)
                    }
                    .buttonStyle(.plain)
                    .help("Ver los cambios ⌘⇧D")
                    let sync = SessionText.aheadBehind(ahead: git.ahead, behind: git.behind)
                    if !sync.isEmpty {
                        Text(sync)
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.tertiaryText)
                            .lineLimit(1)
                            .help("Respecto a la rama remota: " + SessionText.aheadBehindSummary(ahead: git.ahead, behind: git.behind))
                            .accessibilityLabel(SessionText.aheadBehindSummary(ahead: git.ahead, behind: git.behind))
                    }
                }
                StatusPill(status: session.status)
                if let usage = session.tokenUsage {
                    contextControl(usage, gauge: session.contextGauge)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                // Siempre habilitado; con una sola sesión la ayuda lo explica y no hace nada.
                iconButton("rectangle.split.2x1",
                           label: SessionText.splitActionTitle(isSplit: isSplit, sessionCount: sessionCount) ?? "Dividir pantalla",
                           help: SessionText.splitButtonHelp(isSplit: isSplit, sessionCount: sessionCount),
                           isOn: isSplit, action: actions.toggleSplit)
                if session.xcodeProject != nil {
                    iconButton("chevron.left.forwardslash.chevron.right", label: "Abrir en Xcode", help: "Abrir en Xcode") {
                        actions.openInXcode(session)
                    }
                }
                iconButton("folder", label: "Abrir en Finder", help: "Abrir en Finder") {
                    actions.openInFinder(session)
                }
                .disabled(session.folderMissing)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: Theme.toolbarHeight)
    }

    private func branchChip(_ branch: String, worktree: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: worktree ? "square.on.square.dashed" : "arrow.triangle.branch")
                .font(.system(size: 11))
                .foregroundStyle(Theme.mutedText)
            Text(branch)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(Theme.mono(12))
        .foregroundStyle(Theme.secondaryText)
        .help(worktree ? "Worktree en la rama \(branch)" : "Rama \(branch)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(worktree ? "Worktree, rama \(branch)" : "Rama \(branch)")
    }

    /// El chip de contexto; desde el 70 % es un menú con lo que conviene hacer (`ContextActions`).
    /// Solo con Claude Code abierto: las órdenes se escriben en su terminal.
    @ViewBuilder
    private func contextControl(_ usage: TokenUsage, gauge: ContextGauge?) -> some View {
        let level = gauge?.level ?? .normal
        // La skill de handoff solo importa desde el 85 %: no se mira el disco en cada repintado.
        let options = ContextActions.actions(
            level: level, handoffAvailable: level >= .critical && ContextActions.handoffAvailable())
        let id = session.id
        Group {
            if options.isEmpty || session.terminal == nil || session.shellExited || session.status == .claudeExited {
                tokensChip(usage, gauge: gauge)
            } else {
                let ready = actions.canSendCommand(to: session)
                Menu {
                    Section(ready ? "Contexto al \(gauge?.percent ?? 0) %" : "Disponible cuando Claude termine") {
                        ForEach(options, id: \.command) { option in
                            Button("\(option.title) (\(option.command))") {
                                if option.needsConfirmation {
                                    clearTarget = ClearTarget(id: id, name: session.displayName)
                                } else {
                                    actions.sendCommand(option.command, to: id)
                                }
                            }
                            .disabled(!ready)
                        }
                    }
                } label: {
                    tokensChip(usage, gauge: gauge)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .confirmationDialog("¿Empezar una conversación nueva en \(clearTarget?.name ?? "")?",
                            isPresented: Binding(get: { clearTarget != nil }, set: { if !$0 { clearTarget = nil } }),
                            presenting: clearTarget) { target in
            Button("Empezar de cero (/clear)", role: .destructive) {
                actions.sendCommand("/clear", to: target.id)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Claude Code olvidará la conversación actual. Si quieres conservar el estado, guarda antes un handoff.")
        }
    }

    /// Contexto ocupado en % (color según 50 / 70 / 85 %). La ayuda da el desglose de tokens.
    private func tokensChip(_ usage: TokenUsage, gauge: ContextGauge?) -> some View {
        var lines: [String] = []
        if let gauge {
            lines.append("Contexto: \(gauge.percent) % (\(SessionText.tokens(gauge.context)) de \(SessionText.tokens(gauge.window))) · \(gauge.level.advice)")
        }
        lines += [
            "Tokens de esta conversación: \(SessionText.tokens(usage.total))",
            "Entrada \(SessionText.tokens(usage.input)) · salida \(SessionText.tokens(usage.output))",
            "Caché: leída \(SessionText.tokens(usage.cacheRead)) · escrita \(SessionText.tokens(usage.cacheCreation))",
        ]
        let level = gauge?.level ?? .normal
        return HStack(spacing: 5) {
            if level >= .warning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(gauge.map { "\($0.percent) % contexto" } ?? SessionText.tokens(usage.total))
        }
        .font(Theme.chrome(12, level >= .warning ? .semibold : .regular))
        .monospacedDigit()
        .foregroundStyle(Theme.context(level))
        .lineLimit(1)
        .help(lines.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.joined(separator: ". "))
    }

    private func diff(_ git: GitInfo) -> some View {
        let added = Text(verbatim: "+\(git.added)").foregroundStyle(Theme.added)
        let deleted = Text(verbatim: "−\(git.deleted)").foregroundStyle(Theme.deleted)
        let files = Text(verbatim: "· \(git.files) \(git.files == 1 ? "fichero" : "ficheros")").foregroundStyle(Theme.tertiaryText)
        return Text("\(added) \(deleted) \(files)")
            .font(Theme.mono(12))
            .lineLimit(1)
            .accessibilityLabel(SessionText.diffSummary(added: git.added, deleted: git.deleted, files: git.files))
    }

    private func iconButton(
        _ symbol: String,
        label: String,
        help: String,
        isOn: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(isOn ? Theme.text : Theme.tertiaryText)
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
                .hoverHighlight(isOn: isOn)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
