import Foundation

/// Cómo pedirle a un editor que abra un fichero en una línea.
///
/// Abrir un fichero con su aplicación por defecto no lleva la línea. Para los editores de los
/// que se conoce un mecanismo documentado, `plan` da la URL o la orden que sí la lleva; para los
/// demás devuelve `nil` y el fichero se abre sin más. Aquí no se abre nada: solo se decide.
///
/// El editor se reconoce por los esquemas de URL que declara en su `Info.plist`
/// (`CFBundleURLSchemes`), no por una lista de identificadores: así valen las variantes de cada
/// editor (estable, Insiders, Preview…) sin tener que conocerlas, y la URL se entrega a esa
/// aplicación en concreto, no a quien el sistema tenga asociado al esquema.
public enum EditorOpener {
    /// Lo que se sabe de la aplicación que abriría el fichero.
    public struct App: Equatable, Sendable {
        public var bundleIdentifier: String?
        /// Esquemas de URL que declara, en minúsculas.
        public var urlSchemes: Set<String>

        public init(bundleIdentifier: String?, urlSchemes: Set<String> = []) {
            self.bundleIdentifier = bundleIdentifier
            self.urlSchemes = Set(urlSchemes.map { $0.lowercased() })
        }
    }

    public enum Plan: Equatable, Sendable {
        /// Abrir esta URL con la aplicación.
        case url(URL)
        /// Ejecutar esta herramienta del sistema (ruta absoluta fija) con estos argumentos.
        case tool(executable: String, arguments: [String])
    }

    /// Esquemas de VS Code y de los editores hechos sobre su código, que heredan su manejador
    /// `esquema://file/ruta:línea:columna`.
    /// - `vscode`, `vscode-insiders`: https://code.visualstudio.com/docs/configure/command-line
    /// - `vscodium`, `vscodium-insiders`: mismo código; el esquema, en `prepare_vscode.sh` de
    ///   https://github.com/VSCodium/vscodium
    /// - `cursor`: el esquema y el mismo manejador están en la aplicación (3.29); su documentación
    ///   no lo recoge.
    static let vscodeSchemes = ["vscode", "vscode-insiders", "vscodium", "vscodium-insiders", "cursor"]

    /// `zed://file/ruta:línea:columna`: `crates/zed/src/zed/open_listener.rs` de
    /// https://github.com/zed-industries/zed
    static let zedScheme = "zed"

    /// `idea://open?file=ruta&line=línea` de los IDE de JetBrains y Android Studio:
    /// `CommandLineProcessor.kt` de https://github.com/JetBrains/intellij-community. La columna no
    /// se envía: el código la trata distinto que la línea y no está documentada.
    static let jetBrainsScheme = "idea"

    static let xcodeBundleIdentifier = "com.apple.dt.Xcode"
    /// `xed --line N fichero` (`man xed`). Es de macOS, no de Xcode: abre el Xcode seleccionado
    /// con `xcode-select`. No admite columna.
    static let xedPath = "/usr/bin/xed"

    /// Cómo abrir `path` (absoluta) en `line` con `app`. `nil` si no hay línea, la ruta no es
    /// absoluta o no se conoce un mecanismo para esa aplicación: se abre el fichero sin más.
    public static func plan(for app: App, path: String, line: Int?, column: Int? = nil) -> Plan? {
        guard let line, line >= 1, path.hasPrefix("/") else { return nil }
        let column = column.flatMap { $0 >= 1 ? $0 : nil }

        if app.bundleIdentifier == xcodeBundleIdentifier {
            return .tool(executable: xedPath, arguments: ["--line", String(line), path])
        }
        if let scheme = vscodeSchemes.first(where: app.urlSchemes.contains)
            ?? (app.urlSchemes.contains(zedScheme) ? zedScheme : nil) {
            return fileURL(scheme: scheme, path: path, line: line, column: column).map(Plan.url)
        }
        if app.urlSchemes.contains(jetBrainsScheme) {
            let file = path.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? path
            return URL(string: "\(jetBrainsScheme)://open?file=\(file)&line=\(line)").map(Plan.url)
        }
        return nil
    }

    /// `esquema://file/ruta:línea[:columna]`, con la ruta codificada.
    private static func fileURL(scheme: String, path: String, line: Int, column: Int?) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "file"
        components.path = path + ":\(line)" + (column.map { ":\($0)" } ?? "")
        return components.url
    }

    /// Lo que puede ir sin codificar en el valor de un parámetro: ni `&`, ni `=`, ni `+` (que
    /// quien lo lee puede tomar por un espacio).
    private static let queryValueAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")
}
