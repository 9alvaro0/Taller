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
    private var exitNotified = false
    /// Id de la sesión POSIX de la shell (= su pid), guardado al arrancar. SwiftTerm pone
    /// `shellPid` a 0 al recoger la shell, pero sus hijos (grupos en segundo plano, servidores
    /// MCP…) pueden seguir vivos con este sid: hace falta para matarlos tras la salida de la
    /// shell (relanzar, o ⌘W/⌘Q sobre una sesión con la shell ya terminada).
    private var sessionID: pid_t = 0

    static let backgroundColor = NSColor(srgbRed: 0x0E / 255, green: 0x0F / 255, blue: 0x11 / 255, alpha: 1)
    static let foregroundColor = NSColor(srgbRed: 0xCF / 255, green: 0xD2 / 255, blue: 0xD6 / 255, alpha: 1)
    static let fontSize: CGFloat = 13.5

    /// Clave de UserDefaults del ajuste "Usar ⌥ como Meta". Por defecto `false`: con ⌥ como
    /// Meta no se pueden escribir `@ # | \ [ ] { } ~` en un teclado español.
    static let optionAsMetaKey = "optionAsMeta"
    /// Margen tras SIGHUP antes de forzar con SIGKILL.
    static let killGracePeriod: TimeInterval = 2

    static var optionAsMetaEnabled: Bool {
        UserDefaults.standard.object(forKey: optionAsMetaKey) as? Bool ?? false
    }

    /// Aplica el ajuste de ⌥ como Meta a esta terminal (sin reiniciarla).
    func setOptionAsMeta(_ on: Bool) {
        terminalView.optionAsMetaKey = on
    }

    init(record: SessionRecord, command: String, extraEnv: [String: String]) {
        self.record = record
        self.command = command
        self.extraEnv = extraEnv
        let terminalView = TallerTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        self.terminalView = terminalView
        self.view = terminalView

        terminalView.optionAsMetaKey = Self.optionAsMetaEnabled
        terminalView.font = Self.terminalFont()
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
        // `startProcess` hace el `forkpty` y publica `shellPid` de forma síncrona.
        if let pid = terminalView.process?.shellPid, pid > 1 {
            sessionID = pid
        }
    }

    /// Mata la sesión entera, no solo la shell: `SIGHUP` a todos los procesos de la sesión
    /// POSIX de la shell, luego el `terminate()` de SwiftTerm (`SIGTERM` a la shell) y, si a
    /// los 2 s (`killGracePeriod`) queda algo vivo en la sesión, `SIGKILL`. No bloquea: el
    /// remate va en un temporizador. Para cerrar una sesión (⌘W) o relanzarla.
    ///
    /// SwiftTerm lanza la shell con `forkpty`, que hace `setsid`: la shell es líder de su
    /// sesión y todo lo que se lanza en el PTY comparte `sid == shellPid`. El grupo de
    /// procesos de la shell NO lo contiene todo: con `-i` zsh activa el control de trabajos
    /// y Claude Code y sus hijos van en grupos propios, así que se mata por sesión
    /// (`SessionProcesses`). Lo que haga `setsid()` por su cuenta se escapa.
    func terminate() {
        guard let sid = beginTermination() else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.killGracePeriod) {
            if !SessionProcesses.pids(inSession: sid).isEmpty {
                SessionProcesses.signalSession(sid, SIGKILL)
            }
        }
    }

    /// Margen tras SIGHUP al salir de la app (⌘Q), que no puede esperar a `killGracePeriod`.
    static let exitGracePeriod: TimeInterval = 0.5

    /// Variante bloqueante de `terminate()` para salir de la app: el proceso termina antes
    /// de que salte el temporizador de 2 s, así que se manda `SIGHUP` a todas las sesiones
    /// a la vez, se espera hasta `exitGracePeriod` en total (no por sesión) a que se vacíen
    /// y se remata con `SIGKILL` lo que quede, todo antes de volver.
    static func terminateAllAndWait(_ sessions: [TerminalSession]) {
        let sids = sessions.compactMap { $0.beginTermination() }
        SessionProcesses.killSurvivors(inSessions: sids, timeout: exitGracePeriod)
    }

    /// `SIGHUP` a la sesión y `terminate()` de SwiftTerm. Devuelve el id de sesión guardado en
    /// `start()` (válido aunque la shell ya haya salido y `shellPid` sea 0), o `nil` si la
    /// shell no llegó a arrancar. El filtro `getsid == sid` de `SessionProcesses` acota el
    /// riesgo de que el pid se haya reutilizado.
    private func beginTermination() -> pid_t? {
        let sid = sessionID
        if sid > 1 {
            SessionProcesses.signalSession(sid, SIGHUP)
        }
        terminalView.terminate()
        return sid > 1 ? sid : nil
    }

    /// Escribe texto en la terminal como si lo tecleara el usuario.
    func send(text: String) {
        terminalView.send(txt: text)
    }

    private func environment() -> [String] {
        TerminalEnvironment.make(
            base: ProcessInfo.processInfo.environment,
            sessionID: record.id,
            extra: extraEnv,
            locale: .current
        ).map { "\($0.key)=\($0.value)" }
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        notifyExit()
    }

    /// SwiftTerm no envía `processTerminated` tras un fallo de arranque, así que se
    /// trata como una salida para que la sesión no se quede colgada.
    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        notifyExit()
    }

    private func notifyExit() {
        guard !exitNotified else { return }
        exitNotified = true
        onProcessExit?()
    }

    /// JetBrains Mono (nombre PostScript, luego familia) o, si no está, SF Mono.
    private static func terminalFont() -> NSFont {
        if let font = NSFont(name: "JetBrainsMono-Regular", size: fontSize) {
            return font
        }
        if let font = NSFontManager.shared.font(withFamily: "JetBrains Mono", traits: [], weight: 5, size: fontSize) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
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
        // Durante una composición de IME el ↵ lo gestiona el método de entrada.
        if isReturn && flags == .shift && !hasMarkedText() {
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
        // La política de enlaces de SwiftTerm comprueba el destino y lo abre con NSWorkspace.
        request.openDefault()
    }
}
