import AppKit
import Foundation
import Observation
import TallerCore

/// Estado global de la app: sesiones, selección, pantalla dividida y conexión con los hooks.
@Observable @MainActor
final class AppModel {
    private(set) var sessions: [SessionModel] = []
    /// Sesión del panel principal. Se cambia solo con `select(_:)`.
    private(set) var selectedID: UUID?
    private(set) var isSplit = false
    private(set) var secondaryID: UUID?
    /// `false` si el canal local de hooks no se pudo abrir o se cerró: sin estado en vivo.
    private(set) var liveStatusAvailable = true
    /// Motivo técnico cuando `liveStatusAvailable` es `false`.
    private(set) var liveStatusIssue: String?

    /// Sesiones en "esperando tu respuesta", en el orden de la lista.
    var attention: [SessionModel] { SessionLayout.partition(sessions) { $0.status }.attention }
    /// El resto de sesiones, en el orden de la lista.
    var others: [SessionModel] { SessionLayout.partition(sessions) { $0.status }.others }

    var selected: SessionModel? { selectedID.flatMap(session) }
    var secondary: SessionModel? { isSplit ? secondaryID.flatMap(session) : nil }

    func session(_ id: UUID) -> SessionModel? { sessions.first { $0.id == id } }

    // MARK: Configuración

    static let gitRefreshInterval: Duration = .seconds(10)

    @ObservationIgnored private var registry: SessionRegistry
    @ObservationIgnored private let supportURL: URL
    private var sessionsURL: URL { supportURL.appendingPathComponent("sessions.json") }
    private var settingsURL: URL { supportURL.appendingPathComponent("claude-settings.json") }
    private var socketURL: URL { supportURL.appendingPathComponent("taller.sock") }
    @ObservationIgnored private var hookServer: HookServer?
    @ObservationIgnored private var loops: [Task<Void, Never>] = []
    @ObservationIgnored private var defaultsObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var optionAsMeta = TerminalSession.optionAsMetaEnabled
    @ObservationIgnored private var fontSize = TerminalSession.fontSize

    static let resumeKey = "resumeOnReopen"
    @ObservationIgnored private let notifier = Notifier()


    init(supportURL: URL = AppModel.defaultSupportURL()) {
        self.supportURL = supportURL
        do {
            try FileManager.default.createDirectory(
                at: supportURL, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            // Si ya existía, createDirectory no toca sus permisos.
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: supportURL.path)
        } catch {
            AppLog.error("No se pudo crear Application Support: \(error.localizedDescription)", category: "AppModel")
        }

        let hookPath = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/taller-hook").path
        do {
            try ClaudeSettings.writeSessionSettings(hookPath: hookPath, to: supportURL.appendingPathComponent("claude-settings.json"))
        } catch {
            AppLog.error("No se pudo escribir claude-settings.json: \(error.localizedDescription)", category: "AppModel")
        }

        registry = SessionRegistry.load(from: supportURL.appendingPathComponent("sessions.json"))
        let resume = UserDefaults.standard.object(forKey: AppModel.resumeKey) as? Bool ?? true
        sessions = registry.records.map { SessionModel(record: $0, launchMode: resume ? .restore : .fresh) }
        sharedAtLoad = ProjectFolders.sharedFolderIDs(registry.records)
        refreshNames()
        notifier.onOpenSession = { [weak self] id in
            AppDelegate.showMainWindow()
            self?.select(id)
        }

        startHookServer()
        startLoops()
        observeSettings()
        Theme.applyAppearance()

        if let first = sessions.first {
            select(first.id)
        }
        if registry.isSplit {
            setSplit(true)
        }
    }

