import AppKit
import Observation
import TallerCore

/// Estado vivo del reproductor de la barra lateral.
///
/// No hace polling de fondo: se refresca con la notificación distribuida de Spotify, al abrirse o
/// cerrarse Spotify, al volver la ventana a la pantalla y tras cada orden. Solo mientras la ventana
/// está en pantalla y suena, consulta la posición una vez por segundo.
@Observable @MainActor
final class PlayerModel {
    private(set) var state = NowPlayingState()
    private(set) var artwork: NSImage?
    private(set) var palette: CardPalette = .neutral
    /// La ventana está en pantalla (no oculta, minimizada ni tapada del todo).
    private(set) var isOnScreen = false
    var artworkExpanded = false

    @ObservationIgnored private let bridge = SpotifyBridge()
    @ObservationIgnored private let loader = ArtworkLoader()
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var spotifyObserver: SpotifyNotificationObserver?
    @ObservationIgnored private var positionTask: Task<Void, Never>?
    /// Sube con cada refresco; un resultado de un refresco anterior se descarta.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var artworkTrackID: String?

    init() {
        spotifyObserver = SpotifyNotificationObserver { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == SpotifyBridge.bundleID else { return }
                let launched = note.name == NSWorkspace.didLaunchApplicationNotification
                MainActor.assumeIsolated {
                    self?.refresh()
                    // Recién abierto, Spotify tarda un momento en atender Apple Events.
                    if launched { self?.refresh(after: .seconds(2)) }
                }
            })
        }
        refresh()
    }

    // MARK: Ventana

    func setOnScreen(_ onScreen: Bool) {
        let wasOnScreen = isOnScreen
        isOnScreen = onScreen
        if onScreen && !wasOnScreen { refresh() }
        updatePolling()
    }

    // MARK: Acciones

    /// Botón "Conectar con Spotify": aquí, y solo aquí, puede salir el aviso de macOS.
    func connect() {
        Task {
            _ = await bridge.availability(ask: true)
            refresh()
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    func playPause() { send(.playPause) }
    func next() { send(.next) }
    func previous() { send(.previous) }

    func updateSeek(fraction: Double) {
        state.updateSeek(fraction: fraction)
        updatePolling()
    }

    func endSeek(fraction: Double) {
        let seconds = state.endSeek(fraction: fraction, at: .now)
        updatePolling()
        send(.seek(seconds))
    }

    /// El gesto se canceló sin soltar: la barra vuelve a la posición real.
    func cancelSeek() {
        guard state.isSeeking else { return }
        state.cancelSeek()
        updatePolling()
    }

    /// Avanza o retrocede `seconds` (acción ajustable de accesibilidad).
    func skip(by seconds: Double) {
        guard let duration = state.track?.duration else { return }
        let target = state.position(at: .now) + seconds
        endSeek(fraction: PlaybackTime.fraction(position: target, duration: duration))
    }

    // MARK: Refresco

    private func send(_ command: SpotifyCommand) {
        guard state.availability == .connected else { return }
        Task {
            await bridge.send(command)
            refresh()
        }
    }

    private func refresh(after delay: Duration) {
        Task {
            try? await Task.sleep(for: delay)
            refresh()
        }
    }

    /// Consulta completa. Si Spotify está cerrado no se ejecuta ningún script.
    func refresh() {
        generation += 1
        let current = generation
        guard SpotifyBridge.isRunning else {
            state.setAvailability(.notRunning)
            didUpdate()
            return
        }
        Task {
            let availability = await bridge.availability(ask: false)
            let snapshot = availability == .connected ? await bridge.snapshot() : nil
            guard current == generation else { return }
            state.setAvailability(availability)
            if let snapshot { state.apply(snapshot, at: .now) }
            didUpdate()
        }
    }

    private func didUpdate() {
        updateArtwork()
        updatePolling()
    }

    private func updateArtwork() {
        let track = state.track
        guard track?.id != artworkTrackID else { return }
        artworkTrackID = track?.id
        guard let track, let url = track.artworkURL else {
            artwork = nil
            palette = .neutral
            return
        }
        // La portada anterior se queda hasta que llega la nueva: sin parpadeo de color.
        Task {
            let loaded = await loader.load(url)
            guard artworkTrackID == track.id else { return }
            artwork = loaded?.image
            palette = CardPalette.make(from: loaded?.dominant)
        }
    }

    /// Una consulta de posición por segundo, solo con la ventana en pantalla y sonando.
    private func updatePolling() {
        let shouldPoll = isOnScreen && state.isPlaying && !state.isSeeking
        if !shouldPoll {
            positionTask?.cancel()
            positionTask = nil
            return
        }
        guard positionTask == nil else { return }
        positionTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let bridge = self?.bridge else { return }
                let position = await bridge.position()
                guard !Task.isCancelled, let self, !self.state.isSeeking else { return }
                if let position { self.state.applyPosition(position, at: .now) }
            }
        }
    }
}

/// Observador de la notificación distribuida de Spotify con entrega inmediata: por defecto
/// AppKit retiene las distribuidas mientras la app no está activa, y la tarjeta puede estar a la
/// vista con otra app delante.
private final class SpotifyNotificationObserver: NSObject {
    static let name = Notification.Name("com.spotify.client.PlaybackStateChanged")

    private let handler: @Sendable () -> Void

    init(handler: @escaping @Sendable () -> Void) {
        self.handler = handler
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(changed(_:)), name: Self.name, object: nil,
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
