import Foundation

/// Líneas de historial (scrollback) que guarda cada terminal.
///
/// SwiftTerm guarda 500 por defecto, poco para una sesión larga de Claude Code: lo que sale
/// del historial ya no se puede leer ni buscar con ⌘F.
public enum TerminalScrollback {
    /// Clave de UserDefaults con el número de líneas (Ajustes › Historial de la terminal).
    public static let key = "terminalScrollback"

    /// Opciones que ofrece Ajustes, de menor a mayor.
    public static let options = [1_000, 5_000, 10_000, 50_000]

    public static let defaultLines = 10_000

    /// El valor guardado si es una de las `options`; si falta o no lo es (un valor escrito a
    /// mano con `defaults write`), `defaultLines`.
    public static func resolve(stored: Int?) -> Int {
        guard let stored, options.contains(stored) else { return defaultLines }
        return stored
    }

    /// Texto de la opción en Ajustes: "10.000 líneas".
    public static func title(for lines: Int, locale: Locale = .current) -> String {
        lines.formatted(.number.locale(locale)) + " líneas"
    }
}
