import Foundation

/// Fuentes AppleScript que el puente de la app ejecuta contra Spotify.
///
/// Todas empiezan comprobando en el momento que Spotify sigue abierto: un `tell` a una app
/// cerrada la lanzaría, y entre la comprobación de la app y el script Spotify puede haberse cerrado
/// (por ejemplo, con ⌘Q mientras sonaba). Si está cerrado, el script no devuelve nada.
public enum SpotifyScripts {
    private static func guarded(_ body: String, handlers: String = "") -> String {
        """
        \(handlers)
        if application id "com.spotify.client" is running then
        \(body)
        end if
        """
    }

    /// Consulta completa en el formato de `SpotifySnapshot.parse`. Los campos de la pista pasan
    /// por `txt`: `texto & missing value` (anuncios, pistas locales) daría una lista, no texto.
    /// El estado se compara con las constantes: fuera del Editor de Scripts, `player state as
    /// string` devuelve el código crudo («constant ****kPSp»).
    public static let snapshot = guarded("""
        set sep to character id 31
        tell application id "com.spotify.client"
            if player state is playing then
                set playerState to "playing"
            else if player state is paused then
                set playerState to "paused"
            else
                set playerState to "stopped"
            end if
            set pos to player position as string
            if playerState is "stopped" then return playerState & sep & pos
            set trk to current track
            return playerState & sep & pos & sep & my txt(id of trk) & sep & my txt(name of trk) & sep & ¬
                my txt(artist of trk) & sep & my txt(album of trk) & sep & my txt(duration of trk) & sep & ¬
                my txt(artwork url of trk)
        end tell
        """, handlers: """
        on txt(v)
            if v is missing value then return ""
            return v as text
        end txt
        """)

    public static let position = guarded("""
        tell application id "com.spotify.client" to return player position as string
        """)

    public static let playPause = guarded(#"tell application id "com.spotify.client" to playpause"#)
    public static let next = guarded(#"tell application id "com.spotify.client" to next track"#)
    public static let previous = guarded(#"tell application id "com.spotify.client" to previous track"#)

    /// Segundos con punto decimal fijo, sea cual sea el idioma del sistema.
    public static func seek(to seconds: Double) -> String {
        let value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(seconds, 0))
        return guarded(#"tell application id "com.spotify.client" to set player position to "# + value)
    }
}
