import AppKit
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Barra lateral: buscador ⌘K, grupo de atención, sesiones, reproductor de Spotify y pie con "Nueva sesión".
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
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    let attention = model.attention
                    if !attention.isEmpty {
                        group(title: "Necesitan tu atención", count: attention.count, titleColor: Theme.attentionTitle,
                              sessions: attention, reorderable: false)
                    }
                    let others = model.others
                    if !others.isEmpty {
                        // Solo se reordena aquí; el orden de fondo (y los atajos) es el de la lista completa.
                        group(title: "Sesiones", count: nil, titleColor: Theme.secondaryText,
                              sessions: others, reorderable: true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            if !model.liveStatusAvailable {
                liveStatusWarning
            }
            PlayerCard(player: player)
            footer
        }
        .background(Theme.sidebar)
    }

    private var searchButton: some View {
        Button(action: actions.togglePalette) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                Text("Ir a sesión…")
                    .frame(maxWidth: .infinity, alignment: .leading)
                ShortcutBadge(text: "⌘K")
            }
            .font(Theme.chrome(13))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Theme.searchBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.controlBorder))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Ir a sesión ⌘K")
    }

    private func group(title: String, count: Int?, titleColor: Color, sessions: [SessionModel], reorderable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                if let count {
                    Text("\(count)")
                        .font(Theme.chrome(11))
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Theme.attentionBadge, in: Capsule())
                    Spacer(minLength: 0)
                    // Solo en el grupo de atención: atajo para saltar a la siguiente.
                    Text("⌘⇧A")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.mutedText)
                        .help("Ir a la siguiente que espera respuesta ⌘⇧A")
                }
            }
            .font(Theme.chrome(12, .medium))
            .foregroundStyle(titleColor)
            .padding(.horizontal, 6)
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

    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: actions.newSession) {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Nueva sesión")
                        .font(Theme.chrome(13, .medium))
                    Text("⌘N")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Theme.footerButtonBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.controlBorder))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Nueva sesión ⌘N")
            .accessibilityLabel("Nueva sesión")

            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 34, height: 34)
                    .background(Theme.footerButtonBackground, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.controlBorder))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Ajustes")
            .accessibilityLabel("Ajustes")
        }
        .padding(12)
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
