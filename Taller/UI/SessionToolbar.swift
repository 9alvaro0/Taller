import SwiftUI
import TallerCore

/// Barra superior de la sesión con foco: nombre, rama, diff, estado y botones.
struct SessionToolbar: View {
    let session: SessionModel
    let isSplit: Bool
    let sessionCount: Int
    let actions: AppActions

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 12) {
                Text(session.displayName)
                    .font(Theme.chrome(15, .semibold))
                    .lineLimit(1)
                if let git = session.git {
                    branchChip(git.branch, worktree: git.isLinkedWorktree)
                    diff(git)
                    let sync = SessionText.aheadBehind(ahead: git.ahead, behind: git.behind)
                    if !sync.isEmpty {
                        Text(sync)
                            .font(Theme.mono(12))
                            .foregroundStyle(Theme.accentText)
                            .lineLimit(1)
                            .help("Respecto a la rama remota: " + SessionText.aheadBehindSummary(ahead: git.ahead, behind: git.behind))
                            .accessibilityLabel(SessionText.aheadBehindSummary(ahead: git.ahead, behind: git.behind))
                    }
                }
                StatusPill(status: session.status)
                if let usage = session.tokenUsage {
                    tokensChip(usage, gauge: session.contextGauge)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 0)

            HStack(spacing: 6) {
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
        .padding(.leading, 22)
        .padding(.trailing, 16)
        .frame(height: Theme.toolbarHeight)
    }

    private func branchChip(_ branch: String, worktree: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: worktree ? "square.on.square.dashed" : "arrow.triangle.branch")
                .font(.system(size: 11))
            Text(branch)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(Theme.mono(12))
        .foregroundStyle(Theme.branchText)
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(Theme.chipBackground, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.border))
        .help(worktree ? "Worktree en la rama \(branch)" : "Rama \(branch)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(worktree ? "Worktree, rama \(branch)" : "Rama \(branch)")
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
            Image(systemName: level >= .warning ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.50percent")
                .font(.system(size: 10, weight: .semibold))
            Text(gauge.map { "\($0.percent) % ctx" } ?? SessionText.tokens(usage.total))
        }
        .font(Theme.mono(12, level >= .warning ? .semibold : .regular))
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
                .font(.system(size: 14))
                .foregroundStyle(Theme.iconText)
                .frame(width: 34, height: 34)
                .background(isOn ? Theme.selectedRow : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isOn ? Theme.selectedRowBorder : Theme.controlBorder)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
