import Foundation
import Testing
@testable import TallerCore

@Suite struct AppleMusicScriptsTests {
    private var all: [String] {
        [AppleMusicScripts.snapshot, AppleMusicScripts.position, AppleMusicScripts.artwork,
         AppleMusicScripts.playPause, AppleMusicScripts.next, AppleMusicScripts.previous,
         AppleMusicScripts.seek(to: 12.5)]
    }

    /// Un `tell` a Música cerrada la lanzaría: cada script comprueba antes que siga abierta.
    @Test func todosCompruebanQueMusicaSigaAbierta() {
        for script in all {
            #expect(script.contains(#"if application id "com.apple.Music" is running then"#))
            let guardIndex = script.range(of: "is running then")!.lowerBound
            let tellIndex = script.range(of: "tell application")!.lowerBound
            #expect(guardIndex < tellIndex)
            #expect(!script.contains("com.spotify.client"))
        }
    }

    /// Música viene con macOS: se compila cada script contra su diccionario real (compilar no
    /// abre la app).
    @Test func compilanContraElDiccionarioDeMusica() {
        for script in all {
            var error: NSDictionary?
            let compiled = NSAppleScript(source: script)?.compileAndReturnError(&error) ?? false
            #expect(compiled, "\(error ?? [:])\n\(script)")
        }
    }

    @Test func estadoSinCoercionATextoYParadaSinLeerLaPista() {
        let s = AppleMusicScripts.snapshot
        #expect(!s.contains("player state as string"))
        let stopped = s.range(of: #"if playerState is "stopped" then return"#)!.lowerBound
        let track = s.range(of: "current track")!.lowerBound
        #expect(stopped < track)
    }

    @Test func seekConPuntoDecimalYSinNegativos() {
        #expect(AppleMusicScripts.seek(to: 12.5).contains("set player position to 12.50"))
        #expect(AppleMusicScripts.seek(to: -3).contains("set player position to 0.00"))
    }

    /// Música da la duración en segundos y ninguna URL de portada.
    @Test func consultaEnSegundosYSinPortadaPorURL() {
        let sep = String(SpotifySnapshot.separator)
        let raw = ["playing", "12,5", "ABC123", "Canción", "Artista", "Álbum", "245,3", ""].joined(separator: sep)
        let snapshot = SpotifySnapshot.parse(raw, durationInMilliseconds: MusicService.appleMusic.durationInMilliseconds)
        #expect(snapshot?.state == .playing)
        #expect(snapshot?.position == 12.5)
        #expect(snapshot?.track?.duration == 245.3)
        #expect(snapshot?.track?.artworkURL == nil)
    }
}

@Suite struct MusicServiceTests {
    @Test func cadaServicioUsaSusScripts() {
        #expect(MusicService.spotify.scripts.snapshot == SpotifyScripts.snapshot)
        #expect(MusicService.spotify.scripts.artwork == nil)
        #expect(MusicService.appleMusic.scripts.snapshot == AppleMusicScripts.snapshot)
        #expect(MusicService.appleMusic.scripts.artwork == AppleMusicScripts.artwork)
        #expect(MusicService.appleMusic.scripts.seek(3).contains("com.apple.Music"))
    }

    @Test func sinValorGuardadoValenLosDos() {
        #expect(PlayerSource(stored: nil) == .both)
        #expect(PlayerSource(stored: "otra cosa") == .both)
        #expect(PlayerSource(stored: "none").services.isEmpty)
        #expect(PlayerSource(stored: "appleMusic").services == [.appleMusic])
        #expect(PlayerSource.both.services == [.spotify, .appleMusic])
    }
}

@Suite struct PlayerCardChooserTests {
    private func candidate(_ service: MusicService, _ availability: PlayerAvailability, playing: Bool = false,
                           track: Bool = false, started: TimeInterval? = nil) -> PlayerCardChooser.Candidate {
        .init(service: service, availability: availability, isPlaying: playing, hasTrack: track,
              startedPlaying: started.map(Date.init(timeIntervalSince1970:)))
    }

    @Test func cerradosODenegadosNoOcupanSitio() {
        let content = PlayerCardChooser.choose(
            [candidate(.spotify, .notRunning), candidate(.appleMusic, .denied)], previous: nil, inviteDismissed: false)
        #expect(content == .hidden)
        #expect(PlayerCardChooser.choose([], previous: .spotify, inviteDismissed: false) == .hidden)
    }

    @Test func invitacionSoloParaLosAbiertosSinPermiso() {
        let candidates = [candidate(.spotify, .notRunning), candidate(.appleMusic, .notConnected)]
        #expect(PlayerCardChooser.choose(candidates, previous: nil, inviteDismissed: false) == .invite([.appleMusic]))
    }

    @Test func invitacionDescartadaNoVuelve() {
        let candidates = [candidate(.spotify, .notConnected), candidate(.appleMusic, .notConnected)]
        #expect(PlayerCardChooser.choose(candidates, previous: nil, inviteDismissed: true) == .hidden)
    }

    /// Con un servicio ya conectado no se insiste con el otro.
    @Test func conectadoTapaLaInvitacion() {
        let candidates = [candidate(.spotify, .connected), candidate(.appleMusic, .notConnected)]
        #expect(PlayerCardChooser.choose(candidates, previous: nil, inviteDismissed: false) == .player(.spotify))
    }

    @Test func ganaElQueSuenaYSiSuenanLosDosElUltimo() {
        var candidates = [candidate(.spotify, .connected, track: true),
                          candidate(.appleMusic, .connected, playing: true, track: true, started: 10)]
        #expect(PlayerCardChooser.choose(candidates, previous: .spotify, inviteDismissed: false) == .player(.appleMusic))
        candidates[0] = candidate(.spotify, .connected, playing: true, track: true, started: 20)
        #expect(PlayerCardChooser.choose(candidates, previous: .appleMusic, inviteDismissed: false) == .player(.spotify))
    }

    @Test func enPausaSeQuedaElQueYaSeMostraba() {
        let candidates = [candidate(.spotify, .connected, track: true), candidate(.appleMusic, .connected, track: true)]
        #expect(PlayerCardChooser.choose(candidates, previous: .appleMusic, inviteDismissed: false) == .player(.appleMusic))
        #expect(PlayerCardChooser.choose(candidates, previous: nil, inviteDismissed: false) == .player(.spotify))
    }

    @Test func sinAnteriorPrefiereElQueTieneCancion() {
        let candidates = [candidate(.spotify, .connected), candidate(.appleMusic, .connected, track: true)]
        #expect(PlayerCardChooser.choose(candidates, previous: nil, inviteDismissed: false) == .player(.appleMusic))
    }
}
