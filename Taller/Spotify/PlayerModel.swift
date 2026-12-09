import AppKit
import Observation
import TallerCore

/// Estado vivo del reproductor de la barra lateral: Spotify, Apple Music o los dos, según
/// Ajustes › Música.
///
/// No hace polling de fondo: cada servicio se refresca con su notificación distribuida, al
/// abrirse o cerrarse su app, al volver la ventana a la pantalla y tras cada orden. Solo mientras
/// la ventana está en pantalla y suena, se consulta la posición del que se muestra una vez por
/// segundo.
@Observable @MainActor
final class PlayerModel {
    /// Qué enseña la tarjeta; con `.hidden` no se dibuja.
    private(set) var card: PlayerCardContent = .hidden
    /// La ventana está en pantalla (no oculta, minimizada ni tapada del todo).
    private(set) var isOnScreen = false
    var artworkExpanded = false

    /// Servicios elegidos en Ajustes.
    private(set) var source: PlayerSource
    private(set) var inviteDismissed: Bool

    @ObservationIgnored private let players: [MusicService: ServicePlayer]
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var positionTask: Task<Void, Never>?
    @ObservationIgnored private var polledService: MusicService?
    private static let neutralState = NowPlayingState()

    init() {
        let defaults = UserDefaults.standard
        source = PlayerSource(stored: defaults.string(forKey: PlayerSource.key))
        inviteDismissed = defaults.bool(forKey: PlayerSource.inviteDismissedKey)
        players = Dictionary(uniqueKeysWithValues: MusicService.allCases.map { ($0, ServicePlayer(service: $0)) })
        for player in players.values {
            player.onChange = { [weak self] in self?.update() }
        }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let service = MusicService.allCases.first(where: { $0.bundleID == app?.bundleIdentifier }) else { return }
                let launched = note.name == NSWorkspace.didLaunchApplicationNotification
                MainActor.assumeIsolated {
                    guard let self, self.source.services.contains(service), let player = self.players[service] else { return }
                    player.refresh()
                    // Recién abierta, la app tarda un momento en atender Apple Events.
                    if launched { player.refresh(after: .seconds(2)) }
                }
            })
        }
        // Ajustes escribe en UserDefaults (otra ventana): aquí se recoge el cambio.
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadSettings() }
        })
        applySource()
    }

    // MARK: Lo que pinta la tarjeta

    /// Servicio cuyo reproductor se muestra.
    var activeService: MusicService? {
        if case .player(let service) = card { return service }
        return nil
    }

    private var active: ServicePlayer? { activeService.flatMap { players[$0] } }

    var state: NowPlayingState { active?.state ?? Self.neutralState }
    var artwork: NSImage? { active?.artwork }
    var palette: CardPalette { active?.palette ?? .neutral }

    /// Disponibilidad de un servicio, para Ajustes.
    func availability(of service: MusicService) -> PlayerAvailability {
        players[service]?.state.availability ?? .notRunning
    }

    // MARK: Ventana

    func setOnScreen(_ onScreen: Bool) {
        let wasOnScreen = isOnScreen
        isOnScreen = onScreen
        if onScreen && !wasOnScreen { refresh() }
        updatePolling()
    }

    // MARK: Acciones

    /// Botón "Conectar": aquí, y solo aquí, puede salir el aviso de permiso de macOS.
    func connect(_ service: MusicService) {
        players[service]?.connect()
    }

    /// La ✕ de la invitación: no vuelve a salir. Se conecta más adelante desde Ajustes.
    func dismissInvite() {
        UserDefaults.standard.set(true, forKey: PlayerSource.inviteDismissedKey)
        inviteDismissed = true
        update()
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    func playPause() { active?.send(.playPause) }
    func next() { active?.send(.next) }
    func previous() { active?.send(.previous) }

    func updateSeek(fraction: Double) {
        active?.state.updateSeek(fraction: fraction)
        updatePolling()
    }

    func endSeek(fraction: Double) {
        guard let active else { return }
        let seconds = active.state.endSeek(fraction: fraction, at: .now)
        updatePolling()
        active.send(.seek(seconds))
    }

    /// El gesto se canceló sin soltar: la barra vuelve a la posición real.
    func cancelSeek() {
        guard let active, active.state.isSeeking else { return }
        active.state.cancelSeek()
        updatePolling()
    }

    /// Avanza o retrocede `seconds` (acción ajustable de accesibilidad).
    func skip(by seconds: Double) {
        guard let duration = state.track?.duration else { return }
        let target = state.position(at: .now) + seconds
        endSeek(fraction: PlaybackTime.fraction(position: target, duration: duration))
    }

    /// Consulta completa de los servicios elegidos. A una app cerrada no se le envía nada.
    func refresh() {
        for service in source.services { players[service]?.refresh() }
    }

    // MARK: Privado

    private func reloadSettings() {
        let defaults = UserDefaults.standard
        let newSource = PlayerSource(stored: defaults.string(forKey: PlayerSource.key))
        let newDismissed = defaults.bool(forKey: PlayerSource.inviteDismissedKey)
        guard newSource != source || newDismissed != inviteDismissed else { return }
        inviteDismissed = newDismissed
        if newSource != source {
            source = newSource
            applySource()
        } else {
            update()
        }
    }

    /// Activa los servicios elegidos y apaga del todo los demás (ni escuchan ni consultan).
    private func applySource() {
        for (service, player) in players {
            player.setEnabled(source.services.contains(service))
        }
        update()
    }

    /// Recalcula qué enseña la tarjeta tras cualquier cambio de un servicio o de los ajustes.
    private func update() {
        let candidates = source.services.compactMap { service -> PlayerCardChooser.Candidate? in
            guard let player = players[service] else { return nil }
            return .init(service: service, availability: player.state.availability, isPlaying: player.state.isPlaying,
                         hasTrack: player.state.track != nil, startedPlaying: player.startedPlaying)
        }
        let new = PlayerCardChooser.choose(candidates, previous: activeService, inviteDismissed: inviteDismissed)
        if new != card { card = new }
        updatePolling()
    }

    /// Una consulta de posición por segundo, solo con la ventana en pantalla y sonando.
    private func updatePolling() {
        let target = active
        let shouldPoll = isOnScreen && (target?.state.isPlaying ?? false) && !(target?.state.isSeeking ?? true)
        if !shouldPoll || polledService != target?.service {
            positionTask?.cancel()
            positionTask = nil
            polledService = nil
        }
        guard shouldPoll, positionTask == nil, let target else { return }
        polledService = target.service
        positionTask = Task { [weak target] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let target else { return }
                let position = await target.bridge.position()
                guard !Task.isCancelled, !target.state.isSeeking else { return }
                if let position { target.state.applyPosition(position, at: .now) }
            }
        }
    }
}

