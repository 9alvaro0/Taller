import Foundation

/// Lógica pura del buscador ⌘K: filtrado por texto y navegación con ↑↓.
public enum PaletteSearch {
    /// `true` si cada palabra de `query` aparece en alguno de los campos, sin
    /// distinguir mayúsculas ni acentos. Una búsqueda vacía coincide con todo.
    public static func matches(_ query: String, fields: [String]) -> Bool {
        let tokens = normalize(query).split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return true }
        let haystack = fields.map(normalize)
        return tokens.allSatisfy { token in haystack.contains { $0.contains(token) } }
    }

    /// Índice tras mover `delta` posiciones, acotado a `0..<count`. `nil` si no hay elementos.
    public static func step(from current: Int?, by delta: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current else { return delta >= 0 ? 0 : count - 1 }
        return min(max(current + delta, 0), count - 1)
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
