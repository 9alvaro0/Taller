import Testing
@testable import TallerCore

@Suite struct SpotifyScriptsTests {
    private var all: [String] {
        [SpotifyScripts.snapshot, SpotifyScripts.position, SpotifyScripts.playPause,
         SpotifyScripts.next, SpotifyScripts.previous, SpotifyScripts.seek(to: 12.5)]
    }

    /// Un `tell` a Spotify cerrado lo lanzaría: cada script comprueba antes, en el momento, que
    /// siga abierto (cubre el cierre de Spotify entre la comprobación de la app y el script).
    @Test func todosComprubanQueSpotifySigaAbierto() {
        for script in all {
            #expect(script.contains(#"if application id "com.spotify.client" is running then"#))
            let guardIndex = script.range(of: "is running then")!.lowerBound
            let tellIndex = script.range(of: "tell application")!.lowerBound
            #expect(guardIndex < tellIndex)
        }
    }

    /// `texto & missing value` da una lista y rompe la salida: los campos pasan por `txt`.
    @Test func camposDeLaPistaToleranMissingValue() {
        let s = SpotifyScripts.snapshot
        #expect(s.contains("if v is missing value then return \"\""))
        for field in ["id of trk", "name of trk", "artist of trk", "album of trk", "duration of trk", "artwork url of trk"] {
            #expect(s.contains("my txt(\(field))"))
        }
    }

    /// Ejecutado con `NSAppleScript`/`osascript`, `player state as string` devuelve el código
    /// crudo («constant ****kPSp»): el estado se traduce comparando con las constantes.
    @Test func estadoSinCoercionATexto() {
        let s = SpotifyScripts.snapshot
        #expect(!s.contains("player state as string"))
        #expect(s.contains("if player state is playing then"))
        #expect(s.contains("else if player state is paused then"))
    }

    @Test func seekConPuntoDecimalYSinNegativos() {
        #expect(SpotifyScripts.seek(to: 12.5).contains("set player position to 12.50"))
        #expect(SpotifyScripts.seek(to: -3).contains("set player position to 0.00"))
    }
}
