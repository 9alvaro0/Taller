import Foundation

/// Entrecomillado para la shell, compartido por la app y `TallerCore`.
public enum ShellQuote {
    /// Comillas simples POSIX: el texto va literal (sin expandir `$`, `` ` ``, `*`, `~`…) y
    /// cada comilla simple interna pasa a `'\''`.
    public static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
