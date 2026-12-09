import AppKit
import SwiftUI
import TallerCore

/// Raíz de la ventana: barra lateral, barra superior, paneles y ⌘K.
struct RootView: View {
    let model: AppModel
    let window: WindowState
    let player: PlayerModel
    @Environment(\.openWindow) private var openWindow

    private var actions: AppActions { AppActions(model: model, window: window) }

    private struct ChangesTrigger: Equatable {
        let id: UUID
        let gitChecks: Int
    }

    /// `nil` con el panel cerrado: así no se pregunta a git por nada que no se ve.
    private var changesTrigger: ChangesTrigger? {
        guard window.changesOpen, let focused = actions.focused else { return nil }
        return ChangesTrigger(id: focused.id, gitChecks: focused.gitChecks)
    }

    private var mainColumn: some View {
        VStack(spacing: 0) {
            if let focused = actions.focused {
                SessionToolbar(session: focused, isSplit: model.isSplit,
                               sessionCount: model.sessions.count, actions: actions)
            } else {
                Color.clear.frame(height: Theme.toolbarHeight)
            }
            Rectangle().fill(Theme.border).frame(height: 1)
            PaneArea(model: model, window: window, actions: actions)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Encima y no en lugar de las terminales: quitarlas o esconderlas cambiaría el tamaño
        // de su PTY. Mientras tanto no tienen el teclado (`PaneArea`).
        .overlay {
            if window.statsOpen {
                StatsPage(stats: model.usageStats, app: model, actions: actions)
            }
        }
    }

    private func changesPanel(_ session: SessionModel) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(width: 1)
            ChangesPanel(session: session, changes: window.changes) {
                window.changesOpen = false
            }
        }
    }

    /// Ancho mínimo que se deja a las terminales al abrir el panel de cambios. Si no cabe a su
    /// lado, el panel se superpone por la derecha en vez de estrecharlas.
    private static let minimumPaneWidth: CGFloat = 520

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, actions: actions, player: player)
                .frame(width: Theme.sidebarWidth)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Theme.border).frame(width: 1)
                }

            GeometryReader { proxy in
                let panelSession = window.changesOpen ? actions.focused : nil
                let beside = proxy.size.width - ChangesPanel.width - 1 >= Self.minimumPaneWidth
                HStack(spacing: 0) {
                    mainColumn
                    if let panelSession, beside {
                        changesPanel(panelSession)
                    }
                }
                .overlay(alignment: .trailing) {
                    if let panelSession, !beside {
                        changesPanel(panelSession)
                            .shadow(color: .black.opacity(0.25), radius: 12, x: -2)
                    }
                }
            }
        }
        // Panel de cambios: sigue a la sesión con foco y se recarga cuando cambia su estado de git.
        .onChange(of: changesTrigger, initial: true) { _, trigger in
            guard let trigger, let focused = actions.focused else { return }
            window.changes.show(sessionID: trigger.id, path: focused.record.path)
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .overlay {
            if window.paletteOpen {
                CommandPalette(model: model, actions: actions)
            } else if window.newSessionOpen {
                NewSessionPalette(model: model, actions: actions)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(MainWindowAccessor(windowState: window))
        .onAppear {
            let open = openWindow
            AppDelegate.openMainWindow = { open(id: "main") }
            window.refreshVisibility()
        }
        .onDisappear {
            window.refreshVisibility(closing: true)
        }
        .onChange(of: window.isOnScreen, initial: true) { _, onScreen in
            player.setOnScreen(onScreen)
        }
        .onChange(of: model.isSplit) { _, isSplit in
            if !isSplit { window.focusedPane = .primary }
        }
        .alert(
            "¿Cerrar la sesión?",
            isPresented: Binding(
                get: { window.pendingClose != nil },
                set: { if !$0 { window.pendingClose = nil } }
            ),
            presenting: window.pendingClose.flatMap(model.session)
        ) { session in
            Button("Cerrar sesión", role: .destructive) {
                actions.close(session.id)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { session in
            Text("Claude Code está trabajando en \(session.displayName). Si cierras la sesión, se detendrá.")
        }
        .modifier(SessionSheets(model: model, window: window))
        .alert(
            "¿Eliminar el worktree?",
            isPresented: Binding(
                get: { window.pendingWorktreeRemoval != nil },
                set: { if !$0 { window.pendingWorktreeRemoval = nil } }
            ),
            presenting: window.pendingWorktreeRemoval.flatMap(model.session)
        ) { session in
            Button("Cerrar y eliminar", role: .destructive) {
                actions.removeWorktree(session.id)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { session in
            Text("Se cerrará la sesión y se borrará la carpeta \(session.record.path). La rama \(session.git?.branch ?? "") se conserva. Si hay cambios sin commitear, git no lo permitirá.")
        }
        .alert(
            "No se ha podido completar",
            isPresented: Binding(
                get: { window.errorMessage != nil },
                set: { if !$0 { window.errorMessage = nil } }
            ),
            presenting: window.errorMessage
        ) { _ in
            Button("Aceptar", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}

/// Hojas que actúan sobre una sesión (argumentos, nombre, worktree, retomar). Van aparte del
/// `body` de `RootView` para que el compilador lo tipe en un tiempo razonable.
private struct SessionSheets: ViewModifier {
    let model: AppModel
    let window: WindowState

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(
                get: { window.editingArguments.flatMap(model.session) },
                set: { if $0 == nil { window.editingArguments = nil } }
            )) { session in
                ArgumentsSheet(
                    session: session,
                    initial: model.claudeArguments(for: session.id) ?? "",
                    onSave: { model.setClaudeArguments($0, for: session.id) }
                )
            }
            .sheet(item: Binding(
                get: { window.renaming.flatMap(model.session) },
                set: { if $0 == nil { window.renaming = nil } }
            )) { session in
                RenameSheet(
                    session: session,
                    initial: model.customName(for: session.id) ?? "",
                    onSave: { model.setCustomName($0, for: session.id) }
                )
            }
            .sheet(item: Binding(
                get: { window.worktreeSource.flatMap(model.session) },
                set: { if $0 == nil { window.worktreeSource = nil } }
            )) { session in
                WorktreeSheet(session: session) { branch in
                    let created = await model.createWorktree(from: session.id, branch: branch)
                    if created == nil { window.focusedPane = .primary }
                    return created
                }
            }
            .sheet(item: Binding(
                get: { window.resumeSource.flatMap(model.session) },
                set: { if $0 == nil { window.resumeSource = nil } }
            )) { session in
                ConversationsSheet(
                    session: session,
                    openConversationIDs: model.openConversationIDs
                ) { conversationID in
                    model.openConversation(folder: session.record.path, conversationID: conversationID)
                    window.focusedPane = .primary
                }
            }
    }
}
