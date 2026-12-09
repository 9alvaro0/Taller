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

    /// Fondo y texto de la terminal en oscuro y en claro. Son colores fijos (no dinámicos): la
    /// vista los elige al cambiar su apariencia (`TallerTerminalView.applyColors`).
    static let darkBackground = NSColor(hex: 0x0E0F11)
    static let darkForeground = NSColor(hex: 0xCFD2D6)
    static let lightBackground = NSColor(hex: 0xFBFBFC)
    static let lightForeground = NSColor(hex: 0x1C1D20)
    /// Clave de UserDefaults del tamaño de letra de las terminales (⌘+, ⌘−, ⌘0 y Ajustes).
    static let fontSizeKey = "terminalFontSize"
    static let defaultFontSize: CGFloat = 13.5
    static let fontSizeRange: ClosedRange<CGFloat> = 9...28

    static var fontSize: CGFloat {
        let stored = UserDefaults.standard.object(forKey: fontSizeKey) as? Double
        return stored.map { min(max(CGFloat($0), fontSizeRange.lowerBound), fontSizeRange.upperBound) }
            ?? defaultFontSize
    }

    /// Aplica un tamaño de letra nuevo (la terminal se redimensiona y avisa al PTY).
    func setFontSize(_ size: CGFloat) {
        guard terminalView.font.pointSize != size else { return }
        terminalView.font = Self.terminalFont(size: size)
    }

    /// Líneas de historial de las terminales (Ajustes). Ver `TerminalScrollback`.
    static var scrollbackLines: Int {
        TerminalScrollback.resolve(stored: UserDefaults.standard.object(forKey: TerminalScrollback.key) as? Int)
    }

    /// Cambia el tamaño del historial sin reiniciar la terminal. Al reducirlo se pierden las
    /// líneas más antiguas que ya no caben.
    func setScrollback(_ lines: Int) {
        terminalView.changeScrollback(lines)
    }

    // MARK: Buscar (⌘F)

    private static func searchOptions(_ term: String) -> SearchOptions {
        // Distingue mayúsculas solo si el texto buscado tiene alguna, como en los editores.
        SearchOptions(caseSensitive: term != term.lowercased())
    }

    /// Selecciona la coincidencia siguiente (o anterior) y la desplaza a la vista.
    @discardableResult
    func find(_ term: String, backwards: Bool = false) -> Bool {
        guard !term.isEmpty else { clearSearch(); return false }
        let options = Self.searchOptions(term)
        return backwards
            ? terminalView.findPrevious(term, options: options)
            : terminalView.findNext(term, options: options)
    }

    /// Posición de la coincidencia actual y total, para el contador "2 de 14".
    func matchSummary(_ term: String) -> (index: Int, total: Int) {
        guard !term.isEmpty else { return (0, 0) }
        return terminalView.searchMatchSummary(term, options: Self.searchOptions(term))
    }

    func clearSearch() {
        terminalView.clearSearch()
    }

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
        terminalView.applyColors()
        terminalView.changeScrollback(Self.scrollbackLines)
        terminalView.sessionDirectory = record.path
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
            shellIdentity = SessionProcesses.identity(of: pid)
        }
    }

    /// La shell tal como arrancó (pid y hora de arranque). Si más tarde otro proceso hereda su
    /// pid y es líder de su propia sesión, `sessionID` ya no es nuestro y no se toca.
    private var shellIdentity: SessionProcesses.Identity?

    /// Mata la sesión entera, no solo la shell: `SIGHUP` a todos los procesos de la sesión
    /// POSIX de la shell, luego el `terminate()` de SwiftTerm (`SIGTERM` a la shell) y, si a
    /// los 2 s (`killGracePeriod`) queda algo vivo en la sesión, `SIGKILL`. No bloquea: el
    /// remate va en un temporizador. Para cerrar una sesión (⌘W) o relanzarla.
    ///
    /// SwiftTerm lanza la shell con `forkpty`, que hace `setsid`: la shell es líder de su
    /// sesión y todo lo que se lanza en el PTY comparte `sid == shellPid`. El grupo de
    /// procesos de la shell NO lo contiene todo: con `-i` zsh activa el control de trabajos
    /// y Claude Code y sus hijos van en grupos propios, así que se mata por sesión
    /// (`SessionProcesses`). Lo que haga `setsid()` por su cuenta sale de la sesión: se recoge
    /// antes de matarla siguiendo los `ppid` (`escapedDescendants`) y recibe las mismas señales.
    func terminate() {
        guard let (sid, escaped) = beginTermination() else { return }
        let leader = shellIdentity
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.killGracePeriod) {
            if leader.map({ SessionProcesses.sessionIsStillOurs(sid, leader: $0) }) ?? true,
               !SessionProcesses.pids(inSession: sid).isEmpty {
                SessionProcesses.signalSession(sid, SIGKILL)
            }
            SessionProcesses.signal(escaped, SIGKILL)
        }
    }

    /// Margen tras SIGHUP al salir de la app (⌘Q), que no puede esperar a `killGracePeriod`.
    static let exitGracePeriod: TimeInterval = 0.5

    /// Variante bloqueante de `terminate()` para salir de la app: el proceso termina antes
    /// de que salte el temporizador de 2 s, así que se manda `SIGHUP` a todas las sesiones
    /// a la vez, se espera hasta `exitGracePeriod` en total (no por sesión) a que se vacíen
    /// y se remata con `SIGKILL` lo que quede, todo antes de volver.
    static func terminateAllAndWait(_ sessions: [TerminalSession]) {
        let targets = sessions.compactMap { $0.beginTermination() }
        SessionProcesses.killSurvivors(
            inSessions: targets.map(\.sid), escaped: targets.flatMap(\.escaped), timeout: exitGracePeriod
        )
    }

    /// `SIGHUP` a la sesión (y a lo que se escapó de ella con `setsid()`) y `terminate()` de
    /// SwiftTerm. Devuelve el id de sesión guardado en `start()` (válido aunque la shell ya haya
    /// salido y `shellPid` sea 0) y los escapados, o `nil` si la shell no llegó a arrancar o si
    /// su pid lo tiene ya otro proceso (sesión ajena: no se envía nada). La hora de arranque de
    /// la shell y la de los escapados evitan actuar sobre pids reutilizados.
    private func beginTermination() -> (sid: pid_t, escaped: [SessionProcesses.Identity])? {
        var sid = sessionID
        if sid > 1, let leader = shellIdentity, !SessionProcesses.sessionIsStillOurs(sid, leader: leader) {
            AppLog.error("El pid \(sid) de la shell ya es de otro proceso: no se envían señales", category: "Terminal")
            sessionID = 0
            sid = 0
        }
        var escaped: [SessionProcesses.Identity] = []
        if sid > 1 {
            // Antes de la señal: al morir su padre, launchd los adopta y dejan de colgar de la sesión.
            escaped = SessionProcesses.escapedDescendants(ofSession: sid)
            SessionProcesses.signalSession(sid, SIGHUP)
            SessionProcesses.signal(escaped, SIGHUP)
        }
        terminalView.terminate()
        return sid > 1 ? (sid, escaped) : nil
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
            locale: .current,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            bundleIdentifier: Bundle.main.bundleIdentifier
        ).map { "\($0.key)=\($0.value)" }
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    /// La shell dice en qué carpeta está (OSC 7): las rutas relativas de su salida cuelgan de ahí.
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        terminalView.shellDirectoryReported(directory)
    }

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
    private static func terminalFont(size: CGFloat = fontSize) -> NSFont {
        if let font = NSFont(name: "JetBrainsMono-Regular", size: size) {
            return font
        }
        if let font = NSFontManager.shared.font(withFamily: "JetBrains Mono", traits: [], weight: 5, size: size) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

/// Subclase con los ajustes de Taller: ⇧↵, arrastrar ficheros y enlaces (⌘clic).
///
/// `TerminalView.keyDown(with:)` es `public` (no `open`) en SwiftTerm 1.99.5, así que no
/// se puede sobrescribir desde fuera del módulo, y `LocalProcessTerminalView` manda la
/// entrada del teclado al PTY sin pasar por `send(source:data:)`. Por eso ⇧↵ y
/// `onKeypress` se resuelven con un monitor local de eventos `keyDown`.
///
/// El monitor es uno solo para toda la app (`TerminalKeyMonitor`), no uno por terminal: las
/// terminales ocultas siguen colgadas de la ventana, así que con un monitor por vista cada
/// tecla recorría todas las terminales abiertas. El monitor busca la terminal que tiene el
/// teclado (el first responder de la ventana del evento) y le pasa el evento a su
/// `handleKeyDown`; si ninguna lo tiene, el evento sigue intacto.
final class TallerTerminalView: LocalProcessTerminalView {
    var onKeypress: (() -> Void)?

    /// Ficheros e imágenes (ver "Arrastrar y pegar").
    private static let draggedTypes: [NSPasteboard.PasteboardType] =
        [.fileURL] + NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes(Self.draggedTypes)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes(Self.draggedTypes)
    }

    // MARK: Apariencia

    private var appliedDark: Bool?

    /// Fondo y texto según la apariencia efectiva de la vista (la de la ventana, que fija el
    /// ajuste Apariencia). Solo toca SwiftTerm si cambia.
    func applyColors() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        guard dark != appliedDark else { return }
        appliedDark = dark
        nativeBackgroundColor = dark ? TerminalSession.darkBackground : TerminalSession.lightBackground
        nativeForegroundColor = dark ? TerminalSession.darkForeground : TerminalSession.lightForeground
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    // MARK: Teclado

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            TerminalKeyMonitor.installIfNeeded()
        }
    }

    /// Lo llama `TerminalKeyMonitor` cuando esta vista (o una subvista suya) es el first
    /// responder de la ventana activa. La decisión es de `TerminalKeyInput` (TallerCore).
    fileprivate func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let decision = TerminalKeyInput.decide(
            keyCode: event.keyCode,
            modifiers: TerminalKeyInput.Modifiers(rawValue: flags.rawValue),
            hasMarkedText: hasMarkedText(),
            charactersIgnoringModifiers: event.charactersIgnoringModifiers
        )
        switch decision {
        case .sendShiftReturn:
            onKeypress?()
            send(txt: TerminalKeyInput.shiftReturnSequence)
            return nil
        case .passThrough(let notifiesKeypress):
            if notifiesKeypress {
                onKeypress?()
            }
            return event
        }
    }

    // MARK: Arrastrar y pegar ficheros e imágenes

    /// Al arrastrar o pegar ficheros (también los copiados en Finder con ⌘C) se pega su ruta.
    /// Una imagen que no es un fichero (la miniatura de una captura, una imagen de un
    /// navegador o copiada) se guarda en PNG (`PastedImages`) y se pega la ruta de esa copia:
    /// Claude Code la adjunta como imagen.
    private enum PasteContent {
        case files([URL])
        case image(NSImage)
    }

    /// Si el arrastre en curso trae algo que pegar. Se decide al entrar y sin leer la imagen
    /// (eso obligaría a la app de origen a entregarla en cada movimiento del ratón).
    private var dragAccepted = false

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let pasteboard = sender.draggingPasteboard
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        dragAccepted = pasteboard.canReadObject(forClasses: [NSURL.self], options: options)
            || NSImage.canInit(with: pasteboard)
        return dragAccepted ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dragAccepted ? .copy : []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let content = content(of: sender.draggingPasteboard, preferText: false) else { return false }
        return insert(content)
    }

    /// ⌘V: ficheros e imágenes como al arrastrar; el texto, como siempre.
    override func paste(_ sender: Any) {
        if let content = content(of: .general, preferText: true), insert(content) { return }
        super.paste(sender)
    }

    /// Qué pegar de `pasteboard`, o `nil` si no hay ficheros ni imagen. Con `preferText` (⌘V)
    /// una imagen que viene con texto (p. ej. copiada de una página junto a su texto) se deja
    /// al pegado normal de texto.
    private func content(of pasteboard: NSPasteboard, preferText: Bool) -> PasteContent? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            return .files(urls)
        }
        if preferText, pasteboard.string(forType: .string) != nil { return nil }
        guard NSImage.canInit(with: pasteboard),
              let image = pasteboard.readObjects(forClasses: [NSImage.self])?.first as? NSImage else { return nil }
        return .image(image)
    }

    private func insert(_ content: PasteContent) -> Bool {
        let paths: [String]
        switch content {
        case .files(let urls):
            paths = urls.map(\.path)
        case .image(let image):
            guard let png = Self.pngData(image) else {
                AppLog.error("No se ha podido convertir la imagen pegada a PNG", category: "Terminal")
                return false
            }
            do {
                paths = [try PastedImages.standard.save(png: png).path]
            } catch {
                AppLog.error("No se ha podido guardar la imagen pegada: \(error.localizedDescription)", category: "Terminal")
                return false
            }
        }
        let text = PastedImages.pasteText(paths: paths)
        // Como un pegado (bracketed paste si el programa lo pidió, como Claude Code), no como
        // lo que se teclea: así Claude Code reconoce la ruta de una imagen y la adjunta.
        pasteText(text)
        return true
    }

    private static func pngData(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    // MARK: Enlaces (⌘clic)

    /// Carpeta de la sesión (la del worktree, si lo es): de ella cuelgan las rutas relativas que
    /// salen por la terminal. SwiftTerm, sin esto, las busca en la carpeta de trabajo de la app.
    var sessionDirectory: String?

    /// Lo último que dijo la shell de su carpeta (OSC 7). zsh no lo dice con `TERM_PROGRAM=Taller`
    /// salvo que el usuario lo configure; fish y algunos prompts sí.
    private var shellDirectory: TerminalLink.ShellDirectory = .unknown

    func shellDirectoryReported(_ value: String?) {
        var buffer = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        let hostName = gethostname(&buffer, buffer.count - 1) == 0 ? String(cString: buffer) : ""
        let directory = TerminalLink.shellDirectory(reported: value, hostName: hostName)
        guard directory != shellDirectory else { return }
        shellDirectory = directory
        invalidateLocalLinkResolution()
    }

    /// El fichero o carpeta que nombra `link`, si existe: se busca en la carpeta que dijo la shell
    /// y luego en la de la sesión. `nil` si no existe o la shell está en otra máquina.
    private func localFile(for link: String) -> TerminalLink.Resolved? {
        var bases: [String] = []
        switch shellDirectory {
        case .remote: return nil
        case .local(let directory): bases.append(directory)
        case .unknown: break
        }
        if let sessionDirectory, !bases.contains(sessionDirectory) {
            bases.append(sessionDirectory)
        }
        return TerminalLink.resolve(link, baseDirectories: bases, homeDirectory: NSHomeDirectory()) {
            FileManager.default.fileExists(atPath: $0)
        }
    }

    /// SwiftTerm pregunta aquí por cada ruta que detecta (al pasar el ratón con ⌘ y al hacer
    /// clic): solo las que existen son enlaces. El resto de su política (no abrir ejecutables,
    /// `.app`, `.command`…) se sigue aplicando a lo que se devuelve.
    override func resolveLocalLink(_ link: String, shellDirectory: URL?) -> TerminalLocalLinkResolution {
        guard let file = localFile(for: link) else { return .blocked }
        return .file(URL(fileURLWithPath: file.path))
    }

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        // Las URL, los enlaces OSC 8 y lo que venga de otra máquina van por la política de
        // SwiftTerm, que comprueba el destino y lo abre con NSWorkspace.
        guard !request.isExplicit, TerminalLink.isLocalPath(request.link), shellDirectory != .remote else {
            request.openDefault()
            return
        }
        // Una ruta que no existe no es un enlace: el clic no hace nada.
        guard let file = localFile(for: request.link) else { return }
        TerminalFileOpener.open(file)
    }
}

