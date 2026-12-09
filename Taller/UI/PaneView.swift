import SwiftUI
import TallerCore

/// Zona de paneles: uno o dos (pantalla dividida). Todas las terminales lanzadas viven en
/// un único `ForEach` estable por sesión, de modo que cambiar de sesión o de panel solo
/// mueve u oculta su vista; nunca la recrea.
struct PaneArea: View {
    let model: AppModel
    let window: WindowState
    let actions: AppActions

    /// Margen de la terminal dentro del panel (el fondo es el mismo que el de la terminal).
    private static let terminalInsets = EdgeInsets(top: 10, leading: 14, bottom: 6, trailing: 8)
    private static let reopenBarHeight: CGFloat = 48
    private static let auxHeaderHeight: CGFloat = 26

    /// Zona de Claude Code y, si la shell auxiliar está a la vista, la suya debajo (38 % del
    /// alto, al menos 140 pt, dejando siempre 120 pt arriba).
    private static func areas(_ content: CGRect, _ session: SessionModel) -> (main: CGRect, aux: CGRect?) {
        guard session.auxVisible, session.auxTerminal != nil, content.height > 260 else { return (content, nil) }
        let auxHeight = min(max(140, (content.height * 0.38).rounded()), content.height - 120)
        let main = CGRect(x: content.minX, y: content.minY, width: content.width, height: content.height - auxHeight)
        let aux = CGRect(x: content.minX, y: main.maxY, width: content.width, height: auxHeight)
        return (main, aux)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = Layout(size: proxy.size, isSplit: model.secondary != nil)
            ZStack(alignment: .topLeading) {
                Theme.background

                if model.sessions.isEmpty {
                    emptyState.frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    // Debajo de las terminales: un clic en el margen da el foco al panel.
                    ForEach(panes(layout)) { pane in
                        paneHitArea(pane)
                    }

                    ForEach(panes(layout)) { pane in
                        paneChrome(pane)
                    }

                    ForEach(model.sessions) { session in
                        if let terminal = session.terminal {
                            terminalView(session, terminal: terminal, layout: layout, hiddenArea: CGRect(origin: .zero, size: proxy.size))
                        }
                    }

                    ForEach(model.sessions) { session in
                        if let aux = session.auxTerminal {
                            auxTerminalView(session, terminal: aux, layout: layout, hiddenArea: CGRect(origin: .zero, size: proxy.size))
                        }
                    }

                    ForEach(panes(layout)) { pane in
                        paneOverlay(pane)
                    }

                    ForEach(panes(layout)) { pane in
                        if !pane.session.folderMissing, let aux = Self.areas(pane.content, pane.session).aux {
                            auxHeader(pane, area: aux)
                        }
                    }

                    if window.findOpen, let pane = panes(layout).first(where: \.isFocused),
                       let target = findTarget(pane) {
                        FindBar(terminal: target.terminal, window: window, onClose: actions.closeFind)
                            // Otra sesión u otro panel: barra nueva. Al pasar el teclado de una
                            // terminal a la otra del mismo panel es la misma barra, que cambia de
                            // terminal (y de sitio) sin quitarle el teclado a la que se ha pulsado.
                            .id(pane.session.id)
                            .padding(.top, 8)
                            .padding(.trailing, 12)
                            .frame(width: target.area.width, height: target.area.height, alignment: .topTrailing)
                            .position(x: target.area.midX, y: target.area.midY)
                            .zIndex(4)
                    }
                }
            }
        }
    }

    // MARK: Geometría

    private struct Layout {
        let primary: CGRect
        let secondary: CGRect?
        let hasHeaders: Bool

        init(size: CGSize, isSplit: Bool) {
            if isSplit {
                let width = (size.width - 1) / 2
                primary = CGRect(x: 0, y: 0, width: width, height: size.height)
                secondary = CGRect(x: width + 1, y: 0, width: size.width - width - 1, height: size.height)
            } else {
                primary = CGRect(origin: .zero, size: size)
                secondary = nil
            }
            hasHeaders = isSplit
        }

        /// Zona de contenido del panel (sin la cabecera).
        func content(_ pane: CGRect) -> CGRect {
            guard hasHeaders else { return pane }
            let header = Theme.paneHeaderHeight
            return CGRect(x: pane.minX, y: pane.minY + header, width: pane.width, height: max(0, pane.height - header))
        }
    }

    private struct Pane: Identifiable {
        let id: WindowState.Pane
        let session: SessionModel
        let frame: CGRect
        let content: CGRect
        let isFocused: Bool
        let showsHeader: Bool
    }

    private func panes(_ layout: Layout) -> [Pane] {
        var result: [Pane] = []
        let focused = actions.focusedID
        if let s = model.selected {
            result.append(Pane(id: .primary, session: s, frame: layout.primary, content: layout.content(layout.primary),
                               isFocused: s.id == focused, showsHeader: layout.hasHeaders))
        }
        if let s = model.secondary, let frame = layout.secondary {
            result.append(Pane(id: .secondary, session: s, frame: frame, content: layout.content(frame),
                               isFocused: s.id == focused, showsHeader: true))
        }
        return result
    }

    /// Claude Code se ha cerrado pero la shell sigue viva: se ofrece volver a abrirlo.
    private static func canOpenClaude(_ session: SessionModel) -> Bool {
        session.status == .claudeExited && !session.shellExited && session.terminal != nil
    }

    private static func showsBottomBar(_ session: SessionModel) -> Bool {
        session.shellExited || canOpenClaude(session)
    }

    private func terminalRect(in content: CGRect, session: SessionModel) -> CGRect {
        let i = Self.terminalInsets
        let bottom = i.bottom + (Self.showsBottomBar(session) ? Self.reopenBarHeight : 0)
        return CGRect(
            x: content.minX + i.leading,
            y: content.minY + i.top,
            width: max(0, content.width - i.leading - i.trailing),
            height: max(0, content.height - i.top - bottom)
        )
    }

    /// Terminal en la que busca ⌘F y zona sobre la que se dibuja la barra: la shell auxiliar si
    /// está a la vista y tiene el teclado (bajo su cabecera); si no, Claude Code.
    private func findTarget(_ pane: Pane) -> (terminal: TerminalSession, area: CGRect)? {
        let session = pane.session
        let areas = Self.areas(pane.content, session)
        if session.auxFocused, let aux = session.auxTerminal, let area = areas.aux {
            let below = CGRect(x: area.minX, y: area.minY + Self.auxHeaderHeight,
                               width: area.width, height: max(0, area.height - Self.auxHeaderHeight))
            return (aux, below)
        }
        guard let terminal = session.terminal else { return nil }
        return (terminal, areas.main)
    }

    // MARK: Terminales

    @ViewBuilder
    private func terminalView(_ session: SessionModel, terminal: TerminalSession, layout: Layout, hiddenArea: CGRect) -> some View {
        let pane = panes(layout).first { $0.session.id == session.id }
        let isVisible = pane != nil
        // Las ocultas tienen siempre el tamaño de la zona entera (sin dividir ni cabecera),
        // así que dividir o cambiar de sesión no redimensiona su PTY.
        let rect = terminalRect(in: pane.map { Self.areas($0.content, session).main } ?? hiddenArea, session: session)
        // Con ⌘K o ⌘F abiertos el teclado es de su campo de texto, no de la terminal; con la
        // shell auxiliar activa, es de ella.
        let isFocused = pane?.isFocused == true && !window.paletteOpen && !window.newSessionOpen
            && !window.statsOpen
            && !(window.findOpen && window.findFieldFocused)
            && !(session.auxVisible && session.auxFocused)
        TerminalHostView(
            session: terminal,
            isVisible: isVisible,
            isFocused: isFocused,
            onFocusRequest: pane.map { p in {
                // Con Estadísticas encima, el clic es suyo.
                guard !window.statsOpen else { return }
                actions.focus(p.id)
                model.setAuxFocused(false, id: session.id)
            } }
        )
        .id(session.record.id)
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .zIndex(isVisible ? 1 : 0)
        .accessibilityHidden(!isVisible)
    }

    /// Shell auxiliar (⌘J): debajo de Claude Code en el panel de su sesión; oculta, viva.
    @ViewBuilder
    private func auxTerminalView(_ session: SessionModel, terminal: TerminalSession, layout: Layout, hiddenArea: CGRect) -> some View {
        let pane = panes(layout).first { $0.session.id == session.id }
        let auxArea = pane.flatMap { Self.areas($0.content, session).aux }
        let isVisible = auxArea != nil
        let rect: CGRect = {
            guard let auxArea else { return terminalRect(in: hiddenArea, session: session) }
            let i = Self.terminalInsets
            let top = auxArea.minY + Self.auxHeaderHeight + 4
            return CGRect(x: auxArea.minX + i.leading, y: top,
                          width: max(0, auxArea.width - i.leading - i.trailing),
                          height: max(0, auxArea.maxY - i.bottom - top))
        }()
        let isFocused = isVisible && pane?.isFocused == true && session.auxFocused && !window.paletteOpen && !window.newSessionOpen
            && !window.statsOpen
            && !(window.findOpen && window.findFieldFocused)
        TerminalHostView(
            session: terminal,
            isVisible: isVisible,
            isFocused: isFocused,
            onFocusRequest: pane.map { p in {
                guard !window.statsOpen else { return }
                actions.focus(p.id)
                model.setAuxFocused(true, id: session.id)
            } }
        )
        .id("aux-" + session.record.id.uuidString)
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .zIndex(isVisible ? 1 : 0)
        .accessibilityHidden(!isVisible)
    }

    /// Cabecera de la shell auxiliar: separa las dos terminales y dice cuál tiene el teclado.
    private func auxHeader(_ pane: Pane, area: CGRect) -> some View {
        let active = pane.isFocused && pane.session.auxFocused
        return HStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 11))
                .accessibilityHidden(true)
            Text("Shell")
                .font(Theme.chrome(12, .medium))
            Text((pane.session.record.path as NSString).abbreviatingWithTildeInPath)
                .font(Theme.mono(11))
                .foregroundStyle(Theme.tertiaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button {
                actions.focus(pane.id)
                model.toggleAuxShell(pane.session.id)
            } label: {
                Text("⌘J")
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.mutedText)
            }
            .buttonStyle(.plain)
            .help("Ocultar la shell (sigue abierta)")
            .accessibilityLabel("Ocultar la shell")
        }
        .foregroundStyle(active ? Theme.text : Theme.secondaryText)
        .padding(.horizontal, 14)
        .frame(width: area.width, height: Self.auxHeaderHeight)
        .background(Theme.sidebar)
        .overlay(alignment: .top) {
            Rectangle().fill(active ? Theme.accent : Theme.border).frame(height: active ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            actions.focus(pane.id)
            model.setAuxFocused(true, id: pane.session.id)
        }
        .position(x: area.midX, y: area.minY + Self.auxHeaderHeight / 2)
        .zIndex(2)
    }

    // MARK: Cabeceras y estados del panel

    /// Todo el panel, por detrás de la terminal (que tiene su propio clic). Recoge los clics
    /// en el margen de alrededor de la terminal y en zonas vacías.
    private func paneHitArea(_ pane: Pane) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { actions.focus(pane.id) }
            .frame(width: pane.frame.width, height: pane.frame.height)
            .position(x: pane.frame.midX, y: pane.frame.midY)
            .zIndex(0.5)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func paneChrome(_ pane: Pane) -> some View {
        ZStack(alignment: .topLeading) {
            if pane.id == .secondary {
                Rectangle().fill(Theme.border).frame(width: 1)
                    .offset(x: -1)
            }
            if pane.showsHeader {
                PaneHeader(session: pane.session)
                    .frame(height: Theme.paneHeaderHeight)
                    .contentShape(Rectangle())
                    .onTapGesture { actions.focus(pane.id) }
                if pane.isFocused {
                    Rectangle().fill(Theme.accent).frame(height: Theme.focusLineHeight)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: pane.frame.width, height: pane.frame.height, alignment: .topLeading)
        .position(x: pane.frame.midX, y: pane.frame.midY)
        .zIndex(2)
    }

    @ViewBuilder
    private func paneOverlay(_ pane: Pane) -> some View {
        let s = pane.session
        if s.folderMissing {
            FolderMissingView(path: s.record.path) { actions.requestClose(s.id) }
                .frame(width: pane.content.width, height: pane.content.height)
                .background(Theme.background)
                .contentShape(Rectangle())
                .onTapGesture { actions.focus(pane.id) }
                .position(x: pane.content.midX, y: pane.content.midY)
                .zIndex(3)
        } else if s.shellExited {
            PaneBottomBar(message: "La sesión ha terminado", buttonTitle: "Reabrir sesión") {
                actions.focus(pane.id)
                model.relaunch(s.id)
            }
            .frame(width: pane.content.width, height: Self.reopenBarHeight)
            .contentShape(Rectangle())
            .onTapGesture { actions.focus(pane.id) }
            .position(x: pane.content.midX, y: Self.areas(pane.content, s).main.maxY - Self.reopenBarHeight / 2)
            .zIndex(3)
        } else if Self.canOpenClaude(s) {
            PaneBottomBar(message: "Claude Code se ha cerrado", buttonTitle: "Abrir Claude Code") {
                actions.focus(pane.id)
                model.openClaude(s.id)
            }
            .frame(width: pane.content.width, height: Self.reopenBarHeight)
            .contentShape(Rectangle())
            .onTapGesture { actions.focus(pane.id) }
            .position(x: pane.content.midX, y: Self.areas(pane.content, s).main.maxY - Self.reopenBarHeight / 2)
            .zIndex(3)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("Ninguna sesión abierta")
                .font(Theme.chrome(15, .semibold))
            Text("Elige la carpeta de un repositorio para abrir Claude Code en ella.")
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.secondaryText)
            Button("Nueva sesión", action: actions.newSession)
                .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

/// Cabecera fina de cada panel en pantalla dividida.
private struct PaneHeader: View {
    let session: SessionModel

    var body: some View {
        let style = Theme.style(for: session.status)
        HStack(spacing: 8) {
            StatusDot(color: style.dot)
            Text(session.displayName)
                .font(Theme.chrome(12, .medium))
                .lineLimit(1)
            if let branch = session.git?.branch {
                Text(branch)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(SessionText.stateLabel(session.status))
                .font(Theme.chrome(12))
                .foregroundStyle(style.pillForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.paneHeaderBorder).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Panel de una sesión cuya carpeta ya no existe.
private struct FolderMissingView: View {
    let path: String
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 28))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            Text("La carpeta ya no existe")
                .font(Theme.chrome(15, .semibold))
            Text(path)
                .font(Theme.mono(12))
                .foregroundStyle(Theme.tertiaryText)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            Button("Cerrar sesión", action: onClose)
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

/// Barra al pie del panel: la shell ha terminado, o Claude Code se ha cerrado en una shell viva.
private struct PaneBottomBar: View {
    let message: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(Theme.chrome(13))
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 0)
            Button(buttonTitle, action: action)
        }
        .padding(.horizontal, 16)
        .background(Theme.searchBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }
}
