import Foundation
import Testing
@testable import TallerCore

@Suite struct NowPlayingStateTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    private func track(id: String = "1", artist: String = "Los Faros", album: String = "Mareas",
                       duration: Double = 188) -> TrackInfo {
        TrackInfo(id: id, name: "Luz de agosto", artist: artist, album: album, duration: duration, artworkURL: nil)
    }

    private func connected(_ state: PlayerState, position: Double, track: TrackInfo?) -> NowPlayingState {
        var s = NowPlayingState()
        s.setAvailability(.connected)
        s.apply(SpotifySnapshot(state: state, position: position, track: track), at: t0)
        return s
    }

    @Test func alEmpezarSpotifyCerrado() {
        #expect(NowPlayingState().display == .notRunning)
    }

    @Test func conectadoSinCancionOConCancion() {
        #expect(connected(.stopped, position: 0, track: nil).display == .nothingPlaying)
        #expect(connected(.playing, position: 0, track: track()).display == .track)
        #expect(connected(.paused, position: 0, track: track()).display == .track)
    }

    @Test func posicionAvanzaSoloSonando() {
        let playing = connected(.playing, position: 10, track: track())
        #expect(playing.isPlaying)
        #expect(playing.position(at: t0.addingTimeInterval(5)) == 15)
        let paused = connected(.paused, position: 10, track: track())
        #expect(!paused.isPlaying)
        #expect(paused.position(at: t0.addingTimeInterval(5)) == 10)
    }

    @Test func posicionAcotadaALaDuracion() {
        let s = connected(.playing, position: 185, track: track())
        #expect(s.position(at: t0.addingTimeInterval(10)) == 188)
        #expect(connected(.playing, position: 10, track: nil).position(at: t0) == 0)
    }

    @Test func posicionNuevaDeSpotify() {
        var s = connected(.playing, position: 10, track: track())
        let t1 = t0.addingTimeInterval(20)
        s.applyPosition(30, at: t1)
        #expect(s.position(at: t1) == 30)
    }

    @Test func arrastreOptimista() {
        var s = connected(.playing, position: 10, track: track())
        s.updateSeek(fraction: 0.5)
        #expect(s.isSeeking)
        #expect(s.position(at: t0.addingTimeInterval(100)) == 94)
        let t2 = t0.addingTimeInterval(3)
        let sent = s.endSeek(fraction: 0.25, at: t2)
        #expect(sent == 47)
        #expect(!s.isSeeking)
        #expect(s.position(at: t2) == 47)
    }

    @Test func cambioDePistaCancelaElArrastre() {
        var s = connected(.playing, position: 10, track: track())
        s.updateSeek(fraction: 0.5)
        s.apply(SpotifySnapshot(state: .playing, position: 2, track: track(id: "2")), at: t0)
        #expect(!s.isSeeking)
        #expect(s.position(at: t0) == 2)
    }

    @Test func mismaPistaMantieneElArrastre() {
        var s = connected(.playing, position: 10, track: track())
        s.updateSeek(fraction: 0.5)
        s.apply(SpotifySnapshot(state: .playing, position: 11, track: track()), at: t0)
        #expect(s.isSeeking)
    }

    @Test func cancelarArrastre() {
        var s = connected(.playing, position: 10, track: track())
        s.updateSeek(fraction: 0.5)
        s.cancelSeek()
        #expect(!s.isSeeking)
        #expect(s.position(at: t0) == 10)
    }

    @Test func perderConexionBorraLaPista() {
        for availability in [PlayerAvailability.notRunning, .denied, .notConnected] {
            var s = connected(.playing, position: 10, track: track())
            s.updateSeek(fraction: 0.5)
            s.setAvailability(availability)
            #expect(s.track == nil)
            #expect(!s.isPlaying)
            #expect(!s.isSeeking)
        }
        var s = connected(.playing, position: 10, track: track())
        s.setAvailability(.notRunning)
        #expect(s.display == .notRunning)
        s.setAvailability(.denied)
        #expect(s.display == .denied)
        s.setAvailability(.notConnected)
        #expect(s.display == .notConnected)
    }

    @Test func instantaneaSinConexionNoMuestraPista() {
        var s = NowPlayingState()
        s.apply(SpotifySnapshot(state: .playing, position: 1, track: track()), at: t0)
        #expect(s.display == .notRunning)
        #expect(!s.isPlaying)
    }

    @Test func subtitulo() {
        #expect(connected(.playing, position: 0, track: track()).subtitle == "Los Faros · Mareas")
        #expect(connected(.playing, position: 0, track: track(artist: "")).subtitle == "Mareas")
        #expect(connected(.playing, position: 0, track: track(artist: "", album: "")).subtitle == "")
    }
}
