import AppKit
import SwiftUI

/// Muestra la vista de una `TerminalSession` sin recrearla: la vista vive en la sesión y
/// se cuelga de un contenedor. Si la sesión cambia de terminal (al reabrirla), el
/// contenedor cambia la vista colgada.
///
/// Las terminales ocultas siguen en la ventana (el contenedor se oculta con `isHidden`),
/// así que el proceso sigue corriendo y el scrollback se conserva.
struct TerminalHostView: NSViewRepresentable {
    let session: TerminalSession
    /// Visible en algún panel.
    var isVisible = true
    /// Debe tener el foco del teclado (es la terminal del panel con foco).
    var isFocused = false
    /// Se llama al hacer clic en la terminal visible.
    var onFocusRequest: (() -> Void)?

    func makeNSView(context: Context) -> TerminalContainerView {
        let container = TerminalContainerView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        update(container)
        return container
    }

    func updateNSView(_ nsView: TerminalContainerView, context: Context) {
        update(nsView)
    }

    private func update(_ container: TerminalContainerView) {
        container.onFocusRequest = onFocusRequest
        container.host(session.view)
        container.setState(visible: isVisible, focused: isFocused)
    }
}

/// Contenedor de la vista de terminal. Gestiona su visibilidad y el first responder:
/// solo la terminal con foco lo tiene, y una oculta nunca se queda con el teclado.
final class TerminalContainerView: NSView {
    var onFocusRequest: (() -> Void)?

    private weak var hosted: NSView?
    private var wantsFocus = false
    private var mouseMonitor: Any?

    func host(_ view: NSView) {
        guard hosted !== view else { return }
        hosted?.removeFromSuperview()
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        hosted = view
        applyFocus()
    }

    func setState(visible: Bool, focused: Bool) {
        if isHidden == visible { isHidden = !visible }
        wantsFocus = visible && focused
        applyFocus()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installMouseMonitor()
            applyFocus()
        } else {
            removeMouseMonitor()
        }
    }

    /// Da el teclado a la terminal si debe tenerlo, o se lo quita si no.
    private func applyFocus() {
        guard let window, let hosted else { return }
        let holdsFocus = (window.firstResponder as? NSView).map {
            $0 === hosted || $0.isDescendant(of: hosted)
        } ?? false
        if wantsFocus && !holdsFocus {
            window.makeFirstResponder(hosted)
        } else if !wantsFocus && holdsFocus {
            window.makeFirstResponder(nil)
        }
    }

    // MARK: Clic para dar foco al panel

    private func installMouseMonitor() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            // Los monitores locales se ejecutan en el hilo principal.
            guard let self else { return event }
            self.handleMouseDown(event)
            return event
        }
    }

    private func removeMouseMonitor() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        mouseMonitor = nil
    }

    private func handleMouseDown(_ event: NSEvent) {
        guard !isHidden, let window, event.window === window else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onFocusRequest?()
        }
    }
}
