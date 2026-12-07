import Foundation

/// Si Taller puede hablar con Spotify.
public enum PlayerAvailability: Equatable, Sendable {
    /// Spotify no está abierto.
    case notRunning
    /// Abierto, pero el usuario aún no ha dado (ni negado) el permiso de Automatización.
    case notConnected
    /// Permiso denegado o bloqueado por la gestión del Mac.
    case denied
    case connected
}

/// Qué muestra la tarjeta.
public enum PlayerDisplay: Equatable, Sendable {
    case notRunning, notConnected, denied, nothingPlaying, track
}

/// Estado de la tarjeta del reproductor, independiente de AppKit.
///
/// La posición se guarda como un ancla (segundos y fecha); mientras suena, avanza con el reloj
/// entre consultas a Spotify. Durante un arrastre manda la posición del arrastre.
public struct NowPlayingState: Equatable, Sendable {
    public private(set) var availability: PlayerAvailability = .notRunning
    public private(set) var state: PlayerState = .stopped
    public private(set) var track: TrackInfo?
    private var anchorPosition: Double = 0
    private var anchorDate: Date = .distantPast
    private var seekPosition: Double?

    public init() {}

    public var display: PlayerDisplay {
        switch availability {
        case .notRunning: .notRunning
        case .notConnected: .notConnected
        case .denied: .denied
        case .connected: track == nil ? .nothingPlaying : .track
        }
    }

    public var isPlaying: Bool { availability == .connected && state == .playing && track != nil }
    public var isSeeking: Bool { seekPosition != nil }

    /// "artista · álbum", sin los que estén vacíos.
    public var subtitle: String {
        guard let track else { return "" }
        return [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public mutating func setAvailability(_ a: PlayerAvailability) {
        availability = a
        if a != .connected {
            state = .stopped
            track = nil
            seekPosition = nil
            anchorPosition = 0
        }
    }

    /// Ignorada si no hay conexión: la disponibilidad manda sobre lo que llegue tarde.
    public mutating func apply(_ s: SpotifySnapshot, at date: Date) {
        guard availability == .connected else { return }
        // Otra canción: un arrastre a medias ya no tiene sentido (el gesto puede no terminar).
        let newTrack = s.state == .stopped ? nil : s.track
        if newTrack?.id != track?.id { seekPosition = nil }
        state = s.state
        track = s.state == .stopped ? nil : s.track
        anchorPosition = s.position
        anchorDate = date
    }

    public mutating func applyPosition(_ seconds: Double, at date: Date) {
        anchorPosition = seconds
        anchorDate = date
    }

    public mutating func updateSeek(fraction: Double) {
        seekPosition = PlaybackTime.seconds(forFraction: fraction, duration: track?.duration ?? 0)
    }

    /// Termina el arrastre; devuelve los segundos que hay que enviar a Spotify.
    public mutating func endSeek(fraction: Double, at date: Date) -> Double {
        let seconds = PlaybackTime.seconds(forFraction: fraction, duration: track?.duration ?? 0)
        seekPosition = nil
        applyPosition(seconds, at: date)
        return seconds
    }

    /// El gesto de arrastre se canceló sin terminar: se vuelve a la posición real.
    public mutating func cancelSeek() {
        seekPosition = nil
    }

    public func position(at date: Date) -> Double {
        guard let track else { return 0 }
        if let seekPosition { return seekPosition }
        var p = anchorPosition
        if isPlaying { p += date.timeIntervalSince(anchorDate) }
        return min(max(p, 0), track.duration)
    }
}
