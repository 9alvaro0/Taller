import Foundation

/// Imágenes que se pegan o arrastran a una terminal sin ser un fichero (la miniatura de una
/// captura, una imagen de un navegador, una imagen copiada). Claude Code no recibe imágenes
/// por la terminal, pero sí rutas: se guardan en PNG en una carpeta temporal propia y se pega
/// su ruta, que Claude Code adjunta como imagen.
///
/// Las de más de `maxAge` se borran al guardar otra. Solo escribe en `directory`.
public struct PastedImages: Sendable {
    public let directory: URL
    public let maxAge: TimeInterval

    public init(directory: URL, maxAge: TimeInterval = 7 * 24 * 3600) {
        self.directory = directory
        self.maxAge = maxAge
    }

    /// `$TMPDIR/Taller/imagenes`: macOS la vacía al reiniciar y no se mezcla con nada.
    public static var standard: PastedImages {
        PastedImages(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("Taller", isDirectory: true)
                .appendingPathComponent("imagenes", isDirectory: true)
        )
    }

    /// Guarda `png` con un nombre nuevo (`imagen-20261209-103149.png`, `…-2.png` si ya
    /// existe) y devuelve su URL. Antes borra las imágenes caducadas.
    public func save(png: Data, now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        removeExpired(now: now)
        let base = "imagen-\(Self.stamp(now))"
        var url = directory.appendingPathComponent("\(base).png")
        var n = 2
        while fm.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base)-\(n).png")
            n += 1
        }
        // withoutOverwriting: si otra terminal la crea a la vez, falla en vez de pisarla.
        try png.write(to: url, options: [.withoutOverwriting])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
    }

    /// Borra las imágenes de la carpeta modificadas hace más de `maxAge`. Solo toca ficheros
    /// `imagen-*.png`, por si alguien guardó otra cosa ahí.
    public func removeExpired(now: Date = Date()) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else {
            return
        }
        for item in items where item.lastPathComponent.hasPrefix("imagen-") && item.pathExtension == "png" {
            guard let values = try? item.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate,
                  now.timeIntervalSince(modified) > maxAge else { continue }
            try? fm.removeItem(at: item)
        }
    }

    static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    /// Texto que se pega en la terminal por estas rutas: separadas por un espacio y con un
    /// espacio al final. Solo se entrecomillan las que lo necesitan, para que Claude Code
    /// reconozca la ruta de una imagen tal cual (las de la carpeta temporal nunca lo necesitan).
    public static func pasteText(paths: [String]) -> String {
        paths.map { needsQuoting($0) ? ShellQuote.quote($0) : $0 }.joined(separator: " ") + " "
    }

    private static let plainPathCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+@%,:="
    )

    static func needsQuoting(_ path: String) -> Bool {
        path.isEmpty || path.unicodeScalars.contains { !plainPathCharacters.contains($0) }
    }
}
