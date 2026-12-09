import AppKit
import SwiftUI
import TallerCore

/// Colores, tipos y medidas de la opción A de los bocetos. Cada color tiene versión oscura (la
/// de los bocetos) y clara; se resuelve según la apariencia de la ventana (ajuste Apariencia).
enum Theme {
    // MARK: Apariencia

    /// Clave de UserDefaults del ajuste Apariencia.
    static let appearanceKey = "appearance"

    enum Appearance: String, CaseIterable, Identifiable {
        case dark, light, system
        var id: String { rawValue }

        var title: String {
            switch self {
            case .dark: "Oscura"
            case .light: "Clara"
            case .system: "La del sistema"
            }
        }

        static var current: Appearance {
            UserDefaults.standard.string(forKey: appearanceKey).flatMap(Appearance.init) ?? .dark
        }

        /// `nil` sigue al sistema.
        var nsAppearance: NSAppearance? {
            switch self {
            case .dark: NSAppearance(named: .darkAqua)
            case .light: NSAppearance(named: .aqua)
            case .system: nil
            }
        }
    }

    /// Aplica el ajuste a toda la app (ventana principal, Ajustes, menús contextuales). Se hace
    /// con `NSApp.appearance` y no con `preferredColorScheme`, que no vuelve bien a "la del
    /// sistema" sin reiniciar la ventana.
    @MainActor static func applyAppearance() {
        let wanted = Appearance.current.nsAppearance
        if NSApp.appearance?.name != wanted?.name { NSApp.appearance = wanted }
    }

    // MARK: Superficies

    static let background = Color(dark: 0x0E0F11, light: 0xFBFBFC)
    static let sidebar = Color(dark: 0x131417, light: 0xF2F3F5)
    static let border = Color(dark: 0x23252A, light: 0xDCDEE2)
    static let paneHeaderBorder = Color(dark: 0x1C1E22, light: 0xE6E7EA)
    static let controlBorder = Color(dark: 0x2A2D33, light: 0xD1D4D9)
    static let searchBackground = Color(dark: 0x18191D, light: 0xFFFFFF)
    static let footerButtonBackground = Color(dark: 0x1B1D21, light: 0xE9EBEE)
    static let chipBackground = Color(dark: 0x17191D, light: 0xECEEF1)
    /// Selección plana y neutra, como la de las barras laterales de macOS (sin borde).
    static let selectedRow = Color(dark: 0xFFFFFF, light: 0x000000).opacity(0.09)
    static let selectedRowBorder = Color(dark: 0x30456B, light: 0xA8BFE8)
    /// Fondo al pasar el ratón por filas y botones sin marco.
    static let hoverFill = Color(dark: 0xFFFFFF, light: 0x000000).opacity(0.05)
    /// Relleno de campos y botones discretos (sin borde).
    static let quietFill = Color(dark: 0xFFFFFF, light: 0x000000).opacity(0.06)

    // MARK: Texto

    static let text = Color(dark: 0xE8E9EB, light: 0x1C1D20)
    static let secondaryText = Color(dark: 0x9DA0A7, light: 0x575A61)
    static let tertiaryText = Color(dark: 0x8D9098, light: 0x63666D)
    static let mutedText = Color(dark: 0x7D8088, light: 0x6F727A)
    static let branchText = Color(dark: 0xB4B7BD, light: 0x45484F)
    static let iconText = Color(dark: 0xC9CCD1, light: 0x35383E)

    // MARK: Acentos

    static let accent = Color(dark: 0x4D7CC9, light: 0x3B68BA)
    static let accentText = Color(dark: 0x8FB4FF, light: 0x2B57A8)
    static let added = Color(dark: 0x62D394, light: 0x1D7F49)
    static let deleted = Color(dark: 0xF08A84, light: 0xB8362E)
    static let attentionTitle = Color(dark: 0xF2C98A, light: 0x8A5A06)
    static let attentionBadge = Color(dark: 0x3A2E17, light: 0xF5E5C4)

    /// Color del contexto según lo lleno que está (50 / 70 / 85 %).
    static func context(_ level: ContextGauge.Level) -> Color {
        switch level {
        case .normal: tertiaryText
        case .notice: Color(dark: 0xE8D27A, light: 0x7A6A08)
        case .warning: Color(dark: 0xF2A65A, light: 0xA65A06)
        case .critical: deleted
        }
    }

    // MARK: ⌘K

    static let scrim = Color(dark: 0x050608, light: 0x1C1D20).opacity(0.45)
    static let paletteBackground = Color(dark: 0x17181C, light: 0xFFFFFF)
    static let paletteBorder = Color(dark: 0x2F3238, light: 0xD1D4D9)
    static let paletteDivider = Color(dark: 0x26282D, light: 0xE6E7EA)
    static let paletteHighlight = Color(dark: 0x22252B, light: 0xEDF0F4)

    // MARK: Estadísticas

