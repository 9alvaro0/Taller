import AppKit
import SwiftUI
import TallerCore

/// Colores, tipos y medidas de la opción A de los bocetos.
enum Theme {
    // MARK: Superficies

    static let background = Color(hex: 0x0E0F11)
    static let sidebar = Color(hex: 0x131417)
    static let border = Color(hex: 0x23252A)
    static let paneHeaderBorder = Color(hex: 0x1C1E22)
    static let controlBorder = Color(hex: 0x2A2D33)
    static let searchBackground = Color(hex: 0x18191D)
    static let footerButtonBackground = Color(hex: 0x1B1D21)
    static let chipBackground = Color(hex: 0x17191D)
    static let selectedRow = Color(hex: 0x1B2232)
    static let selectedRowBorder = Color(hex: 0x30456B)

    // MARK: Texto

    static let text = Color(hex: 0xE8E9EB)
    static let secondaryText = Color(hex: 0x9DA0A7)
    static let tertiaryText = Color(hex: 0x8D9098)
    static let mutedText = Color(hex: 0x7D8088)
    static let branchText = Color(hex: 0xB4B7BD)
    static let iconText = Color(hex: 0xC9CCD1)

    // MARK: Acentos

    static let accent = Color(hex: 0x4D7CC9)
    static let accentText = Color(hex: 0x8FB4FF)
    static let added = Color(hex: 0x62D394)
    static let deleted = Color(hex: 0xF08A84)
    static let attentionTitle = Color(hex: 0xF2C98A)
    static let attentionBadge = Color(hex: 0x3A2E17)

    // MARK: ⌘K

    static let scrim = Color(red: 5 / 255, green: 6 / 255, blue: 8 / 255).opacity(0.6)
    static let paletteBackground = Color(hex: 0x17181C)
    static let paletteBorder = Color(hex: 0x2F3238)
    static let paletteDivider = Color(hex: 0x26282D)
    static let paletteHighlight = Color(hex: 0x22252B)

    // MARK: Medidas

    static let sidebarWidth: CGFloat = 272
    static let toolbarHeight: CGFloat = 52
    static let paneHeaderHeight: CGFloat = 34
    static let focusLineHeight: CGFloat = 2
    /// Hueco para los botones de la ventana sobre la barra lateral.
    static let trafficLightsHeight: CGFloat = 44

    // MARK: Tipos

    /// Tipo de la interfaz: la del sistema (cercana a Inter).
    static func chrome(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Monoespaciada para ramas y atajos: JetBrains Mono si está instalada, si no SF Mono.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if hasJetBrainsMono {
            return .custom("JetBrains Mono", size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    private static let hasJetBrainsMono = NSFont(name: "JetBrainsMono-Regular", size: 12) != nil

    // MARK: Iconos de repo

    struct AvatarColors {
        let background: Color
        let foreground: Color
    }

    /// Seis pares fijos; `RepoAvatar.paletteIndex` elige uno por nombre.
    static let avatarPalette: [AvatarColors] = [
        AvatarColors(background: Color(hex: 0x1D2B45), foreground: Color(hex: 0x9CBCFF)),
        AvatarColors(background: Color(hex: 0x173330), foreground: Color(hex: 0x8FDCCB)),
        AvatarColors(background: Color(hex: 0x2C2140), foreground: Color(hex: 0xC3A8F5)),
        AvatarColors(background: Color(hex: 0x33281A), foreground: Color(hex: 0xF2C98A)),
        AvatarColors(background: Color(hex: 0x3A1E26), foreground: Color(hex: 0xF0A3B5)),
        AvatarColors(background: Color(hex: 0x1B2E1F), foreground: Color(hex: 0x9AD9A6)),
    ]

    static func avatar(for name: String) -> AvatarColors {
        avatarPalette[RepoAvatar.paletteIndex(name) % avatarPalette.count]
    }

    // MARK: Estados

    struct StatusStyle {
        let dot: Color
        let pillBackground: Color
        let pillForeground: Color
        let activity: Color
    }

    static func style(for status: SessionStatus) -> StatusStyle {
        switch status {
        case .working:
            StatusStyle(dot: Color(hex: 0x62D394), pillBackground: Color(hex: 0x142A1E),
                        pillForeground: Color(hex: 0x8FE3B3), activity: secondaryText)
        case .waiting:
            StatusStyle(dot: Color(hex: 0xF2B65A), pillBackground: Color(hex: 0x33281A),
                        pillForeground: Color(hex: 0xF2C98A), activity: Color(hex: 0xF2C98A))
        case .idle:
            StatusStyle(dot: Color(hex: 0x6B6E75), pillBackground: Color(hex: 0x202227),
                        pillForeground: branchText, activity: secondaryText)
        case .notStarted, .claudeExited:
            StatusStyle(dot: Color(hex: 0x45484F), pillBackground: Color(hex: 0x202227),
                        pillForeground: tertiaryText, activity: mutedText)
        }
    }
}

extension Color {
    /// Color sRGB a partir de `0xRRGGBB`.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }

    /// Color sRGB a partir de un `RGB` de TallerCore.
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
    }
}

/// Icono cuadrado con las iniciales del repo.
struct RepoAvatarView: View {
    let name: String
    var size: CGFloat = 30

    var body: some View {
        let colors = Theme.avatar(for: name)
        Text(RepoAvatar.initials(name))
            .font(Theme.mono(size * 0.37, .semibold))
            .foregroundStyle(colors.foreground)
            .frame(width: size, height: size)
            .background(colors.background, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Punto de estado de 6 pt.
struct StatusDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
    }
}

/// Píldora de estado de la barra superior.
struct StatusPill: View {
    let status: SessionStatus

    var body: some View {
        let style = Theme.style(for: status)
        HStack(spacing: 6) {
            StatusDot(color: style.dot)
            Text(SessionText.stateLabel(status))
        }
        .font(Theme.chrome(12, .medium))
        .foregroundStyle(style.pillForeground)
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(style.pillBackground, in: Capsule())
    }
}
