import AppKit
import SwiftTerm
import TallerCore

/// Una terminal (PTY + vista SwiftTerm) para una sesión. La app la mantiene viva
/// mientras está oculta: la vista no se recrea, solo se cuelga y descuelga.
@MainActor
final class TerminalSession: LocalProcessTerminalViewDelegate {
    let record: SessionRecord
    let command: String
    let extraEnv: [String: String]
    let view: LocalProcessTerminalView

    /// Se dispara en el hilo principal cuando termina el proceso de la shell.
    var onProcessExit: (() -> Void)?
    /// Se dispara cuando el usuario envía datos desde el teclado.
    var onKeypress: (() -> Void)? {
        didSet { terminalView.onKeypress = onKeypress }
    }

    private let terminalView: TallerTerminalView
    private var started = false

    static let backgroundColor = NSColor(srgbRed: 0x0E / 255, green: 0x0F / 255, blue: 0x11 / 255, alpha: 1)
    static let foregroundColor = NSColor(srgbRed: 0xCF / 255, green: 0xD2 / 255, blue: 0xD6 / 255, alpha: 1)
    static let fontSize: CGFloat = 13.5

    init(record: SessionRecord, command: String, extraEnv: [String: String]) {
        self.record = record
        self.command = command
        self.extraEnv = extraEnv
        let terminalView = TallerTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        self.terminalView = terminalView
        self.view = terminalView

        terminalView.optionAsMetaKey = true
        terminalView.font = NSFont(name: "JetBrains Mono", size: Self.fontSize)
            ?? NSFont.monospacedSystemFont(ofSize: Self.fontSize, weight: .regular)
        terminalView.nativeBackgroundColor = Self.backgroundColor
        terminalView.nativeForegroundColor = Self.foregroundColor
        terminalView.processDelegate = self
    }

    /// Lanza `$SHELL -l -i -c <command>` en la carpeta del repo.
    func start() {
        guard !started else { return }
        started = true
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        terminalView.startProcess(
            executable: shell,
            args: ["-l", "-i", "-c", command],
            environment: environment(),
            currentDirectory: record.path
        )
    }

    func terminate() {
        terminalView.terminate()
    }

    private func environment() -> [String] {
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TALLER_SESSION_ID"] = record.id.uuidString
        env.merge(extraEnv) { _, new in new }
        return env.map { "\($0.key)=\($0.value)" }
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        onProcessExit?()
    }
}

/// Subclase con los ajustes de Taller: ⇧↵, arrastrar ficheros y enlaces.
///
/// `TerminalView.keyDown(with:)` es `public` (no `open`) en SwiftTerm 1.99.5, así que no
/// se puede sobrescribir desde fuera del módulo, y `LocalProcessTerminalView` manda la
/// entrada del teclado al PTY sin pasar por `send(source:data:)`. Por eso ⇧↵ y
/// `onKeypress` se resuelven con un monitor local de eventos `keyDown` que solo actúa
/// cuando esta vista es el first responder de su ventana.
final class TallerTerminalView: LocalProcessTerminalView {
    var onKeypress: (() -> Void)?
    private var keyMonitor: Any?

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    // MARK: Teclado

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installKeyMonitor()
        } else {
            removeKeyMonitor()
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Los monitores locales se ejecutan en el hilo principal.
            guard let self else { return event }
            return self.handleKeyDown(event)
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    private var isKeyTarget: Bool {
        guard let window, window.isKeyWindow,
              let responder = window.firstResponder as? NSView else { return false }
        return responder === self || responder.isDescendant(of: self)
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard event.window === window, isKeyTarget else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isReturn = event.keyCode == 36 || event.keyCode == 76 // Return, Enter del teclado numérico
        if isReturn && flags == .shift {
            onKeypress?()
            send(txt: "\u{1b}\r")
            return nil
        }
        // ⌘ solo cuenta como entrada de teclado si pega (⌘V); el resto son atajos.
        if !flags.contains(.command) || event.charactersIgnoringModifiers?.lowercased() == "v" {
            onKeypress?()
        }
        return event
    }

    // MARK: Arrastrar ficheros

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        send(txt: urls.map { Self.shellQuote($0.path) }.joined(separator: " ") + " ")
        return true
    }

    private func fileURLs(from info: any NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    /// Comillas simples POSIX: `'` pasa a `'\''`.
    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    // MARK: Enlaces

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if let url = URL(string: request.link),
           let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            NSWorkspace.shared.open(url)
        } else {
            // Rutas y otros esquemas: la política de SwiftTerm comprueba y abre con NSWorkspace.
            request.openDefault()
        }
    }
}
