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
                    branchChip(git.branch)
                    diff(git)
                }
                StatusPill(status: session.status)
                if let usage = session.tokenUsage {
                    tokensChip(usage, context: session.contextTokens)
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

    private func branchChip(_ branch: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.branch")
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rama \(branch)")
    }

    /// Tokens de la conversación. La ayuda da el desglose y el contexto actual.
    private func tokensChip(_ usage: TokenUsage, context: Int?) -> some View {
        var lines = [
            "Tokens de esta conversación: \(SessionText.tokens(usage.total))",
            "Entrada \(SessionText.tokens(usage.input)) · salida \(SessionText.tokens(usage.output))",
            "Caché: leída \(SessionText.tokens(usage.cacheRead)) · escrita \(SessionText.tokens(usage.cacheCreation))",
        ]
        if let context { lines.append("Contexto actual: \(SessionText.tokens(context))") }
        return HStack(spacing: 5) {
            Image(systemName: "number")
                .font(.system(size: 10, weight: .semibold))
            Text(context.map { "\(SessionText.tokens($0)) ctx" } ?? SessionText.tokens(usage.total))
        }
        .font(Theme.mono(12))
        .foregroundStyle(Theme.tertiaryText)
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
