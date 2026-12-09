import AppKit
import CoreTransferable
import SwiftUI
import TallerCore
import UniformTypeIdentifiers

/// Barra lateral: buscador ⌘K, grupo de atención, sesiones, árbol de proyectos, reproductor de música y pie con "Nueva sesión".
struct SidebarView: View {
    let model: AppModel
    let actions: AppActions
    let player: PlayerModel

    /// Fila sobre la que se está arrastrando otra sesión.
    @State private var dropTarget: UUID?
    /// Fila que se está arrastrando (la última que empezó un arrastre).
    @State private var dragging: UUID?
    /// Tarea que limpia `dragging` al soltar el botón; se cancela al empezar otro arrastre.
    @State private var dragReset: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            // Hueco para los botones de la ventana.
            Color.clear.frame(height: Theme.trafficLightsHeight)

            searchButton
                .padding(.horizontal, 10)
                .padding(.top, 2)
                .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let attention = model.attention
                    if !attention.isEmpty {
                        group(title: "Necesitan tu atención", count: attention.count, titleColor: Theme.attentionTitle,
                              sessions: attention, reorderable: false)
                    }
                    let others = model.others
                    if !others.isEmpty {
                        // Solo se reordena aquí; el orden de fondo (y los atajos) es el de la lista completa.
                        group(title: "Sesiones", count: nil, titleColor: Theme.tertiaryText,
                              sessions: others, reorderable: true)
                    }
                    // Debajo de las sesiones y dentro del mismo scroll: no les quita sitio.
                    ProjectsSection(model: model, actions: actions)
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            if !model.liveStatusAvailable {
                liveStatusWarning
            }
            if player.card != .hidden {
                PlayerCard(player: player)
            }
            footer
        }
        .background(VisualEffectBackground(material: .sidebar))
    }

    private var searchButton: some View {
        Button(action: actions.togglePalette) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                Text("Buscar")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("⌘K")
                    .font(Theme.chrome(11))
                    .foregroundStyle(Theme.mutedText)
            }
            .font(Theme.chrome(13))
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Theme.quietFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ir a sesión ⌘K")
    }

    private func group(title: String, count: Int?, titleColor: Color, sessions: [SessionModel], reorderable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title)
                if let count {
                    Text("\(count)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.mutedText)
                }
            }
            .font(Theme.chrome(11, .semibold))
            .foregroundStyle(titleColor)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
            // Solo el grupo de atención tiene contador: su atajo va en la ayuda.
            .help(count == nil ? "" : "Ir a la siguiente que espera respuesta ⌘⇧A")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ForEach(sessions) { session in
                let row = SessionRow(
                    session: session,
                    shortcut: model.shortcutNumber(for: session.id),
                    isSelected: session.id == model.selectedID,
                    isSecondary: session.id == model.secondary?.id,
                    isDropTarget: dropTarget == session.id,
                    actions: actions
                )
                if reorderable {
                    reorderableRow(row, session: session)
                } else {
                    row
                }
            }
        }
    }

    /// Arrastrar una fila de "Sesiones" sobre otra la coloca en su sitio. Se arrastra un tipo
    /// propio de la app (`SessionRowDrag`), no texto: la terminal y otras apps lo ignoran.
    private func reorderableRow(_ row: SessionRow, session: SessionModel) -> some View {
        row
            .draggable(beginDrag(session)) {
                Text(session.displayName)
                    .font(Theme.chrome(13, .medium))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.selectedRow, in: RoundedRectangle(cornerRadius: 8))
            }
            .dropDestination(for: SessionRowDrag.self) { items, _ in
                dropTarget = nil
                dragging = nil
                guard let id = items.first?.id, id != session.id,
                      model.others.contains(where: { $0.id == id }) else { return false }
                model.move(id, onto: session.id)
                return true
            } isTargeted: { targeted in
                // La fila arrastrada no se resalta como destino de sí misma.
                if targeted && session.id != dragging {
                    dropTarget = session.id
                } else if dropTarget == session.id {
                    dropTarget = nil
                }
            }
    }

    /// Se evalúa al empezar el arrastre: anota qué fila se arrastra.
    private func beginDrag(_ session: SessionModel) -> SessionRowDrag {
        dragging = session.id
        // Un arrastre cancelado no avisa: al soltar el botón se limpia, haya drop o no.
        dragReset?.cancel()
        dragReset = Task { @MainActor in
            while NSEvent.pressedMouseButtons != 0 {
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
            }
            dragging = nil
            dropTarget = nil
        }
        return SessionRowDrag(id: session.id)
    }

    /// El canal local de hooks no se pudo abrir (o se cerró): las terminales funcionan, pero
    /// los estados no se actualizan solos.
    private var liveStatusWarning: some View {
        let message = "Sin estado en vivo: no se pudo abrir el canal local."
        let reason = model.liveStatusIssue.map { "Motivo: \($0)" } ?? "Motivo desconocido."
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12, weight: .medium))
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(Theme.chrome(12))
        .foregroundStyle(Theme.attentionTitle)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
        .help("\(message) Las terminales funcionan, pero el estado de las sesiones no se actualiza. \(reason)")
        .accessibilityElement(children: .combine)
        .accessibilityHint(reason)
    }

    /// "Hoy 3,4 M": tokens nuevos de Claude Code hoy. La ayuda da el desglose y los proyectos;
    /// un clic abre la ventana de Estadísticas.
    private func dailyUsageLabel(_ usage: DailyUsage) -> some View {
        let total = usage.total
        var lines = [
            "Claude Code hoy (también fuera de Taller): \(SessionText.tokens(usage.fresh)) tokens nuevos",
            "Entrada \(SessionText.tokens(total.input)) · salida \(SessionText.tokens(total.output)) · caché escrita \(SessionText.tokens(total.cacheCreation))",
            "Caché leída (no se suma): \(SessionText.tokens(total.cacheRead))",
        ]
        let top = usage.topProjects(5)
        if !top.isEmpty {
            lines.append("")
            lines += top.map { "\($0.name): \(SessionText.tokens($0.usage.input + $0.usage.output + $0.usage.cacheCreation))" }
        }
        lines += ["", "Clic para ver las estadísticas (⌘⇧U)"]
        return Button(action: actions.toggleStats) {
            Text("Hoy \(SessionText.tokens(usage.fresh))")
                .font(Theme.chrome(11))
                .monospacedDigit()
                .foregroundStyle(Theme.mutedText)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 4)
                .frame(height: 22)
                .contentShape(Rectangle())
                .hoverHighlight()
        }
        .buttonStyle(.plain)
        .help(lines.joined(separator: "\n"))
        .accessibilityLabel(lines.dropLast().joined(separator: ". "))
        .accessibilityHint("Abre las estadísticas")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: actions.newSession) {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .medium))
                    Text("Nueva sesión")
                        .font(Theme.chrome(13))
                }
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 28)
                .contentShape(Rectangle())
                .hoverHighlight()
            }
            .buttonStyle(.plain)
            .help("Nueva sesión ⌘N")
            .accessibilityLabel("Nueva sesión")

            if let usage = model.dailyUsage.usage, usage.fresh > 0 {
                dailyUsageLabel(usage)
            }

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.tertiaryText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                    .hoverHighlight()
            }
            .buttonStyle(.plain)
            .help("Ajustes")
            .accessibilityLabel("Ajustes")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: 1)
        }
    }
}

extension UTType {
    /// Tipo privado de la app para arrastrar filas de la barra lateral (declarado en Info.plist).
    static let tallerSessionRow = UTType(exportedAs: "local.taller.session-row")
}

/// Contenido de un arrastre de fila: solo el id de la sesión, en un tipo que nadie más acepta.
struct SessionRowDrag: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .tallerSessionRow)
    }
}

/// Atajo de teclado dentro de un recuadro, como "⌘K".
struct ShortcutBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.mono(11, .medium))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.controlBorder))
    }
}
