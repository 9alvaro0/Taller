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

    @ObservationIgnored var registry: SessionRegistry
    @ObservationIgnored private let supportURL: URL
    private var sessionsURL: URL { supportURL.appendingPathComponent("sessions.json") }
    private var settingsURL: URL { supportURL.appendingPathComponent("claude-settings.json") }
    var socketURL: URL { supportURL.appendingPathComponent("taller.sock") }
    @ObservationIgnored var hookServer: HookServer?
    @ObservationIgnored var loops: [Task<Void, Never>] = []
    @ObservationIgnored var defaultsObserver: (any NSObjectProtocol)?
    @ObservationIgnored var optionAsMeta = TerminalSession.optionAsMetaEnabled
    @ObservationIgnored var fontSize = TerminalSession.fontSize
    @ObservationIgnored var scrollbackLines = TerminalSession.scrollbackLines

    /// Uso de Claude Code en el día, para el pie de la barra lateral.
    @ObservationIgnored let dailyUsage = DailyUsageModel()
    /// Todo el uso de Claude Code, para la ventana de Estadísticas. Se lee al abrirla, partiendo
    /// de su caché en Application Support.
    @ObservationIgnored let usageStats: UsageStatsModel

    static let resumeKey = "resumeOnReopen"
    @ObservationIgnored let notifier = Notifier()


    init(supportURL: URL = AppModel.defaultSupportURL()) {
        self.supportURL = supportURL
        usageStats = UsageStatsModel(cacheURL: supportURL.appendingPathComponent(UsageStatsScanner.cacheFileName))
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
        notifier.onAnswerPermission = { [weak self] answer, id, requestID in
            self?.answerPermission(answer, requestID: requestID, in: id)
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

    /// Abre una sesión nueva en `folder` que retoma la conversación (`claude --resume <id>`). Si
    /// ya está abierta en otra sesión, va a esa. No se apunta en recientes: la carpeta ya lo está.
    @discardableResult
    func openConversation(folder: String, conversationID: String) -> UUID? {
        guard ConversationHistory.isSafeID(conversationID) else { return nil }
        if let existing = session(forConversation: conversationID) {
            select(existing)
            return existing
        }
        // Los mismos argumentos de Claude Code que otra sesión de la carpeta, si la hay.
        let arguments = registry.records(atPath: folder).first?.claudeArguments
        var record = registry.addNew(path: folder)
        registry.update(id: record.id) {
            $0.claudeSessionID = conversationID
            // `.restore` solo lanza Claude Code si estaba abierto; así retoma con `--resume <id>`.
            $0.claudeWasRunning = true
            $0.claudeArguments = arguments
        }
        record.claudeSessionID = conversationID
        record.claudeWasRunning = true
        record.claudeArguments = arguments
        let model = SessionModel(record: record, launchMode: .restore)
        model.requestedConversationID = conversationID
        sessions.append(model)
        refreshNames()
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

    /// Nombre propio de la sesión; `nil` si usa el de la carpeta.
    func customName(for id: UUID) -> String? {
        registry.records.first { $0.id == id }?.customName
    }

    /// Da a la sesión un nombre propio en la barra lateral, los menús y los avisos. Vacío lo
    /// quita y vuelve el de la carpeta (con su ` · N` si toca).
    func setCustomName(_ raw: String, for id: UUID) {
        let clean = SessionRecord.cleanName(raw)
        guard registry.records.first(where: { $0.id == id })?.customName != clean else { return }
        registry.update(id: id) { $0.customName = clean }
        refreshNames()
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
            // Un aviso de permiso que llegue después puede ser de un diálogo ya contestado.
            s.answeredSinceToolStart = true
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

    func liveStatusLost(_ reason: String) {
        AppLog.error("Sin estado en vivo: \(reason)", category: "AppModel")
        liveStatusAvailable = false
        liveStatusIssue = reason
    }

    // MARK: Utilidades

    private var order: [UUID] { sessions.map(\.id) }

    private var waitingIDs: Set<UUID> { Set(attention.map(\.id)) }

    /// Sesiones visibles: la seleccionada y, en pantalla dividida, la secundaria.
    var visibleIDs: [UUID] {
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

    func save() {
        do {
            try registry.save(to: sessionsURL)
        } catch {
            AppLog.error("No se pudo guardar sessions.json: \(error.localizedDescription)", category: "AppModel")
        }
    }
}