    nonisolated static func defaultSupportURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Taller", isDirectory: true)
    }

    // MARK: Acciones

    /// Abre una sesión nueva en la carpeta, aunque ya haya otra en ella, y la apunta en recientes.
    /// `remember == false` (worktrees) no la apunta en recientes. Devuelve el id de la sesión.
    @discardableResult
    func openFolder(_ url: URL, remember: Bool = true) -> UUID {
        let record = registry.addNew(path: url.path)
        sessions.append(SessionModel(record: record, launchMode: .fresh))
        refreshNames()
        if remember {
            // Sin duplicar la misma carpeta escrita de otra forma (symlinks, barra final).
            let target = ProjectFolders.folderKey(record.path)
            recentPaths = ProjectFolders.addingRecent(
                record.path, to: recentPaths.filter { ProjectFolders.folderKey($0) != target })
            UserDefaults.standard.set(recentPaths, forKey: ProjectFolders.recentsKey)
        }
        save()
        select(record.id)
        return record.id
    }

    /// Últimas carpetas abiertas (más reciente primero), aunque se cerrara su sesión.
    private(set) var recentPaths: [String] =
        UserDefaults.standard.stringArray(forKey: ProjectFolders.recentsKey) ?? []

    /// Sesiones abiertas de esa carpeta.
    func sessionCount(atPath path: String) -> Int {
        registry.records(atPath: path).count
    }

    /// Primera sesión abierta de esa carpeta (para crear un worktree desde ella).
    func firstSession(atPath path: String) -> UUID? {
        registry.records(atPath: path).first?.id
    }

    /// Recalcula `· N` en los nombres tras crear, cerrar o mover sesiones.
    private func refreshNames() {
        let names = ProjectFolders.displayNames(registry.records)
        for s in sessions {
            if let name = names[s.id], s.displayName != name { s.displayName = name }
        }
    }

    /// Sesiones que al cargar `sessions.json` compartían carpeta con otra. Se fija al arrancar:
    /// las ocultas se lanzan tarde, y cerrar una hermana antes no debe darle a esta `--continue`
    /// (retomaría la conversación de la cerrada).
    @ObservationIgnored private var sharedAtLoad: Set<UUID> = []

    /// Sin id guardado, `--continue` solo si ninguna otra sesión comparte (ni compartía al
    /// arrancar) la carpeta.
    private func allowsContinue(_ record: SessionRecord) -> Bool {
        !sharedAtLoad.contains(record.id) && registry.records(atPath: record.path).count <= 1
    }

    func select(_ id: UUID) {
        guard session(id) != nil else { return }
        let previous = selectedID
        selectedID = id
        if isSplit {
            secondaryID = SessionLayout.secondaryAfterSelecting(
                id, previousSelected: previous, currentSecondary: secondaryID,
                order: order, waiting: waitingIDs
            )
            if secondaryID == nil { setSplit(false) }
        }
        launchVisible()
        refreshGit(id)
    }

    /// Abre o cierra la pantalla dividida. Al abrir, la secundaria es la primera sesión
    /// en espera distinta de la seleccionada o, si no hay, la siguiente en orden.
    func toggleSplit() {
        setSplit(!isSplit)
    }

    /// `true` si cerrar la sesión requiere confirmación (está trabajando). La interfaz
    /// muestra la alerta y, si el usuario acepta, llama a `close(_:)`.
    func requestClose(_ id: UUID) -> Bool {
        guard let s = session(id) else { return false }
        return SessionLayout.closeNeedsConfirmation(s.status)
    }

    /// Termina la terminal, quita la sesión y persiste. No pide confirmación: ver `requestClose(_:)`.
    func close(_ id: UUID) {
        guard let s = session(id) else { return }
        let previousOrder = order
        s.terminal?.onProcessExit = nil
        s.terminal?.onKeypress = nil
        s.terminal?.terminate()
        s.auxTerminal?.onProcessExit = nil
        s.auxTerminal?.terminate()
        sessions.removeAll { $0.id == id }
        registry.remove(id: id)
        refreshNames()

        selectedID = SessionLayout.selectionAfterRemoving(id, from: previousOrder, selected: selectedID)
        if isSplit {
            if secondaryID == id || secondaryID == selectedID {
                secondaryID = SessionLayout.secondary(order: order, selected: selectedID, waiting: waitingIDs)
            }
            if secondaryID == nil { isSplit = false; registry.isSplit = false }
        }
        save()
        launchVisible()
        if let selectedID { refreshGit(selectedID) }
        updateDockBadge()
    }

    /// Reordena la lista (y con ella los atajos ⌘1…⌘9).
    func move(fromOffsets: IndexSet, toOffset: Int) {
        registry.move(fromOffsets: fromOffsets, toOffset: toOffset)
        let byID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        sessions = registry.records.compactMap { byID[$0.id] }
        refreshNames()
        save()
    }

    /// Arrastrar en la barra lateral: `moving` ocupa el sitio de `target` en la lista completa.
    func move(_ moving: UUID, onto target: UUID) {
        guard let m = SessionLayout.moveOffsets(moving: moving, onto: target, order: order) else { return }
        move(fromOffsets: m.fromOffsets, toOffset: m.toOffset)
    }

    /// Argumentos extra de `claude` para el repo de la sesión.
    func claudeArguments(for id: UUID) -> String? {
        registry.records.first { $0.id == id }?.claudeArguments
    }

    /// Guarda los argumentos extra. Se usan la próxima vez que se lance Claude Code en la sesión
    /// (al reabrirla, con "Abrir Claude Code" o al volver a abrir Taller); no reinicia nada.
    func setClaudeArguments(_ raw: String, for id: UUID) {
        guard SessionRecord.argumentsProblem(raw) == nil else { return }
        let clean = SessionRecord.cleanArguments(raw)
        guard registry.records.first(where: { $0.id == id })?.claudeArguments != clean else { return }
        registry.update(id: id) { $0.claudeArguments = clean }
        save()
    }

    /// ⌘⇧A: la siguiente sesión que espera respuesta tras `current`, dando la vuelta.
    func nextWaiting(after current: UUID?) -> UUID? {
        SessionLayout.nextWaiting(after: current, order: order, waiting: waitingIDs)
    }

    /// Título de la acción de dividir; `nil` si no hay con qué dividir.
    var splitActionTitle: String? {
        SessionText.splitActionTitle(isSplit: isSplit, sessionCount: sessions.count)
    }

    func shortcutNumber(for id: UUID) -> Int? { registry.shortcutNumber(for: id) }

    /// Lanza la terminal de la sesión si aún no está lanzada. Si la carpeta ya no existe no
    /// lanza nada ni toca el registro: marca `folderMissing` y la interfaz lo explica.
    func launchIfNeeded(_ id: UUID) {
        guard let s = session(id), s.terminal == nil,
              let record = registry.records.first(where: { $0.id == id }) else { return }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: record.path, isDirectory: &isDirectory)
        s.folderMissing = !(exists && isDirectory.boolValue)
        guard !s.folderMissing else { return }
        let command = LaunchCommand.make(record: record, mode: s.launchMode, settingsPath: settingsURL.path,
                                         allowContinue: allowsContinue(record))
        let terminal = TerminalSession(
            record: record,
            command: command,
            extraEnv: ["TALLER_SOCKET": socketURL.path]
        )
        terminal.onKeypress = { [weak self, weak s] in
            guard let s else { return }
            self?.setStatus(s, s.status.keypress(now: Date()))
        }
        terminal.onProcessExit = { [weak self] in
            self?.claudeExited(id)
        }
        s.terminal = terminal
        // A propósito sin `setStatus`: es un reinicio por lanzamiento, no un evento, y no avisa.
        s.waitingSince = nil
        s.status = SessionLayout.statusAfterLaunch(
            launchesClaude: LaunchCommand.launchesClaude(record: record, mode: s.launchMode),
            now: Date()
        )
        terminal.start()
    }

    /// Vuelve a abrir una sesión cuya shell ha terminado, en modo `.restore`. Crea una
    /// `TerminalSession` nueva: el PTY anterior ya no existe.
    func relaunch(_ id: UUID) {
        guard let s = session(id), s.shellExited else { return }
        if let old = s.terminal {
            old.onProcessExit = nil
            old.onKeypress = nil
            old.terminate()
        }
        s.terminal = nil
        s.shellExited = false
        s.launchMode = .restore
        // Al terminar la shell se marcó `claudeWasRunning = false`; para que `.restore`
        // retome la conversación (`--resume <id>` o `--continue`) y no abra solo la shell.
        setClaudeWasRunning(true, id: id)
        launchIfNeeded(id)
    }

    /// Claude Code se ha cerrado pero la shell sigue viva: escribe en ella la orden que
    /// retoma la conversación con `--settings`, para volver a tener estado en vivo.
    func openClaude(_ id: UUID) {
        guard let s = session(id), s.status == .claudeExited, !s.shellExited,
              let terminal = s.terminal,
              let record = registry.records.first(where: { $0.id == id }) else { return }
        // Ctrl-U borra lo que hubiera a medio escribir en la línea antes de la orden.
        terminal.send(text: "\u{15}" + LaunchCommand.claudeOnly(record: record, settingsPath: settingsURL.path,
                                                                   allowContinue: allowsContinue(record)) + "\r")
    }

    // MARK: Shell auxiliar (⌘J)

    /// Muestra u oculta la shell auxiliar de la sesión. La primera vez la lanza; al ocultarla
    /// sigue viva (con su scrollback) hasta que se cierre la sesión o se salga de ella.
    func toggleAuxShell(_ id: UUID) {
        guard let s = session(id), !s.folderMissing,
              let record = registry.records.first(where: { $0.id == id }) else { return }
        if s.auxVisible {
            s.auxVisible = false
            s.auxFocused = false
            return
        }
        if s.auxTerminal == nil {
            // Sin TALLER_SOCKET ni --settings: lo que se lance aquí no cambia el estado de la sesión.
            let terminal = TerminalSession(record: record, command: "exec \"${SHELL:-/bin/zsh}\" -l -i", extraEnv: [:])
            terminal.onProcessExit = { [weak s] in
                guard let s else { return }
                s.auxTerminal?.onProcessExit = nil
                s.auxTerminal = nil
                s.auxVisible = false
                s.auxFocused = false
            }
            s.auxTerminal = terminal
            terminal.start()
        }
        s.auxVisible = true
        s.auxFocused = true
    }

    /// Clic en una de las dos terminales del panel: a cuál va el teclado.
    func setAuxFocused(_ focused: Bool, id: UUID) {
        guard let s = session(id) else { return }
        let value = focused && s.auxVisible
        if s.auxFocused != value { s.auxFocused = value }
    }

    // MARK: Prompts rápidos

    /// Escribe el prompt en Claude Code y pulsa ↵. Solo con Claude Code abierto en la terminal.
    func sendPrompt(_ text: String, to id: UUID) {
        guard let s = session(id), canSendPrompt(to: s), let terminal = s.terminal else { return }
        terminal.send(text: QuickPrompts.keystrokes(for: text))
        setAuxFocused(false, id: id)
    }

    func canSendPrompt(to s: SessionModel) -> Bool {
        guard s.terminal != nil, !s.shellExited, !s.folderMissing else { return false }
        switch s.status {
        case .notStarted, .claudeExited: return false
        default: return true
        }
    }

    // MARK: Worktrees

    /// Crea un worktree del repo de la sesión y abre una sesión en él. Devuelve el error de git
    /// para mostrarlo, o `nil` si fue bien.
    func createWorktree(from id: UUID, branch: String) async -> String? {
        guard let s = session(id) else { return "La sesión ya no existe." }
        switch await GitWorktree.create(repoPath: s.record.path, branch: branch) {
        case .success(let path):
            let newID = openFolder(URL(fileURLWithPath: path, isDirectory: true), remember: false)
            // Los mismos argumentos de Claude Code que el repo de origen.
            if let args = claudeArguments(for: id) {
                setClaudeArguments(args, for: newID)
            }
            return nil
        case .failure(let failure):
            AppLog.error("No se pudo crear el worktree: \(failure.message)", category: "AppModel")
            return failure.message
        }
    }

    /// Cierra la sesión y quita su worktree (git se niega si hay cambios sin commitear: entonces
    /// la sesión se queda abierta y se devuelve el motivo).
    func removeWorktree(_ id: UUID) async -> String? {
        guard let s = session(id), s.git?.isLinkedWorktree == true else { return "No es un worktree." }
        let path = s.record.path
        // Primero comprobar que git lo permite sin cerrar nada: `worktree remove` sin --force
        // falla con cambios sin commitear. Se cierran antes los procesos que lo usan.
        if let git = s.git, git.files > 0 {
            return "El worktree tiene cambios sin commitear. Haz commit o descártalos antes de eliminarlo."
        }
        close(id)
        switch await GitWorktree.remove(path: path) {
        case .success:
            return nil
        case .failure(let failure):
            AppLog.error("No se pudo quitar el worktree: \(failure.message)", category: "AppModel")
            return failure.message + "\nLa sesión se ha cerrado; la carpeta sigue en \(path)."
        }
    }

    /// Alguna sesión está trabajando o esperando respuesta.
    var hasActiveSessions: Bool {
        sessions.contains { s in
            switch s.status {
            case .working, .waiting: true
            default: false
            }
        }
    }

    /// Al salir de la app: termina todas las terminales sin tocar `claudeWasRunning` (para
    /// que la próxima apertura retome lo que estaba abierto) y guarda el registro.
    ///
    /// `HookServer.stop()` puede bloquear y no debe ir en el hilo principal; al salir no se
    /// llama: el proceso termina igualmente y el siguiente arranque borra el socket viejo.
    func prepareForTermination() {
        loops.forEach { $0.cancel() }
        loops = []
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
            self.defaultsObserver = nil
        }
        let terminals = sessions.compactMap(\.terminal) + sessions.compactMap(\.auxTerminal)
        for terminal in terminals {
            terminal.onProcessExit = nil
            terminal.onKeypress = nil
        }
        // Bloquea como mucho `TerminalSession.exitGracePeriod`: la app sale enseguida y el
        // remate asíncrono de `terminate()` no llegaría a ejecutarse.
        TerminalSession.terminateAllAndWait(terminals)
        save()
    }

    // MARK: Hooks

    private func startHookServer() {
        do {
            let server = try HookServer(socketPath: socketURL.path) { [weak self] reason in
                // Llega desde el hilo del bucle de accept.
                Task { @MainActor in self?.liveStatusLost(reason) }
            }
            hookServer = server
            let stream = server.envelopes
            loops.append(Task { [weak self] in
                for await envelope in stream {
                    guard let self else { return }
                    self.handle(envelope)
                }
            })
        } catch {
            // Sin servidor la app sigue funcionando, sin estado en vivo.
            liveStatusLost("No se pudo arrancar HookServer: \(String(describing: error))")
        }
    }

    private func liveStatusLost(_ reason: String) {
        AppLog.error("Sin estado en vivo: \(reason)", category: "AppModel")
        liveStatusAvailable = false
        liveStatusIssue = reason
    }

    private func handle(_ envelope: HookEnvelope) {
        // Siempre por TALLER_SESSION_ID, nunca por el session_id de Claude Code.
        guard let s = session(envelope.tallerSessionID),
              let event = HookEvent.parse(event: envelope.event, payload: envelope.payload) else { return }
        let id = s.id
        setStatus(s, s.status.reduce(event, now: Date()))
        if let path = TranscriptUsageReader.transcriptPath(fromHookPayload: envelope.payload),
           s.usageReader?.path != path {
            // Otra conversación (sesión nueva, `/clear`, `--resume` de otra): se empieza de cero.
            s.usageReader = TranscriptUsageReader(path: path)
            s.tokenUsage = nil
            s.contextTokens = nil
        }

        switch event {
        case .sessionStart(let claudeSessionID):
            registry.update(id: id) { record in
                if let claudeSessionID { record.claudeSessionID = claudeSessionID }
                record.claudeWasRunning = true
            }
            save()
            refreshUsage(id)
        case .processExited:
            setClaudeWasRunning(false, id: id)
        case .postToolUse:
            refreshGit(id)
        case .stop:
            refreshGit(id)
            refreshUsage(id)
        default:
            break
        }
    }

    /// La shell de la terminal ha terminado.
    private func claudeExited(_ id: UUID) {
        guard let s = session(id) else { return }
        s.shellExited = true
        setStatus(s, s.status.reduce(.processExited, now: Date()))
        setClaudeWasRunning(false, id: id)
    }

    private func setClaudeWasRunning(_ value: Bool, id: UUID) {
        guard registry.records.first(where: { $0.id == id })?.claudeWasRunning != value else { return }
        registry.update(id: id) { $0.claudeWasRunning = value }
        save()
    }

    /// Único punto donde cambia el estado por eventos: compara antes y después para avisar.
    private func setStatus(_ s: SessionModel, _ new: SessionStatus) {
        let old = s.status
        guard old != new else { return }
        s.status = new
        switch (old, new) {
        case (.waiting, .waiting): break
        case (_, .waiting): s.waitingSince = Date()
        default: s.waitingSince = nil
        }
        notifier.notifyIfNeeded(
            session: s, old: old, new: new,
            appIsActive: NSApp.isActive,
            isVisible: visibleIDs.contains(s.id)
        )
        updateDockBadge()
    }

    // MARK: Temporizadores

    private func startLoops() {
        loops.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: AppModel.gitRefreshInterval)
                guard let self else { return }
                self.visibleIDs.forEach { self.refreshGit($0) }
            }
        })
    }

    // MARK: Ajustes

    /// Aplica "Usar ⌥ como Meta" a todas las terminales vivas en cuanto cambia.
    private func observeSettings() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyTerminalSettings() }
        }
    }

    /// "Usar ⌥ como Meta" y el tamaño de letra, en todas las terminales vivas, y la apariencia
    /// (las terminales la siguen solas al cambiar la de la ventana).
    private func applyTerminalSettings() {
        Theme.applyAppearance()
        let on = TerminalSession.optionAsMetaEnabled
        if on != optionAsMeta {
            optionAsMeta = on
            sessions.forEach { $0.terminal?.setOptionAsMeta(on) }
        }
        let size = TerminalSession.fontSize
        if size != fontSize {
            fontSize = size
            sessions.forEach { $0.terminal?.setFontSize(size) }
        }
    }

    // MARK: Tamaño de letra

    /// ⌘+ y ⌘−: al siguiente punto entero por arriba o por abajo (13,5 → 14 o 13), dentro de
    /// `TerminalSession.fontSizeRange`.
    func adjustFontSize(by delta: CGFloat) {
        let range = TerminalSession.fontSizeRange
        let current = TerminalSession.fontSize
        let stepped = delta > 0 ? current.rounded(.down) + delta : current.rounded(.up) + delta
        let new = min(max(stepped, range.lowerBound), range.upperBound)
        UserDefaults.standard.set(Double(new), forKey: TerminalSession.fontSizeKey)
    }

    /// ⌘0: tamaño por defecto.
    func resetFontSize() {
        UserDefaults.standard.removeObject(forKey: TerminalSession.fontSizeKey)
    }

    // MARK: Git

    private func refreshGit(_ id: UUID) {
        guard let s = session(id) else { return }
        if s.gitRefreshInFlight {
            s.gitRefreshPending = true
            return
        }
        s.gitRefreshInFlight = true
        let url = URL(fileURLWithPath: s.record.path)
        Task { [weak s] in
            let result = await GitInspector.check(at: url)
            let project = await Task.detached(priority: .utility) { XcodeProject.find(in: url) }.value
            guard let s else { return }
            s.gitRefreshInFlight = false
            let repeatRefresh = s.gitRefreshPending
            s.gitRefreshPending = false
            defer { if repeatRefresh { self.refreshGit(id) } }
            // Un tiempo excedido conserva lo último; solo "no es repo" lo borra.
            let info = result.applied(to: s.git)
            if s.git != info { s.git = info }
            if s.xcodeProject != project { s.xcodeProject = project }
        }
    }

    // MARK: Tokens

    /// Lee lo nuevo del transcript fuera del hilo principal. Sin solapes: si llega otra
    /// petición mientras hay una en curso, se repite al terminar.
    private func refreshUsage(_ id: UUID) {
        guard let s = session(id), let reader = s.usageReader else { return }
        if s.usageRefreshInFlight {
            s.usageRefreshPending = true
            return
        }
        s.usageRefreshInFlight = true
        Task { [weak s] in
            let (updated, window) = await Task.detached(priority: .utility) {
                var r = reader
                r.update()
                // Solo lectura: la misma ventana con la que Claude Code calcula su statusline.
                let window = CompactWindow.resolve(
                    settings: try? Data(contentsOf: CompactWindow.userSettingsURL),
                    model: r.lastModel,
                    environment: ProcessInfo.processInfo.environment
                )
                return (r, window)
            }.value
            guard let s else { return }
            s.usageRefreshInFlight = false
            // Si entretanto cambió la conversación, este resultado ya no vale.
            if s.usageReader?.path == updated.path {
                s.usageReader = updated
                // Sin mensajes (o el fichero se reescribió y está vacío): el chip desaparece.
                let usage = updated.total.total > 0 ? updated.total : nil
                if s.tokenUsage != usage { s.tokenUsage = usage }
                let context = usage == nil ? nil : updated.last?.context
                if s.contextTokens != context { s.contextTokens = context }
                if s.compactWindow != window { s.compactWindow = window }
            }
            if s.usageRefreshPending {
                s.usageRefreshPending = false
                self.refreshUsage(id)
            }
        }
    }

    // MARK: Dock

    /// Número de sesiones que esperan tu respuesta en el icono del Dock (vacío si ninguna).
    private func updateDockBadge() {
        let label = SessionText.dockBadge(waitingCount: attention.count)
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
    }

    // MARK: Utilidades

    private var order: [UUID] { sessions.map(\.id) }

    private var waitingIDs: Set<UUID> { Set(attention.map(\.id)) }

    /// Sesiones visibles: la seleccionada y, en pantalla dividida, la secundaria.
    private var visibleIDs: [UUID] {
        [selectedID, isSplit ? secondaryID : nil].compactMap { $0 }
    }

    private func launchVisible() {
        visibleIDs.forEach(launchIfNeeded)
    }

    private func setSplit(_ on: Bool) {
        if on, let candidate = SessionLayout.secondary(order: order, selected: selectedID, waiting: waitingIDs) {
            secondaryID = candidate
            isSplit = true
            launchVisible()
            refreshGit(candidate)
        } else {
            // Apagar, o no hay otra sesión para el panel secundario.
            isSplit = false
            secondaryID = nil
        }
        if registry.isSplit != isSplit {
            registry.isSplit = isSplit
            save()
        }
    }

    private func save() {
        do {
            try registry.save(to: sessionsURL)
        } catch {
            AppLog.error("No se pudo guardar sessions.json: \(error.localizedDescription)", category: "AppModel")
        }
    }
}
