import Foundation

/// Una ruta de fichero citada en la salida de la terminal (`Sources/App.swift:42:7`), separada en
/// ruta, línea y columna.
///
/// La vista de terminal detecta el texto del enlace con una gramática amplia: puede traer
/// puntuación final (`App.swift:42.`), un trozo de la frase que sigue o el prefijo `a/` `b/` de
/// un diff. Por eso un texto da varias lecturas (`candidates(from:)`), de la más literal a la más
/// recortada, y vale la primera cuya ruta existe (`resolve`). Nada de esto toca el disco: quien
/// llama dice qué existe.
public struct TerminalLink: Equatable, Sendable {
    /// La ruta tal como venía en el texto: absoluta, relativa o con `~`.
    public var path: String
    /// Línea (desde 1), si el texto la traía.
    public var line: Int?
    /// Columna (desde 1), si el texto la traía. Nunca sin `line`.
    public var column: Int?

    public init(path: String, line: Int? = nil, column: Int? = nil) {
        self.path = path
        self.line = line
        self.column = column
    }

    /// Una lectura cuya ruta existe, ya absoluta.
    public struct Resolved: Equatable, Sendable {
        public var path: String
        public var line: Int?
        public var column: Int?

        public init(path: String, line: Int? = nil, column: Int? = nil) {
            self.path = path
            self.line = line
            self.column = column
        }
    }

    // MARK: Qué es una ruta

    /// `false` para lo que no se trata como ruta local: vacío, con caracteres de control, con
    /// forma de URL (`https://…`, `mailto:…`, `tel:555`), de ruta de Windows (`C:\…`, cualquier
    /// `\`) o de red (`//servidor/…`). `Makefile:12` y `main.swift:12:4` sí son rutas, aunque
    /// tengan forma de `esquema:resto`.
    public static func isLocalPath(_ text: String) -> Bool {
        guard !text.isEmpty, !text.hasPrefix("//"), !text.contains("\\") else { return false }
        guard !text.unicodeScalars.contains(where: { $0.value < 0x20 || (0x7F...0x9F).contains($0.value) }) else {
            return false
        }
        guard let match = text.firstMatch(of: /^([A-Za-z][A-Za-z0-9+.\-]*):(.?)/) else { return true }
        let scheme = match.1.lowercased()
        // Una letra y dos puntos es una unidad de Windows; los esquemas cuyo destino son solo
        // cifras siguen siendo URL (`tel:5551234`).
        if scheme.count == 1 || numericSchemes.contains(scheme) { return false }
        // `nombre:12…` es un fichero con su línea; cualquier otro `esquema:resto` es una URL.
        return match.2.first?.isASCII == true && match.2.first?.isNumber == true
    }

    static let numericSchemes: Set<String> = ["tel", "sms", "facetime", "facetime-audio", "callto", "fax"]

    // MARK: Lecturas

    /// Las lecturas posibles de `text`, de la más literal a la más recortada, sin repetir. Vacío
    /// si `text` no es una ruta local (`isLocalPath`).
    ///
    /// Para cada recorte del texto (entero; sin la puntuación final; cortado en cada espacio, del
    /// último al primero) se prueba primero el recorte entero como ruta (un fichero se puede
    /// llamar `a:1`) y luego sin su sufijo `:línea`, `:línea:columna` o `:línea-línea`. Al final,
    /// lo mismo sin el prefijo `a/` o `b/` de un diff de git.
    public static func candidates(from text: String) -> [TerminalLink] {
        guard isLocalPath(text) else { return [] }
        var result: [TerminalLink] = []
        func add(_ link: TerminalLink) {
            if !link.path.isEmpty, !result.contains(link) { result.append(link) }
        }

        var cuts: [String] = []
        var cut = Substring(text)
        while true {
            let trimmed = trimmingTrailingPunctuation(cut)
            for piece in [String(cut), trimmed] where !piece.isEmpty && !cuts.contains(piece) {
                cuts.append(piece)
            }
            guard let space = cut.lastIndex(of: " ") else { break }
            cut = cut[..<space]
        }

        for piece in cuts {
            add(TerminalLink(path: piece))
            if let located = splittingLocation(piece) { add(located) }
        }
        for link in result {
            for prefix in ["a/", "b/"] where link.path.hasPrefix(prefix) {
                add(TerminalLink(path: String(link.path.dropFirst(prefix.count)), line: link.line, column: link.column))
            }
        }
        return result
    }

