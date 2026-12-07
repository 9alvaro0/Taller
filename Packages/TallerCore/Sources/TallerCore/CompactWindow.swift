import Foundation

/// Ventana sobre la que Claude Code mide el % de contexto (el `used_percentage` de su statusline
/// y `/context`): la de auto-compactado, si está configurada. Se lee de los ajustes del usuario
/// (`~/.claude/settings.json`), solo lectura.
///
/// Orden: `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, `modelSettings[<modelo>].autoCompactWindow` y
/// `autoCompactWindow` de primer nivel. Valores por debajo de 100 000 o `"auto"` no cuentan.
public enum CompactWindow {
    public static let minimum = 100_000

    public static var userSettingsURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/settings.json")
    }

    public static func resolve(settings: Data?, model: String?, environment: [String: String]) -> Int? {
        if let raw = environment["CLAUDE_CODE_AUTO_COMPACT_WINDOW"], let value = Int(raw), value >= minimum {
            return value
        }
        guard let settings,
              let json = (try? JSONSerialization.jsonObject(with: settings)) as? [String: Any] else { return nil }
        if let model, let perModel = json["modelSettings"] as? [String: Any] {
            let canonical = canonicalModel(model)
            for (key, value) in perModel where canonicalModel(key) == canonical {
                if let window = number((value as? [String: Any])?["autoCompactWindow"]) { return window }
            }
        }
        return number(json["autoCompactWindow"])
    }

    /// `claude-opus-5-5[1m]`, `anthropic.claude-opus-5-5`, `claude-opus-4-5@20251101` o
    /// `claude-opus-4-5-20251101` → `claude-opus-4-5`.
    static func canonicalModel(_ model: String) -> String {
        var m = model.lowercased()
        if let bracket = m.firstIndex(of: "[") { m = String(m[..<bracket]) }
        if let at = m.firstIndex(of: "@") { m = String(m[..<at]) }
        if let claude = m.range(of: "claude-") { m = String(m[claude.lowerBound...]) }
        if let range = m.range(of: #"-\d{8}$"#, options: .regularExpression) { m.removeSubrange(range) }
        return m
    }

    private static func number(_ value: Any?) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let int = n.intValue
        return int >= minimum ? int : nil
    }
}
