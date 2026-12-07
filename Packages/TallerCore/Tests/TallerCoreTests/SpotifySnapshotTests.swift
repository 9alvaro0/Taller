import Foundation
import Testing
@testable import TallerCore

@Suite struct SpotifySnapshotTests {
    private func raw(_ fields: String...) -> String {
        fields.joined(separator: String(SpotifySnapshot.separator))
    }

    @Test func pistaSonando() throws {
        let s = try #require(SpotifySnapshot.parse(raw(
            "playing", "72.5", "spotify:track:1", "Luz de agosto", "Los Faros", "Mareas", "188000",
            "https://i.scdn.co/image/ab")))
        #expect(s.state == .playing)
        #expect(s.position == 72.5)
        let t = try #require(s.track)
        #expect(t.id == "spotify:track:1")
        #expect(t.name == "Luz de agosto")
        #expect(t.artist == "Los Faros")
        #expect(t.album == "Mareas")
        #expect(t.duration == 188)
        #expect(t.artworkURL?.host == "i.scdn.co")
    }

    @Test func comaDecimal() throws {
        let s = try #require(SpotifySnapshot.parse(raw(
            "paused", "72,5", "id", "n", "a", "b", "1000", "")))
        #expect(s.state == .paused)
        #expect(s.position == 72.5)
    }

    @Test func paradoSinPista() throws {
        let s = try #require(SpotifySnapshot.parse(raw("stopped", "0")))
        #expect(s.state == .stopped)
        #expect(s.track == nil)
    }

    @Test func camposVacios() throws {
        let s = try #require(SpotifySnapshot.parse(raw(
            "playing", "1", "id", "Anuncio", "", "", "0", "")))
        #expect(s.track?.artworkURL == nil)
        #expect(s.track?.artist == "")
        #expect(s.track?.duration == 0)
    }

    @Test func salidasInvalidas() {
        #expect(SpotifySnapshot.parse(raw("buffering", "1")) == nil)
        #expect(SpotifySnapshot.parse("") == nil)
        #expect(SpotifySnapshot.parse(raw("playing", "1", "id")) == nil)
        #expect(SpotifySnapshot.parse(raw("playing", "x", "id", "n", "a", "b", "1", "")) == nil)
    }

    /// Salida real de `SpotifyScripts.snapshot` con Spotify en un Mac en español (coma decimal).
    @Test func salidaRealDeSpotify() throws {
        let s = try #require(SpotifySnapshot.parse(raw(
            "paused", "33,692001342773", "spotify:track:6jYiHr12NVKLzn0X7K8aSK", "FOCUS", "Hearts2Hearts",
            "FOCUS - The 1st Mini Album", "175052",
            "https://i.scdn.co/image/ab67616d0000b2737c887828b1a67202f0219857")))
        #expect(s.state == .paused)
        #expect(abs(s.position - 33.692) < 0.001)
        #expect(s.track?.duration == 175.052)
        #expect(s.track.flatMap { $0.artworkURL }.map(ArtworkPolicy.allows) == true)
    }

    @Test func saltoDeLineaFinal() throws {
        let s = try #require(SpotifySnapshot.parse(raw("stopped", "0") + "\n"))
        #expect(s.state == .stopped)
    }
}
