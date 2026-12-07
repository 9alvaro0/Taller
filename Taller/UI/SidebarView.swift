import SwiftUI

/// Barra lateral: buscador ⌘K, grupo de atención, sesiones y pie con "Nueva sesión".
struct SidebarView: View {
    let model: AppModel
    let actions: AppActions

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
                        group(title: "Necesitan tu atención", count: attention.count, titleColor: Theme.attentionTitle, sessions: attention)
                    }
                    let others = model.others
                    if !others.isEmpty {
                        group(title: "Sesiones", count: nil, titleColor: Theme.secondaryText, sessions: others)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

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

    private func group(title: String, count: Int?, titleColor: Color, sessions: [SessionModel]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                if let count {
                    Text("\(count)")
                        .font(Theme.chrome(11))
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Theme.attentionBadge, in: Capsule())
                }
            }
            .font(Theme.chrome(12, .medium))
            .foregroundStyle(titleColor)
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ForEach(sessions) { session in
                SessionRow(
                    session: session,
                    shortcut: model.shortcutNumber(for: session.id),
                    isSelected: session.id == model.selectedID,
                    actions: actions
                )
            }
        }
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
