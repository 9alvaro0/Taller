import Foundation

/// Tiempos de reproducción y conversión entre la barra de progreso y los segundos.
public enum PlaybackTime {
    /// `m:ss`, o `h:mm:ss` a partir de una hora. Negativos o no finitos → `0:00`.
    public static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return "\(h):" + twoDigits(m) + ":" + twoDigits(s)
        }
        return "\(m):" + twoDigits(s)
    }

    /// Segundos correspondientes a una fracción de la barra, acotados a `0...duration`.
    public static func seconds(forFraction fraction: Double, duration: Double) -> Double {
        guard duration.isFinite, duration > 0, fraction.isFinite else { return 0 }
        return min(max(fraction, 0), 1) * duration
    }

    /// Fracción de la barra para una posición, acotada a `0...1` (0 sin duración).
    public static func fraction(position: Double, duration: Double) -> Double {
        guard duration.isFinite, duration > 0, position.isFinite else { return 0 }
        return min(max(position / duration, 0), 1)
    }

    private static func twoDigits(_ n: Int) -> String {
        n < 10 ? "0\(n)" : "\(n)"
    }
}
