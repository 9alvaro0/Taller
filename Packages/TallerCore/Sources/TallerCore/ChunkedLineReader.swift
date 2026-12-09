import Foundation

/// Lee las líneas completas de un fichero JSON Lines a trozos de tamaño fijo, sin cargar de golpe
/// todo lo pendiente. Solo entrega las líneas que pasan un filtro por bytes; el resto ni se copia.
///
/// Memoria: como mucho un trozo recién leído más un trozo de línea arrastrada del anterior. Una
/// línea más larga que un trozo no se acumula: se sigue leyendo hasta su salto de línea mirando
/// solo si aparecen los marcadores del filtro y, si pasa el filtro, se relee entera de una vez
/// (esa es la única lectura que puede superar el tamaño de trozo, y solo para líneas que se usan).
enum ChunkedLineReader {
    /// 256 KiB. Las líneas de un transcript suelen ir de cientos de bytes a decenas de KiB, así
    /// que un trozo lleva muchas líneas (pocas llamadas al sistema) y casi ninguna línea necesita
    /// el camino de «línea larga»; el pico queda por debajo de 1 MiB sea cual sea el tamaño del
    /// fichero. Es el mismo orden que `ConversationHistory.tailBytes`.
    static let defaultChunkSize = 256 * 1024

    /// Filtro barato previo a decodificar JSON: una línea pasa si contiene todos los marcadores
    /// de alguno de los grupos.
    struct Filter: Sendable {
        let groups: [[Data]]
        /// Bytes del final de un trozo que hay que conservar para ver un marcador partido en dos.
        let overlap: Int

        init(groups: [[Data]]) {
            self.groups = groups
            overlap = max(0, (groups.joined().map(\.count).max() ?? 1) - 1)
        }

