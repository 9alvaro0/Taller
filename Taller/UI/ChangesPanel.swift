import AppKit
import SwiftUI
import TallerCore

/// Panel de cambios (⌘⇧D): ficheros sin commitear de la sesión con foco y el diff del elegido.
/// Solo lectura: no hace stage, commit ni descarta nada.
struct ChangesPanel: View {
    let session: SessionModel
    let changes: ChangesModel
    let onClose: () -> Void

    static let width: CGFloat = 420

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border).frame(height: 1)
            content
        }
        .frame(width: Self.width)
        .background(Theme.background)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Cambios")
                .font(Theme.chrome(13, .semibold))
            Text(session.displayName)
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.tertiaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            headerButton("arrow.clockwise", help: "Actualizar", action: changes.reload)
            headerButton("xmark", help: "Cerrar ⌘⇧D", action: onClose)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: Theme.toolbarHeight)
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
                .hoverHighlight()
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder
    private var content: some View {
        switch changes.state {
        case .loading:
            message("Leyendo cambios…")
        case .notRepo:
            message("La carpeta no es un repositorio git")
        case .unavailable:
            message("git no respondió. Prueba con ↻.")
        case .files(let files) where files.isEmpty:
            message("Sin cambios respecto a HEAD")
        case .files(let files):
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    fileList(files)
                        .frame(height: min(CGFloat(files.count) * 26 + 12, proxy.size.height * 0.4))
                    Rectangle().fill(Theme.border).frame(height: 1)
                    diffView
                }
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(Theme.chrome(12))
            .foregroundStyle(Theme.tertiaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Lista

    private func fileList(_ files: [ChangedFile]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(files) { file in
                    fileRow(file)
                }
            }
            .padding(.vertical, 6)
        }
        .scrollIndicators(.automatic)
    }

    private func fileRow(_ file: ChangedFile) -> some View {
        let isSelected = file.path == changes.selectedPath
        let name = (file.path as NSString).lastPathComponent
        let folder = (file.path as NSString).deletingLastPathComponent
        return HStack(spacing: 8) {
            Text(Self.letter(file.kind))
                .font(Theme.mono(11, .semibold))
                .foregroundStyle(Self.color(file.kind))
                .frame(width: 12)
            Text(name)
                .font(Theme.chrome(12, isSelected ? .semibold : .regular))
                .lineLimit(1)
                .layoutPriority(1)
            if !folder.isEmpty {
                Text(folder)
                    .font(Theme.chrome(11))
                    .foregroundStyle(Theme.mutedText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: 4)
            counts(file)
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(isSelected ? Theme.selectedRow : .clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { open(file) }
        .onTapGesture { changes.select(file.path) }
        .contextMenu {
            Button("Abrir") { open(file) }
                .disabled(file.kind == .deleted)
            Button("Mostrar en Finder") { reveal(file) }
                .disabled(file.kind == .deleted)
        }
        .help(file.path)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.kindName(file.kind)), \(file.path)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private func counts(_ file: ChangedFile) -> some View {
        if file.isBinary {
            Text("binario").font(Theme.chrome(11)).foregroundStyle(Theme.mutedText)
        } else if file.kind == .untracked {
            Text("nuevo").font(Theme.chrome(11)).foregroundStyle(Theme.mutedText)
        } else {
            HStack(spacing: 6) {
                if let added = file.added, added > 0 {
                    Text(verbatim: "+\(added)").foregroundStyle(Theme.added)
                }
                if let deleted = file.deleted, deleted > 0 {
                    Text(verbatim: "−\(deleted)").foregroundStyle(Theme.deleted)
                }
            }
            .font(Theme.mono(11))
            .fixedSize()
        }
    }

    static func letter(_ kind: ChangedFile.Kind) -> String {
        switch kind {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .untracked: "?"
        case .conflicted: "U"
        }
    }

    static func kindName(_ kind: ChangedFile.Kind) -> String {
        switch kind {
        case .modified: "Modificado"
        case .added: "Añadido"
        case .deleted: "Borrado"
        case .untracked: "Nuevo sin seguimiento"
        case .conflicted: "Con conflicto"
        }
    }

    static func color(_ kind: ChangedFile.Kind) -> Color {
        switch kind {
        case .added, .untracked: Theme.added
        case .deleted, .conflicted: Theme.deleted
        case .modified: Theme.attentionTitle
        }
    }

    private func url(_ file: ChangedFile) -> URL? {
        changes.root?.appendingPathComponent(file.path)
    }

    /// Doble clic y menú › Abrir. "Abrir" un `.command`, un `.app` o un script con permiso de
    /// ejecución es ejecutarlo, y muchos de estos ficheros los ha creado Claude: solo se abre lo
    /// que `FileOpenPolicy` da por texto o código; lo demás se señala en Finder.
    private func open(_ file: ChangedFile) {
        guard file.kind != .deleted, let url = url(file) else { return }
        switch FileOpenPolicy.action(forFileAt: url) {
        case .open: NSWorkspace.shared.open(url)
        case .reveal: NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func reveal(_ file: ChangedFile) {
        guard file.kind != .deleted, let url = url(file) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: Diff

    @ViewBuilder
    private var diffView: some View {
        if let diff = changes.diff {
            if diff.isBinary {
                message("Fichero binario")
            } else if diff.lines.isEmpty {
                message(changes.selectedFile?.kind == .deleted ? "Fichero borrado" : "Sin diferencias de texto")
            } else {
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(diff.lines.enumerated()), id: \.offset) { _, line in
                            diffLine(line)
                        }
                        if diff.truncated {
                            Text("Diff cortado: es demasiado largo para mostrarlo entero.")
                                .font(Theme.chrome(11))
                                .foregroundStyle(Theme.mutedText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        }
                    }
                    .padding(.vertical, 6)
                    // Sin `.textSelection`: el texto seleccionable se lleva el teclado y la
                    // terminal se lo vuelve a quitar con cada repintado.
                }
            }
        } else if changes.diffFailed {
            message("No se pudo leer el diff")
        } else if changes.diffLoading {
            message("Leyendo diff…")
        } else {
            message("Elige un fichero")
        }
    }

    private func diffLine(_ line: DiffLine) -> some View {
        let (prefix, color, background): (String, Color, Color) = switch line.kind {
        case .added: ("+", Theme.added, Theme.added.opacity(0.10))
        case .removed: ("−", Theme.deleted, Theme.deleted.opacity(0.10))
        case .context: (" ", Theme.secondaryText, .clear)
        case .hunk, .meta: ("", Theme.mutedText, .clear)
        }
        return HStack(spacing: 6) {
            Text(prefix)
                .foregroundStyle(color)
                .frame(width: 10, alignment: .leading)
            Text(line.text.isEmpty ? " " : line.text)
                .foregroundStyle(line.kind == .context ? Theme.text : color)
                .fixedSize(horizontal: true, vertical: false)
        }
        .font(Theme.mono(11))
        .padding(.horizontal, 12)
        .padding(.top, line.kind == .hunk ? 6 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
    }
}