/// El único monitor local de `keyDown` de la app para las terminales. Se instala una vez,
/// cuando la primera terminal entra en una ventana, y dura lo que la app.
///
/// No guarda ninguna terminal: en cada evento parte del first responder de la ventana del
/// evento y sube por las supervistas hasta dar con una `TallerTerminalView`. Así una terminal
/// cerrada no queda retenida y las ocultas no cuestan nada por tecla.
@MainActor
private enum TerminalKeyMonitor {
    private static var monitor: Any?

    static func installIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Los monitores locales se ejecutan en el hilo principal.
            guard let terminal = keyTarget(of: event) else { return event }
            return terminal.handleKeyDown(event)
        }
    }

    /// La terminal que tiene el teclado para este evento: el first responder de su ventana
    /// (que debe ser la activa) es una `TallerTerminalView` o una subvista de una. `nil` si
    /// el teclado lo tiene otra cosa (⌘K, ⌘F, Ajustes…).
    private static func keyTarget(of event: NSEvent) -> TallerTerminalView? {
        guard let window = event.window, window.isKeyWindow else { return nil }
        var view = window.firstResponder as? NSView
        while let current = view {
            if let terminal = current as? TallerTerminalView {
                return terminal
            }
            view = current.superview
        }
        return nil
    }
}
