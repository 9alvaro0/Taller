import Foundation

/// Cuánto ocupa la conversación respecto a la ventana de contexto del modelo, con los mismos
/// umbrales que se usan para decidir cuándo compactar: 50 %, 70 % y 85 %.
public struct ContextGauge: Equatable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        /// Menos del 50 %: trabajo normal.
        case normal
        /// 50–70 %: ir pensando en `/compact`.
        case notice
        /// 70–85 %: `/compact` ya.
        case warning
        /// 85 % o más: mejor `/clear` y sesión nueva.
        case critical

        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

        /// Consejo corto para la ayuda del chip.
        public var advice: String {
            switch self {
            case .normal: "Trabajo normal"
            case .notice: "Ve pensando en /compact"
            case .warning: "Conviene /compact ya"
            case .critical: "Mejor /clear y empezar de nuevo"
            }
        }
    }

    /// Ventana estándar de Claude Code.
    public static let standardWindow = 200_000
    /// Ventana ampliada (modelos con 1M de contexto).
    public static let extendedWindow = 1_000_000

    public let context: Int
    public let window: Int

    /// Si el contexto ya pasa de la ventana estándar, la conversación usa la ampliada.
    public init(context: Int, window: Int = ContextGauge.standardWindow) {
        self.context = max(0, context)
        self.window = self.context > window ? max(window, Self.extendedWindow) : max(1, window)
    }

    /// Porcentaje entero, de 0 a 100, redondeado como el `used_percentage` de Claude Code.
    public var percent: Int {
        min(100, Int((Double(context) / Double(window) * 100).rounded()))
    }

    public var level: Level {
        switch percent {
        case ..<50: .normal
        case ..<70: .notice
        case ..<85: .warning
        default: .critical
        }
    }
}
