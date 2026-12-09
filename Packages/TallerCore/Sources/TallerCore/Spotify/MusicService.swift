import Foundation

/// Apps de música que Taller sabe controlar, siempre en local por Apple Events.
public enum MusicService: String, CaseIterable, Sendable {
    case spotify
    case appleMusic

    public var bundleID: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .appleMusic: "com.apple.Music"
        }
    }

    public var displayName: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        }
    }

    /// Notificación distribuida que la app emite al cambiar de canción o de estado.
    public var notificationName: String {
        switch self {
        case .spotify: "com.spotify.client.PlaybackStateChanged"
        case .appleMusic: "com.apple.Music.playerInfo"
        }
    }

    /// Unidad en la que el script de consulta devuelve la duración de la pista.
    public var durationInMilliseconds: Bool { self == .spotify }

    public var scripts: MusicScripts {
        switch self {
        case .spotify:
            MusicScripts(snapshot: SpotifyScripts.snapshot, position: SpotifyScripts.position,
                         playPause: SpotifyScripts.playPause, next: SpotifyScripts.next,
                         previous: SpotifyScripts.previous, artwork: nil, seek: SpotifyScripts.seek(to:))
        case .appleMusic:
            MusicScripts(snapshot: AppleMusicScripts.snapshot, position: AppleMusicScripts.position,
                         playPause: AppleMusicScripts.playPause, next: AppleMusicScripts.next,
                         previous: AppleMusicScripts.previous, artwork: AppleMusicScripts.artwork,
                         seek: AppleMusicScripts.seek(to:))
        }
    }
}

/// Fuentes AppleScript de un servicio.
public struct MusicScripts: Sendable {
    public let snapshot: String
    public let position: String
    public let playPause: String
    public let next: String
    public let previous: String
    /// Devuelve los bytes de la portada; `nil` si el servicio da una URL en la consulta.
    public let artwork: String?
    public let seek: @Sendable (Double) -> String
}

/// Qué servicios quiere el usuario en la barra lateral (Ajustes › Música).
public enum PlayerSource: String, CaseIterable, Sendable {
    case none, spotify, appleMusic, both

    /// Clave de UserDefaults. Sin valor guardado vale `both`.
    public static let key = "playerSource"
    /// Clave de UserDefaults: el usuario cerró la invitación a conectar y no quiere verla más.
    public static let inviteDismissedKey = "playerInviteDismissed"

    public init(stored: String?) {
        self = stored.flatMap(PlayerSource.init(rawValue:)) ?? .both
    }

    public var services: [MusicService] {
        switch self {
        case .none: []
        case .spotify: [.spotify]
        case .appleMusic: [.appleMusic]
        case .both: [.spotify, .appleMusic]
        }
    }

    public var title: String {
        switch self {
        case .none: "Ninguno"
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .both: "Spotify y Apple Music"
        }
    }
}

/// Qué enseña la tarjeta de la barra lateral.
public enum PlayerCardContent: Equatable, Sendable {
    /// Nada: la tarjeta no se dibuja.
    case hidden
    /// Invitación a conectar las apps abiertas que aún no tienen permiso.
    case invite([MusicService])
    /// Reproductor del servicio.
    case player(MusicService)
}

/// Decide qué enseña la tarjeta a partir del estado de cada servicio elegido.
public enum PlayerCardChooser {
    public struct Candidate: Sendable {
        public var service: MusicService
        public var availability: PlayerAvailability
        public var isPlaying: Bool
        public var hasTrack: Bool
        /// Cuándo empezó a sonar por última vez.
        public var startedPlaying: Date?

        public init(service: MusicService, availability: PlayerAvailability, isPlaying: Bool,
                    hasTrack: Bool, startedPlaying: Date?) {
            self.service = service
            self.availability = availability
            self.isPlaying = isPlaying
            self.hasTrack = hasTrack
            self.startedPlaying = startedPlaying
        }
    }

    /// - El que suena (si suenan varios, el último que empezó).
    /// - Si no suena ninguno, el que ya se mostraba; si no, uno con canción; si no, uno conectado.
    /// - Sin ninguno conectado: la invitación para los abiertos sin permiso, salvo que se descartara.
    /// - Cerrados o denegados no ocupan sitio.
    public static func choose(_ candidates: [Candidate], previous: MusicService?,
                              inviteDismissed: Bool) -> PlayerCardContent {
        let connected = candidates.filter { $0.availability == .connected }
        let playing = connected.filter(\.isPlaying)
            .max { ($0.startedPlaying ?? .distantPast) < ($1.startedPlaying ?? .distantPast) }
        if let playing { return .player(playing.service) }
        if let previous, connected.contains(where: { $0.service == previous }) { return .player(previous) }
        if let chosen = connected.first(where: \.hasTrack) ?? connected.first { return .player(chosen.service) }
        let pending = candidates.filter { $0.availability == .notConnected }.map(\.service)
        if !pending.isEmpty, !inviteDismissed { return .invite(pending) }
        return .hidden
    }
}
