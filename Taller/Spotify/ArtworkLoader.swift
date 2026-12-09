// EXCEPCIÓN DE RED. Taller no hace tráfico de red propio salvo aquí: la portada del disco que
// suena en Spotify, y solo desde sus servidores de imágenes (`i.scdn.co`, `*.scdn.co`; ver
// `ArtworkPolicy`). Sin cookies, sin caché en disco, sin credenciales, sin cabeceras propias y
// con un tamaño máximo. La aprobó el usuario; está documentada en el README y en
// docs/superpowers/specs/2026-12-07-reproductor-spotify-design.md §6.4.

import AppKit
import TallerCore

/// Portada descargada y su color dominante.
struct Artwork: @unchecked Sendable {
    let image: NSImage
    let dominant: RGB?
}

/// Descarga portadas de Spotify con caché en memoria.
actor ArtworkLoader {
    private let session: URLSession
    private let cache = NSCache<NSURL, ArtworkBox>()
    private var inFlight: [URL: Task<Artwork?, Never>] = [:]

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config)
        cache.countLimit = 20
    }

    /// `nil` si el host no está permitido o la descarga falla (la tarjeta usa una portada neutra).
    func load(_ url: URL) async -> Artwork? {
        guard ArtworkPolicy.allows(url) else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached.artwork }
        if let running = inFlight[url] { return await running.value }
        let task = Task { [session] in await Self.download(url, session: session) }
        inFlight[url] = task
        let artwork = await task.value
        inFlight[url] = nil
        if let artwork { cache.setObject(ArtworkBox(artwork), forKey: url as NSURL) }
        return artwork
    }

    private static func download(_ url: URL, session: URLSession) async -> Artwork? {
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: RedirectGuard())
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.expectedContentLength <= Int64(ArtworkPolicy.maxBytes)
            else {
                bytes.task.cancel()
                return nil
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > ArtworkPolicy.maxBytes {
                    bytes.task.cancel()
                    return nil
                }
            }
            guard let image = NSImage(data: data) else { return nil }
            return Artwork(image: image, dominant: dominantColor(of: image))
        } catch {
            AppLog.error("No se pudo descargar la portada: \(error.localizedDescription)", category: "Spotify")
            return nil
        }
    }

    /// Portada que la app de música entrega en local (Apple Music): no pasa por la red.
    nonisolated static func local(_ data: Data) -> Artwork? {
        guard let image = NSImage(data: data) else { return nil }
        return Artwork(image: image, dominant: dominantColor(of: image))
    }

    /// Reduce la imagen a 32×32 y calcula el color dominante en local.
    static func dominantColor(of image: NSImage) -> RGB? {
        let side = 32
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let raw = context.data else { return nil }
        let bytes = Array(UnsafeBufferPointer(start: raw.assumingMemoryBound(to: UInt8.self), count: side * side * 4))
        return DominantColor.from(rgba: bytes, width: side, height: side)
    }
}

/// `NSCache` necesita una clase.
private final class ArtworkBox {
    let artwork: Artwork
    init(_ artwork: Artwork) { self.artwork = artwork }
}

/// Solo sigue redirecciones que sigan dentro de la lista blanca.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, ArtworkPolicy.allows(url) else { return nil }
        return request
    }
}