    /// Tarjetas de la ventana de Estadísticas: sin borde, un escalón sobre el fondo.
    static let card = sidebar
    static let cardDivider = paneHeaderBorder
    static let barTrack = footerButtonBackground
    /// Heatmaps, de "sin uso" a "máximo" (6 tonos de azul, como el boceto).
    static let heatScale: [Color] = [
        Color(dark: 0x17191D, light: 0xEBEDF0), Color(dark: 0x1B2B46, light: 0xC9D9F5),
        Color(dark: 0x24406E, light: 0x9DBBEC), Color(dark: 0x3360A6, light: 0x6C97DD),
        Color(dark: 0x4D7CC9, light: 0x3B68BA), Color(dark: 0x8FB4FF, light: 0x24478A),
    ]
    static let statsCacheWrite = Color(dark: 0x2A4778, light: 0xA8BFE8)
    static let statsOutput = Color(dark: 0x4D7CC9, light: 0x3B68BA)
    static let statsInput = Color(dark: 0xB7CEFF, light: 0x1C3A73)
    static let statsToolBar = Color(dark: 0x24406E, light: 0xC9D9F5)
    static let modelPalette: [Color] = [
        Color(dark: 0xB7CEFF, light: 0x2B57A8), Color(dark: 0x4D7CC9, light: 0x6C97DD),
        Color(dark: 0xF2C98A, light: 0xD58A12), Color(dark: 0x8FDCCB, light: 0x1D6656),
        Color(dark: 0xC3A8F5, light: 0x5B3E94), Color(dark: 0xF0A3B5, light: 0x8E2D46),
    ]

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
        AvatarColors(background: Color(dark: 0x1D2B45, light: 0xDCE6FA), foreground: Color(dark: 0x9CBCFF, light: 0x2C4F94)),
        AvatarColors(background: Color(dark: 0x173330, light: 0xD5EFE9), foreground: Color(dark: 0x8FDCCB, light: 0x1D6656)),
        AvatarColors(background: Color(dark: 0x2C2140, light: 0xE8DFF8), foreground: Color(dark: 0xC3A8F5, light: 0x5B3E94)),
        AvatarColors(background: Color(dark: 0x33281A, light: 0xF6E8CF), foreground: Color(dark: 0xF2C98A, light: 0x7E5308)),
        AvatarColors(background: Color(dark: 0x3A1E26, light: 0xF8DDE4), foreground: Color(dark: 0xF0A3B5, light: 0x8E2D46)),
        AvatarColors(background: Color(dark: 0x1B2E1F, light: 0xDCF0E0), foreground: Color(dark: 0x9AD9A6, light: 0x2A6A37)),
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
            StatusStyle(dot: Color(dark: 0x62D394, light: 0x23A35E), pillBackground: Color(dark: 0x142A1E, light: 0xDDF2E5),
                        pillForeground: Color(dark: 0x8FE3B3, light: 0x17693D), activity: secondaryText)
        case .waiting:
            StatusStyle(dot: Color(dark: 0xF2B65A, light: 0xD58A12), pillBackground: Color(dark: 0x33281A, light: 0xF6E8CF),
                        pillForeground: Color(dark: 0xF2C98A, light: 0x7E5308), activity: attentionTitle)
        case .idle:
            StatusStyle(dot: Color(dark: 0x6B6E75, light: 0x8F9299), pillBackground: Color(dark: 0x202227, light: 0xE9EBEE),
                        pillForeground: branchText, activity: secondaryText)
        case .notStarted, .claudeExited:
            StatusStyle(dot: Color(dark: 0x45484F, light: 0xB3B6BC), pillBackground: Color(dark: 0x202227, light: 0xE9EBEE),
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

    /// Color que cambia con la apariencia: `dark` en oscuro, `light` en claro.
    init(dark: UInt32, light: UInt32) {
        self.init(nsColor: NSColor(dark: dark, light: light))
    }

    /// Color sRGB a partir de un `RGB` de TallerCore.
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
    }
}

extension NSColor {
    /// sRGB a partir de `0xRRGGBB`.
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    /// Color dinámico: se resuelve con la apariencia de la vista donde se dibuja.
    convenience init(dark: UInt32, light: UInt32) {
        let darkColor = NSColor(hex: dark)
        let lightColor = NSColor(hex: light)
        self.init(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
        }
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

/// Estado de la barra superior: punto y texto, sin cápsula de color.
struct StatusPill: View {
    let status: SessionStatus

    var body: some View {
        let style = Theme.style(for: status)
        HStack(spacing: 6) {
            StatusDot(color: style.dot)
            Text(SessionText.stateLabel(status))
        }
        .font(Theme.chrome(12))
        .foregroundStyle(isWaiting ? Theme.attentionTitle : Theme.secondaryText)
    }

    private var isWaiting: Bool {
        if case .waiting = status { return true }
        return false
    }
}

/// Fondo translúcido nativo de macOS (el de las barras laterales de Finder o Xcode).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// Fondo que aparece al pasar el ratón; para botones y filas sin marco.
struct HoverHighlight: ViewModifier {
    var cornerRadius: CGFloat = 6
    var isOn = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onHover { hovering = $0 }
    }

    private var fill: Color {
        if isOn { return Theme.selectedRow }
        return hovering ? Theme.hoverFill : .clear
    }
}

extension View {
    func hoverHighlight(cornerRadius: CGFloat = 6, isOn: Bool = false) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius, isOn: isOn))
    }
}
