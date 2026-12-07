import Foundation

/// Órdenes y prompts que ⌘K puede enviar a la sesión con foco.
public enum QuickPrompts {
    /// Clave de UserDefaults con los prompts del usuario, uno por línea.
    public static let key = "quickPrompts"

    /// Órdenes de Claude Code que siempre se ofrecen.
    public static let builtIn: [(command: String, title: String)] = [
        ("/compact", "Compactar la conversación"),
        ("/clear", "Empezar conversación nueva"),
        ("/cost", "Ver el coste de la sesión"),
    ]

    /// Prompts del usuario: una línea cada uno, sin espacios sobrantes ni caracteres de
    /// control, sin vacíos ni repetidos (también los que coinciden con las órdenes fijas).
    public static func parse(_ raw: String) -> [String] {
        var seen = Set(builtIn.map(\.command))
        var result: [String] = []
        for line in raw.split(whereSeparator: \.isNewline) {
            let clean = String(String.UnicodeScalarView(line.unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0)
            })).trimmingCharacters(in: .whitespaces)
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    /// Lo que se escribe en la terminal: Ctrl-U (borra lo que hubiera a medio escribir), el
    /// texto sin caracteres de control y ↵.
    public static func keystrokes(for prompt: String) -> String {
        let clean = String(String.UnicodeScalarView(prompt.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        }))
        return "\u{15}" + clean + "\r"
    }
}
