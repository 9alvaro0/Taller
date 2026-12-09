import Foundation

/// Fuentes AppleScript que el puente de la app ejecuta contra Música (Apple Music).
///
/// Igual que `SpotifyScripts`: todas comprueban en el momento que la app sigue abierta, porque un
/// `tell` a una app cerrada la lanzaría. La consulta usa el mismo formato que
/// `SpotifySnapshot.parse`, con la duración en segundos y sin URL de portada: Música no da una
/// URL, sino los bytes de la imagen (`artwork`), así que aquí no hay tráfico de red.
public enum AppleMusicScripts {
    private static let app = #"application id "com.apple.Music""#

    private static func guarded(_ body: String, handlers: String = "") -> String {
        """
        \(handlers)
        if \(app) is running then
        \(body)
        end if
        """
    }

    /// Avance y retroceso rápidos cuentan como "sonando". Parada, `current track` y
    /// `player position` fallan o valen `missing value`: se corta antes de leerlos.
    public static let snapshot = guarded("""
        set sep to character id 31
        tell \(app)
            if player state is paused then
                set playerState to "paused"
            else if player state is stopped then
                set playerState to "stopped"
            else
                set playerState to "playing"
            end if
            if playerState is "stopped" then return playerState & sep & "0"
            set pos to my txt(player position)
            if pos is "" then set pos to "0"
            try
                set trk to current track
                set trackID to my txt(persistent ID of trk)
                set trackName to my txt(name of trk)
                set trackArtist to my txt(artist of trk)
                set trackAlbum to my txt(album of trk)
                set trackDuration to my txt(duration of trk)
            on error
                return "stopped" & sep & "0"
            end try
            if trackID is "" then set trackID to trackName & "/" & trackArtist
            return playerState & sep & pos & sep & trackID & sep & trackName & sep & ¬
                trackArtist & sep & trackAlbum & sep & trackDuration & sep & ""
        end tell
        """, handlers: """
        on txt(v)
            if v is missing value then return ""
            return v as text
        end txt
        """)

    public static let position = guarded("""
        tell \(app)
            set pos to player position
            if pos is missing value then return "0"
            return pos as string
        end tell
        """)

    /// Bytes de la portada de la pista actual, tal cual los guarda Música (JPEG o PNG). No
    /// devuelve nada si la pista no tiene (pasa con algunas de streaming que no están en la
    /// biblioteca).
    public static let artwork = guarded("""
        tell \(app)
            try
                return raw data of artwork 1 of current track
            end try
        end tell
        """)

    public static let playPause = guarded("tell \(app) to playpause")
    public static let next = guarded("tell \(app) to next track")
    public static let previous = guarded("tell \(app) to previous track")

    /// Segundos con punto decimal fijo, sea cual sea el idioma del sistema.
    public static func seek(to seconds: Double) -> String {
        let value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(seconds, 0))
        return guarded("tell \(app) to set player position to " + value)
    }
}