    /// Sin los signos de puntuación con los que acaba una frase, no una ruta.
    private static func trimmingTrailingPunctuation(_ text: Substring) -> String {
        var text = text
        while let last = text.last, ".,;:!?".contains(last) {
            text = text.dropLast()
        }
        return String(text)
    }

    /// `App.swift:42:7` → ruta `App.swift`, línea 42, columna 7. `nil` si no acaba en una posición
    /// válida (línea y columna desde 1).
    private static func splittingLocation(_ text: String) -> TerminalLink? {
        guard let match = text.wholeMatch(of: /(.+?):([0-9]{1,9})(?::([0-9]{1,9})|-[0-9]{1,9})?/),
              let line = Int(match.2), line >= 1 else { return nil }
        var column: Int?
        if let text = match.3 {
            guard let value = Int(text), value >= 1 else { return nil }
            column = value
        }
        return TerminalLink(path: String(match.1), line: line, column: column)
    }

    // MARK: Resolver

    /// La ruta absoluta y normalizada (sin `.`, `..` ni barras repetidas): `~` y `~/…` cuelgan de
    /// `homeDirectory`, las relativas de `baseDirectory`. `nil` para `~usuario/…` o si
    /// `baseDirectory` no es absoluta y hace falta.
    public func absolutePath(baseDirectory: String, homeDirectory: String) -> String? {
        let full: String
        if path == "~" {
            full = homeDirectory
        } else if path.hasPrefix("~/") {
            full = homeDirectory + "/" + path.dropFirst(2)
        } else if path.hasPrefix("~") {
            return nil
        } else if path.hasPrefix("/") {
            full = path
        } else {
            full = baseDirectory + "/" + path
        }
        guard full.hasPrefix("/") else { return nil }
        var components: [Substring] = []
        for component in full.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..": components.popLast()
            default: components.append(component)
            }
        }
        return "/" + components.joined(separator: "/")
    }

    /// La primera lectura de `text` cuya ruta existe, probando cada lectura contra las carpetas de
    /// `baseDirectories` en orden. `nil` si ninguna existe o `text` no es una ruta local.
    public static func resolve(
        _ text: String,
        baseDirectories: [String],
        homeDirectory: String,
        exists: (String) -> Bool
    ) -> Resolved? {
        for link in candidates(from: text) {
            // Una ruta absoluta o con `~` no depende de la carpeta: se prueba una sola vez.
            let rooted = link.path.hasPrefix("/") || link.path.hasPrefix("~")
            for base in rooted ? [""] : baseDirectories {
                guard let path = link.absolutePath(baseDirectory: base, homeDirectory: homeDirectory),
                      exists(path) else { continue }
                return Resolved(path: path, line: link.line, column: link.column)
            }
        }
        return nil
    }

    // MARK: Carpeta de la shell (OSC 7)

    /// Lo que dice la shell de su carpeta actual con OSC 7.
    public enum ShellDirectory: Equatable, Sendable {
        /// No lo ha dicho, o no se entiende.
        case unknown
        /// Una carpeta de esta máquina.
        case local(String)
        /// Una carpeta de otra máquina (ssh): las rutas de la salida no son ficheros de aquí.
        case remote
    }

    /// Interpreta el valor de OSC 7: `file://máquina/ruta` o una ruta absoluta. `hostName` es el
    /// nombre de esta máquina; se compara sin mayúsculas y sin el sufijo `.local`.
    public static func shellDirectory(reported value: String?, hostName: String) -> ShellDirectory {
        guard let value, !value.isEmpty else { return .unknown }
        if value.hasPrefix("/") { return .local(value) }
        guard let url = URL(string: value), url.scheme?.lowercased() == "file", !url.path.isEmpty else {
            return .unknown
        }
        func short(_ name: String) -> String {
            let name = name.lowercased()
            return name.hasSuffix(".local") ? String(name.dropLast(6)) : name
        }
        if let host = url.host, !host.isEmpty, host.lowercased() != "localhost", short(host) != short(hostName) {
            return .remote
        }
        return .local(url.path)
    }
}
