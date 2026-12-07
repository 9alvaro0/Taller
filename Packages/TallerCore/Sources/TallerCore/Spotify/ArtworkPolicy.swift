import Foundation

/// Única excepción a la regla de "cero red" de Taller: la portada del disco que suena, y solo
/// desde los servidores de imágenes de Spotify. Ver
/// `docs/superpowers/specs/2026-12-07-reproductor-spotify-design.md` §6.4.
public enum ArtworkPolicy {
    /// Tamaño máximo de una portada descargada.
    public static let maxBytes = 2 * 1024 * 1024

    /// `true` solo para `https://scdn.co` o `https://*.scdn.co`, sin credenciales y en el puerto 443.
    public static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              let host = url.host?.lowercased()
        else { return false }
        return host == "scdn.co" || host.hasSuffix(".scdn.co")
    }
}