        /// Escapes `\u00XX` de las letras minúsculas ASCII. JSON permite escribir `"usage"` como
        /// `"usage"`; Claude Code no lo hace, pero una línea con alguno de estos escapes se
        /// deja pasar para que el filtro nunca descarte algo que el decodificador sí entendería.
        static let escapedLetters = [Data(#"\u006"#.utf8), Data(#"\u007"#.utf8)]

        func matches(_ line: Data) -> Bool {
            groups.contains { $0.allSatisfy { ChunkedLineReader.contains(line, $0) } }
        }
    }

    struct Result: Equatable {
        /// Posición justo después del último salto de línea visto: desde aquí se sigue la próxima vez.
        var lineEnd: UInt64
        /// Hasta dónde se llegó a leer (incluye una última línea aún sin terminar).
        var scannedEnd: UInt64
        /// Mayor bloque de bytes pedido o retenido: lecturas de trozo y línea arrastrada. No cuenta
        /// la relectura de una línea larga que pasa el filtro (`largestLine`).
        var largestBuffer = 0
        /// Mayor línea larga releída entera por pasar el filtro.
        var largestLine = 0
    }

    /// Recorre `[start, end)` y llama a `onLine` con cada línea completa no vacía que pasa el
    /// filtro (sin el salto de línea). Una última línea sin `\n` no se entrega: queda después de
    /// `lineEnd` y se volverá a leer cuando esté terminada.
    static func read(_ handle: FileHandle, from start: UInt64, to end: UInt64,
                     chunkSize: Int = defaultChunkSize, filter: Filter,
                     onLine: (Data) -> Void) -> Result {
        let chunkSize = max(1, chunkSize)
        var result = Result(lineEnd: start, scannedEnd: start)
        var position = start
        var lineStart = start
        /// Principio de una línea que cruza de un trozo al siguiente (como mucho `chunkSize` bytes).
        var carry = Data()
        /// Estado de una línea más larga que un trozo: no se guarda, solo qué marcadores lleva.
        var long: LongLine?

        // `FileHandle.read` devuelve datos autoliberados: sin un pool por trozo se acumularían
        // todos hasta salir de la función y la lectura dejaría de estar acotada.
        var more = true
        while more, position < end {
            more = autoreleasepool { () -> Bool in
                let wanted = Int(min(UInt64(chunkSize), end - position))
                guard (try? handle.seek(toOffset: position)) != nil,
                      let chunk = try? handle.read(upToCount: wanted), !chunk.isEmpty else { return false }
                result.largestBuffer = max(result.largestBuffer, wanted)
                let chunkStart = position
                position += UInt64(chunk.count)

                var index = chunk.startIndex
                while let newline = nextNewline(in: chunk, from: index) {
                    let segment = chunk[index..<newline]
                    let newlineOffset = chunkStart + UInt64(newline - chunk.startIndex)
                    if var state = long {
                        state.scan(segment, filter: filter)
                        if state.matches(filter) {
                            let length = Int(newlineOffset - lineStart)
                            if (try? handle.seek(toOffset: lineStart)) != nil,
                               let line = try? handle.read(upToCount: length), line.count == length {
                                result.largestLine = max(result.largestLine, length)
                                onLine(line)
                            }
                        }
                        long = nil
                    } else if carry.isEmpty {
                        if !segment.isEmpty, filter.matches(segment) { onLine(segment) }
                    } else {
                        carry.append(segment)
                        if filter.matches(carry) { onLine(carry) }
                        carry = Data()
                    }
                    index = newline + 1
                    lineStart = newlineOffset + 1
                    result.lineEnd = lineStart
                }

                let rest = chunk[index...]
                if long != nil {
                    long?.scan(rest, filter: filter)
                } else if carry.count + rest.count > chunkSize {
                    var state = LongLine(filter: filter)
                    state.scan(carry, filter: filter)
                    state.scan(rest, filter: filter)
                    long = state
                    carry = Data()
                } else {
                    carry.append(rest)
                    result.largestBuffer = max(result.largestBuffer, carry.count)
                }
                return true
            }
        }
        result.scannedEnd = position
        return result
    }

    /// Marcadores vistos en una línea que no se guarda en memoria.
    private struct LongLine {
        /// Un valor por marcador, en el orden de `filter.groups` aplanado.
        var found: [Bool]
        /// Últimos `filter.overlap` bytes vistos, por si un marcador cae entre dos trozos.
        var edge = Data()

        init(filter: Filter) {
            found = Array(repeating: false, count: filter.groups.joined().count)
        }

        func matches(_ filter: Filter) -> Bool {
            var index = 0
            for group in filter.groups {
                let range = index..<(index + group.count)
                index = range.upperBound
                if found[range].allSatisfy({ $0 }) { return true }
            }
            return false
        }

        mutating func scan(_ piece: Data, filter: Filter) {
            guard !piece.isEmpty else { return }
            let joint = edge + piece.prefix(filter.overlap)
            for (index, marker) in filter.groups.joined().enumerated() where !found[index] {
                found[index] = ChunkedLineReader.contains(joint, marker) || ChunkedLineReader.contains(piece, marker)
            }
            edge = Data((piece.count >= filter.overlap ? piece : edge + piece).suffix(filter.overlap))
        }
    }

    static func contains(_ haystack: Data, _ needle: Data) -> Bool {
        haystack.withUnsafeBytes { h in
            needle.withUnsafeBytes { n in
                guard let hBase = h.baseAddress, let nBase = n.baseAddress else { return false }
                return memmem(hBase, h.count, nBase, n.count) != nil
            }
        }
    }

    private static func nextNewline(in chunk: Data, from index: Data.Index) -> Data.Index? {
        guard index < chunk.endIndex else { return nil }
        let skip = index - chunk.startIndex
        return chunk.withUnsafeBytes { bytes -> Data.Index? in
            guard let base = bytes.baseAddress,
                  let hit = memchr(base + skip, 0x0A, bytes.count - skip) else { return nil }
            return chunk.startIndex + (UnsafeRawPointer(hit) - base)
        }
    }
}
