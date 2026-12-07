import Foundation

/// Textos de la interfaz derivados del estado de una sesión.
public enum SessionText {
    /// Línea de actividad de cada fila de la barra lateral. `waitingSince` es cuándo pasó a
    /// esperar respuesta: a partir del primer minuto se añade "· hace N min".
    public static func activity(_ status: SessionStatus, now: Date, waitingSince: Date? = nil) -> String {
        if case .waiting(let message) = status, let waitingSince {
            let minutes = Int(max(0, now.timeIntervalSince(waitingSince)) / 60)
            guard minutes >= 1 else { return message }
            let ago = "hace \(minutes) min"
            return message.isEmpty ? "Esperando · \(ago)" : "\(message) · \(ago)"
        }
        switch status {
        case .notStarted:
            return "Sin abrir"
        case .idle(let since):
            let minutes = Int(max(0, now.timeIntervalSince(since)) / 60)
            return minutes < 1 ? "Lista" : "Terminó hace \(minutes) min"
        case .working(let since, let activity):
            return "\(activity) · \(elapsed(from: since, to: now))"
        case .waiting(let message):
            return message
        case .claudeExited:
            return "Claude Code cerrado"
        }
    }

    /// Texto de la píldora de estado (barra superior, cabeceras de panel y ⌘K).
    public static func stateLabel(_ status: SessionStatus) -> String {
        switch status {
        case .notStarted: "Sin abrir"
        case .idle: "Listo"
        case .working: "Trabajando"
        case .waiting: "Esperando tu respuesta"
        case .claudeExited: "Claude Code cerrado"
        }
    }

    /// Tiempo transcurrido como `m:ss` (los minutos no se limitan a 59).
    public static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = Int(max(0, now.timeIntervalSince(start)))
        let s = seconds % 60
        return "\(seconds / 60):\(s < 10 ? "0" : "")\(s)"
    }

    /// Título de la acción de dividir en ⌘K y en el menú. `nil` con menos de dos
    /// sesiones (no hay con qué dividir), salvo que ya esté dividida.
    public static func splitActionTitle(isSplit: Bool, sessionCount: Int) -> String? {
        if isSplit { return "Quitar pantalla dividida" }
        return sessionCount > 1 ? "Dividir pantalla" : nil
    }

    /// Ayuda del botón de dividir de la barra superior (siempre habilitado).
    public static func splitButtonHelp(isSplit: Bool, sessionCount: Int) -> String {
        guard let title = splitActionTitle(isSplit: isSplit, sessionCount: sessionCount) else {
            return "Abre otra sesión para dividir la pantalla"
        }
        return "\(title) ⌘D"
    }

    /// `+add −del · N ficheros` (en singular con un fichero).
    public static func diffSummary(added: Int, deleted: Int, files: Int) -> String {
        "+\(added) −\(deleted) · \(files) \(files == 1 ? "fichero" : "ficheros")"
    }
}
