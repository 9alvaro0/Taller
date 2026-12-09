import AppKit
import SwiftUI
import TallerCore

// Filas, secciones y tarjeta del buscador de ⌘N.
extension NewSessionPalette {
    var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
                TextField("Nueva sesión en…", text: $query)
                    .textFieldStyle(.plain)
                    .font(Theme.chrome(15))
                    .foregroundStyle(Theme.text)
                    .focused($fieldFocused)
                    .accessibilityLabel("Buscar carpeta para la sesión nueva")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.paletteDivider).frame(height: 1) }

            ScrollViewReader { proxy in
                ScrollView { list.padding(8) }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 420)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: highlightedID) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
            }

            HStack(spacing: 14) {
                hint("↵", "abrir")
                if allowsWorktree(highlightedIndex.map { entries[$0] }) {
                    hint("⌘↵", "en un worktree")
                }
                if browsing, treeRows.contains(where: \.isExpandable) {
                    hint("→ ←", "desplegar y plegar")
                }
                hint("esc", "cerrar")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .overlay(alignment: .top) { Rectangle().fill(Theme.paletteDivider).frame(height: 1) }
        }
        .frame(width: 560)
        .background(Theme.paletteBackground, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.paletteBorder))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
    }

    func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Text(key).font(Theme.mono(11, .medium)).foregroundStyle(Theme.secondaryText)
            Text(text).font(Theme.chrome(11)).foregroundStyle(Theme.tertiaryText)
        }
    }

    @ViewBuilder
    var list: some View {
        let recent = recentEntries, others = folderEntries, deeper = foundMatches, extra = otherEntries
        VStack(alignment: .leading, spacing: 0) {
            if !recent.isEmpty {
                sectionTitle("Recientes")
                ForEach(recent) { row($0) }
            }
            if !others.isEmpty {
                sectionTitle(rootTitle).padding(.top, recent.isEmpty ? 0 : 4)
                ForEach(others) { row($0) }
            }
            if !deeper.entries.isEmpty {
                sectionTitle("Más adentro").padding(.top, recent.isEmpty && others.isEmpty ? 0 : 4)
                ForEach(deeper.entries) { row($0) }
                if deeper.more {
                    Text("Hay más repositorios: afina la búsqueda")
                        .font(Theme.chrome(12))
                        .foregroundStyle(Theme.tertiaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
            }
            if !loaded || (scanning && !browsing) {
                ProgressView().controlSize(.small).padding(10)
            }
            ForEach(extra) { row($0).padding(.top, 4) }
            if loaded && !scanning && recent.isEmpty && others.isEmpty && deeper.entries.isEmpty && extra.isEmpty {
                Text("Sin resultados")
                    .font(Theme.chrome(13))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(10)
            }
        }
    }

    func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.chrome(12))
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .accessibilityAddTraits(.isHeader)
    }

    func row(_ entry: Entry) -> some View {
        let isHighlighted = highlightedID == entry.id
        let treeRow = Self.treeRow(entry)
        return HStack(spacing: 0) {
            Button { activate(entry, worktree: false) } label: {
                HStack(spacing: 10) { rowContent(entry) }
                    // Cada nivel del árbol, un poco más adentro.
                    .padding(.leading, 10 + CGFloat(treeRow?.depth ?? 0) * 18)
                    .padding(.trailing, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isHighlighted ? .isSelected : [])
            if browsing, let treeRow, treeRow.isExpandable {
                disclosure(treeRow)
            }
        }
        .background(isHighlighted ? Theme.paletteHighlight : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .id(entry.id)
        .onHover { inside in if inside { highlightedID = entry.id } }
    }

    static func treeRow(_ entry: Entry) -> FolderTreeRow? {
        if case .folder(_, _, .tree(let row)) = entry { row } else { nil }
    }

    /// Flecha de una carpeta que se puede desplegar: lo mismo que → y ← con el ratón.
    func disclosure(_ row: FolderTreeRow) -> some View {
        Button {
            apply(row.isExpanded ? .collapse(row.folder.path) : .expand(row.folder.path))
        } label: {
            Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 4)
        .help(row.isExpanded ? "Plegar (←)" : "Desplegar (→)")
        .accessibilityLabel((row.isExpanded ? "Plegar " : "Desplegar ") + row.folder.name)
    }

    @ViewBuilder
    func rowContent(_ entry: Entry) -> some View {
        switch entry {
        case .folder(let f, let key, let place):
            RepoAvatarView(name: f.name, size: 24)
            Text(f.name)
                .font(Theme.chrome(14, .medium))
                .lineLimit(1)
            if case .found(let parent) = place, !parent.isEmpty {
                Text(parent)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .layoutPriority(-1)
            }
            if browsing, case .tree = place, !f.isGitRepo, children[f.path]?.isEmpty == true {
                Text("sin subcarpetas")
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
            if let branch = branches[f.path] {
                Text(branch)
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            let open = openCount(key)
            if open > 0 {
                Text(open == 1 ? "1 abierta" : "\(open) abiertas")
                    .font(Theme.chrome(12))
                    .foregroundStyle(Theme.accentText)
            }
        case .other:
            Image(systemName: "folder")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(Self.otherTitle)
                .font(Theme.chrome(14))
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
        }
    }
}