/// Un servicio de música: su puente, su estado y su portada.
@Observable @MainActor
final class ServicePlayer {
    let service: MusicService
    var state = NowPlayingState()
    private(set) var artwork: NSImage?
    private(set) var palette: CardPalette = .neutral
    /// Cuándo empezó a sonar por última vez: con los dos sonando se muestra el más reciente.
    private(set) var startedPlaying: Date?

    @ObservationIgnored let bridge: MusicBridge
    /// Avisa al modelo de que cambió la disponibilidad, la canción o el estado.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let loader = ArtworkLoader()
    @ObservationIgnored private var observer: PlaybackNotificationObserver?
    /// Sube con cada refresco; un resultado de un refresco anterior se descarta.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var artworkTrackID: String?

    init(service: MusicService) {
        self.service = service
        bridge = MusicBridge(service: service)
    }

    /// Apagado no escucha notificaciones ni envía nada a la app.
    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard observer == nil else { return }
            observer = PlaybackNotificationObserver(name: service.notificationName) { [weak self] in
                MainActor.assumeIsolated { self?.refresh() }
            }
            refresh()
        } else {
            guard observer != nil else { return }
            observer = nil
            generation += 1
            state.setAvailability(.notRunning)
            didUpdate()
        }
    }

    func connect() {
        Task {
            _ = await bridge.availability(ask: true)
            refresh()
        }
    }

    func send(_ command: MusicCommand) {
        guard state.availability == .connected else { return }
        Task {
            await bridge.send(command)
            refresh()
        }
    }

    func refresh(after delay: Duration) {
        Task {
            try? await Task.sleep(for: delay)
            refresh()
        }
    }

    /// Consulta completa. Si la app está cerrada no se ejecuta ningún script.
    func refresh() {
        guard observer != nil else { return }
        generation += 1
        let current = generation
        guard bridge.isRunning else {
            state.setAvailability(.notRunning)
            didUpdate()
            return
        }
        Task {
            let availability = await bridge.availability(ask: false)
            let snapshot = availability == .connected ? await bridge.snapshot() : nil
            guard current == generation else { return }
            let wasPlaying = state.isPlaying
            state.setAvailability(availability)
            if let snapshot { state.apply(snapshot, at: .now) }
            if state.isPlaying && !wasPlaying { startedPlaying = .now }
            didUpdate()
        }
    }

    private func didUpdate() {
        updateArtwork()
        onChange?()
    }

    private func updateArtwork() {
        let track = state.track
        guard track?.id != artworkTrackID else { return }
        artworkTrackID = track?.id
        guard let track else {
            artwork = nil
            palette = .neutral
            return
        }
        // La portada anterior se queda hasta que llega la nueva: sin parpadeo de color.
        Task {
            let loaded: Artwork?
            if let url = track.artworkURL {
                loaded = await loader.load(url)
            } else if let data = await bridge.artworkData() {
                loaded = ArtworkLoader.local(data)
            } else {
                loaded = nil
            }
            guard artworkTrackID == track.id else { return }
            artwork = loaded?.image
            palette = CardPalette.make(from: loaded?.dominant)
        }
    }
}

/// Observador de la notificación distribuida de la app de música con entrega inmediata: por
/// defecto AppKit retiene las distribuidas mientras la app no está activa, y la tarjeta puede
/// estar a la vista con otra app delante.
private final class PlaybackNotificationObserver: NSObject {
    private let handler: @Sendable () -> Void

    init(name: String, handler: @escaping @Sendable () -> Void) {
        self.handler = handler
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(changed(_:)), name: Notification.Name(name), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func changed(_ note: Notification) {
        // Las distribuidas llegan en el hilo principal (run loop principal).
        handler()
    }
}
