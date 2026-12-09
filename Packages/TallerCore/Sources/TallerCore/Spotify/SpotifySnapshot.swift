import Foundation

public enum PlayerState: Equatable, Sendable {
    case playing, paused, stopped
}

public struct TrackInfo: Equatable, Sendable {
    public var id: String
    public var name: String
    public var artist: String
    public var album: String
    /// Segundos.
    public var duration: Double
    public var artworkURL: URL?

    public init(id: String, name: String, artist: String, album: String, duration: Double, artworkURL: URL?) {
        self.id = id
        self.name = name
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkURL = artworkURL
    }
}

/// Lo que devuelve una consulta completa a Spotify por AppleScript.
///
/// Formato: `estado␟posición[␟id␟nombre␟artista␟álbum␟duración_ms␟artwork_url]`, con ␟ = U+001F.
/// Con `stopped` solo llegan los dos primeros campos.
public struct SpotifySnapshot: Equatable, Sendable {
    public var state: PlayerState
    /// Segundos.
    public var position: Double
    public var track: TrackInfo?

    public static let separator: Character = "\u{1F}"

    public init(state: PlayerState, position: Double, track: TrackInfo?) {
        self.state = state
        self.position = position
        self.track = track
    }

    /// `durationInMilliseconds`: Spotify da la duración en milisegundos; Música, en segundos.
    public static func parse(_ raw: String, durationInMilliseconds: Bool = true) -> SpotifySnapshot? {
        let trimmed = raw.trimmingCharacters(in: .newlines)
        let fields = trimmed.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 2, let position = number(fields[1]) else { return nil }
        let state: PlayerState
        switch fields[0] {
        case "playing": state = .playing
        case "paused": state = .paused
        case "stopped": state = .stopped
        default: return nil
        }
        if state == .stopped && fields.count < 8 {
            return SpotifySnapshot(state: .stopped, position: position, track: nil)
        }
        guard fields.count >= 8, let rawDuration = number(fields[6]) else { return nil }
        let artwork = fields[7].isEmpty ? nil : URL(string: fields[7])
        let track = TrackInfo(id: fields[2], name: fields[3], artist: fields[4], album: fields[5],
                              duration: durationInMilliseconds ? rawDuration / 1000 : rawDuration, artworkURL: artwork)
        return SpotifySnapshot(state: state, position: position, track: track)
    }

    /// Número con punto o coma decimal (AppleScript usa la del idioma del sistema).
    public static func number(_ text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else { return nil }
        return value
    }
}
