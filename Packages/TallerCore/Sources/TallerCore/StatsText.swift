import Foundation

/// Textos de la ventana de Estadísticas, en español.
public enum StatsText {
    static let weekdays = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
    static let months = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]

    /// Nombre del día de la semana, con 0 = lunes.
    public static func weekday(_ index: Int) -> String { weekdays[((index % 7) + 7) % 7] }

    public static func month(_ index: Int) -> String { months[((index % 12) + 12) % 12] }

    /// `41 h`, `2 h 5 min`, `6 min`, `45 s`.
    public static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s) s" }
        let minutes = s / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 10 || rest == 0 { return "\(hours) h" }
        return "\(hours) h \(rest) min"
    }

    /// `+12 %`, `−8 %`, `0 %`.
    public static func change(_ value: Double) -> String {
        let percent = Int((value * 100).rounded())
        if percent > 0 { return "+\(percent) %" }
        if percent < 0 { return "−\(-percent) %" }
        return "0 %"
    }

    /// Porcentaje entero: `96 %`.
    public static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }

    /// `martes 18 nov`.
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.weekday, .day, .month], from: date)
        return "\(weekday(((c.weekday ?? 2) + 5) % 7)) \(c.day ?? 0) \(month((c.month ?? 1) - 1))"
    }

    /// `hoy`, `ayer` o `7 dic` (con el año si no es el actual: `7 dic 2025`).
    public static func lastSeen(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "hoy" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "ayer"
        }
        let c = calendar.dateComponents([.year, .day, .month], from: date)
        let text = "\(c.day ?? 0) \(month((c.month ?? 1) - 1))"
        return c.year == calendar.component(.year, from: now) ? text : "\(text) \(c.year ?? 0)"
    }

    /// `martes 17–18 h`.
    public static func peak(weekday: Int, hour: Int) -> String {
        "\(self.weekday(weekday)) \(hour)–\(hour + 1) h"
    }

    /// `09:12`.
    public static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// `en 1 h 54 min`; redondea hacia arriba al minuto para no decir "en 0 min".
    public static func remaining(until date: Date, now: Date = Date()) -> String {
        let seconds = max(0, date.timeIntervalSince(now))
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "en \(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "en \(minutes / 60) h" : "en \(minutes / 60) h \(rest) min"
    }

    /// `14 días`, `1 día`.
    public static func days(_ n: Int) -> String { n == 1 ? "1 día" : "\(n) días" }

    /// Miles con punto a partir de cinco cifras, como manda la RAE: `1284`, `12.840`.
    public static func count(_ n: Int) -> String {
        let digits = String(abs(n))
        guard digits.count > 4 else { return String(n) }
        var groups: [String] = []
        var end = digits.endIndex
        while end > digits.startIndex {
            let start = digits.index(end, offsetBy: -3, limitedBy: digits.startIndex) ?? digits.startIndex
            groups.insert(String(digits[start..<end]), at: 0)
            end = start
        }
        return (n < 0 ? "-" : "") + groups.joined(separator: ".")
    }

    /// Cifra de tokens abreviada (`6,8 M`), la misma que «Hoy»; a partir de mil millones, `2,7 mil M`.
    public static func tokens(_ n: Int) -> String {
        guard n >= 999_950_000 else { return SessionText.tokens(n) }
        let value = (Double(n) / 1e8).rounded() / 10
        let text = value == value.rounded()
            ? String(Int(value))
            : String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
        return "\(text) mil M"
    }

    /// Nombre corto de una herramienta: las de un servidor MCP (`mcp__servidor__herramienta`)
    /// se quedan en `herramienta`.
    public static func toolName(_ name: String) -> String {
        guard name.hasPrefix("mcp__") else { return name }
        let parts = name.components(separatedBy: "__")
        return parts.count >= 3 && !(parts.last ?? "").isEmpty ? parts.last! : name
    }
}
