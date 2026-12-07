import Foundation

/// Decisiones puras de selección y agrupación de sesiones (sin AppKit ni estado).
public enum SessionLayout {
    /// Sesión para el panel secundario: la primera en `waiting` distinta de la
    /// seleccionada o, si no hay ninguna, la siguiente en orden (circular).
    /// `nil` si no hay otra sesión.
    public static func secondary(order: [UUID], selected: UUID?, waiting: Set<UUID>) -> UUID? {
        if let id = order.first(where: { $0 != selected && waiting.contains($0) }) {
            return id
        }
        guard let selected, let i = order.firstIndex(of: selected) else {
            return order.first { $0 != selected }
        }
        guard order.count > 1 else { return nil }
        return order[(i + 1) % order.count]
    }

    /// Secundaria tras cambiar la seleccionada a `newSelected`. Una sesión nunca está en
    /// los dos paneles: si la nueva seleccionada era la secundaria, ocupa su sitio la que
    /// estaba seleccionada antes; si no hay, se aplica `secondary(order:selected:waiting:)`.
    public static func secondaryAfterSelecting(
        _ newSelected: UUID,
        previousSelected: UUID?,
        currentSecondary: UUID?,
        order: [UUID],
        waiting: Set<UUID>
    ) -> UUID? {
        guard currentSecondary == newSelected else { return currentSecondary }
        if let previousSelected, previousSelected != newSelected, order.contains(previousSelected) {
            return previousSelected
        }
        return secondary(order: order, selected: newSelected, waiting: waiting)
    }

    /// Selección tras quitar `removed` de `order` (el orden previo a quitarla). Si se
    /// quita la seleccionada, pasa a la que ocupa su posición o, si era la última, a la anterior.
    public static func selectionAfterRemoving(_ removed: UUID, from order: [UUID], selected: UUID?) -> UUID? {
        guard selected == removed else { return selected }
        guard let i = order.firstIndex(of: removed) else { return selected }
        let remaining = order.filter { $0 != removed }
        guard !remaining.isEmpty else { return nil }
        return remaining[min(i, remaining.count - 1)]
    }

    /// ⌘⇧A: la siguiente sesión en espera después de `current` en `order`, dando la vuelta.
    /// Nunca devuelve `current`; `nil` si no hay otra esperando.
    public static func nextWaiting(after current: UUID?, order: [UUID], waiting: Set<UUID>) -> UUID? {
        guard !order.isEmpty else { return nil }
        let start = current.flatMap { order.firstIndex(of: $0) } ?? -1
        for offset in 1...order.count {
            let id = order[(start + offset) % order.count]
            if id != current && waiting.contains(id) { return id }
        }
        return nil
    }

    /// Grupo "Necesitan tu atención" (solo `waiting`) y el resto, conservando el orden.
    public static func partition<T>(
        _ items: [T],
        status: (T) -> SessionStatus
    ) -> (attention: [T], others: [T]) {
        var attention: [T] = []
        var others: [T] = []
        for item in items {
            if case .waiting = status(item) { attention.append(item) } else { others.append(item) }
        }
        return (attention, others)
    }

    /// Movimiento al soltar `moving` sobre la fila `onto` en la lista completa `order`:
    /// la sesión arrastrada ocupa el sitio del destino (antes de él si sube, después si
    /// baja). Listo para `SessionRegistry.move`. `nil` si son la misma o falta alguna.
    public static func moveOffsets(moving: UUID, onto target: UUID, order: [UUID]) -> (fromOffsets: IndexSet, toOffset: Int)? {
        guard moving != target,
              let from = order.firstIndex(of: moving),
              let to = order.firstIndex(of: target) else { return nil }
        return (IndexSet(integer: from), to > from ? to + 1 : to)
    }

    /// Qué hace ⌘W.
    public enum CloseCommand: Equatable, Sendable {
        /// Cerrar la sesión con foco (con confirmación si está trabajando).
        case closeSession
        /// Cierre normal de la ventana clave (Ajustes, por ejemplo).
        case closeKeyWindow
        case nothing
    }

    /// ⌘W solo actúa sobre una sesión si la ventana clave es la principal y está visible;
    /// con otra ventana delante la cierra a ella. Con la principal oculta nunca cierra una sesión.
    public static func closeCommand(mainVisible: Bool, keyIsMain: Bool, hasKeyWindow: Bool) -> CloseCommand {
        guard hasKeyWindow else { return .nothing }
        if keyIsMain { return mainVisible ? .closeSession : .nothing }
        return .closeKeyWindow
    }

    /// Cerrar una sesión pide confirmación solo si está trabajando.
    public static func closeNeedsConfirmation(_ status: SessionStatus) -> Bool {
        if case .working = status { return true }
        return false
    }

    /// Estado de respaldo al lanzar la terminal, antes de que llegue ningún hook: con
    /// Claude Code arrancando, "listo"; solo la shell, "Claude Code cerrado".
    public static func statusAfterLaunch(launchesClaude: Bool, now: Date) -> SessionStatus {
        launchesClaude ? .idle(since: now) : .claudeExited
    }
}
