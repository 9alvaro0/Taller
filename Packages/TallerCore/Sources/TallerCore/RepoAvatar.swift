import Foundation

public enum RepoAvatar {
    /// Iniciales en mayúsculas: dividir por `-`, `_`, espacio y minúscula→mayúscula.
    public static func initials(_ name: String) -> String {
        var words: [String] = []
        var current = ""
        var prev: Character?
        for ch in name {
            if ch == "-" || ch == "_" || ch == " " {
                if !current.isEmpty { words.append(current); current = "" }
            } else {
                if let p = prev, p.isLowercase, ch.isUppercase, !current.isEmpty {
                    words.append(current); current = ""
                }
                current.append(ch)
            }
            prev = ch
        }
        if !current.isEmpty { words.append(current) }
        let result: String
        if words.count >= 2 {
            result = String(words[0].prefix(1)) + String(words[1].prefix(1))
        } else {
            result = String((words.first ?? "").prefix(2))
        }
        return result.uppercased()
    }

    /// FNV-1a de 32 bits sobre los bytes UTF-8, módulo 6.
    public static func paletteIndex(_ name: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in name.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return Int(hash % 6)
    }
}
