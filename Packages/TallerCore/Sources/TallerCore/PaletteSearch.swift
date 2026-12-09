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

    /// Fila que sigue resaltada cuando la lista cambia sola (sin que el usuario escriba ni se mueva).
    ///
    /// - Si `current` sigue en `now`, se queda: da igual cuántas filas aparezcan o desaparezcan
    ///   alrededor.
    /// - Si desapareció, pasa a la vecina más cercana de `previous` que siga en `now` y cumpla
    ///   `canFallBack` (a igual distancia, la de debajo, que es la que ocupa su hueco); si no queda
    ///   ninguna, a la primera de `now` que lo cumpla.
    /// - Si tampoco hay, `nil`: mejor sin resaltado que un ↵ sobre algo que el usuario no eligió.
    ///
    /// `canFallBack` deja fuera las filas a las que no se debe llegar sin querer (las que envían
    /// algo a la conversación). No afecta a la fila que el usuario ya tenía resaltada.
    public static func retainedSelection(
        current: String?,
        previous: [String],
        now: [String],
        canFallBack: (String) -> Bool
    ) -> String? {
        guard let current else { return nil }
        if now.contains(current) { return current }
        let surviving = Set(now)
        func eligible(_ id: String) -> Bool { surviving.contains(id) && canFallBack(id) }
        if let position = previous.firstIndex(of: current) {
            for distance in 1..<max(previous.count, 2) {
                let below = position + distance, above = position - distance
                if below < previous.count, eligible(previous[below]) { return previous[below] }
                if above >= 0, eligible(previous[above]) { return previous[above] }
            }
        }
        return now.first(where: canFallBack)
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
