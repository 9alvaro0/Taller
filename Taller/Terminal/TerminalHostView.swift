import AppKit
import SwiftTerm
import SwiftUI

/// Muestra la vista de una `TerminalSession` sin recrearla: la vista vive en la sesión.
struct TerminalHostView: NSViewRepresentable {
    let session: TerminalSession

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        session.view
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}
}
