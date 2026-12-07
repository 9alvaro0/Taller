import Foundation

/// Color RGB con componentes en `0...1`, sin depender de AppKit.
public struct RGB: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255,
                  g: Double((hex >> 8) & 0xFF) / 255,
                  b: Double(hex & 0xFF) / 255)
    }

    /// Luminancia relativa (WCAG 2).
    public var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// Relación de contraste WCAG, de 1 a 21.
    public static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let la = a.luminance, lb = b.luminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // MARK: HSB

    struct HSB {
        var h: Double  // 0..<1
        var s: Double
        var b: Double
    }

    var hsb: HSB {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return HSB(h: h, s: mx == 0 ? 0 : d / mx, b: mx)
    }

    init(_ c: HSB) {
        let h = (c.h - floor(c.h)) * 6
        let i = Int(h) % 6
        let f = h - floor(h)
        let p = c.b * (1 - c.s), q = c.b * (1 - f * c.s), t = c.b * (1 - (1 - f) * c.s)
        switch i {
        case 0: self.init(r: c.b, g: t, b: p)
        case 1: self.init(r: q, g: c.b, b: p)
        case 2: self.init(r: p, g: c.b, b: t)
        case 3: self.init(r: p, g: q, b: c.b)
        case 4: self.init(r: t, g: p, b: c.b)
        default: self.init(r: c.b, g: p, b: q)
        }
    }
}

/// Color dominante de una portada, calculado en local a partir de sus píxeles.
public enum DominantColor {
    /// `rgba`: píxeles RGBA de 8 bits, fila a fila. `nil` si no hay color suficiente
    /// (portada casi blanca, casi negra o en grises).
    ///
    /// Descarta transparentes, grises, muy oscuros y casi blancos; reparte el resto en 12 cubos de
    /// matiz con peso `saturación × brillo` y devuelve la media ponderada del cubo que más pesa.
    public static func from(rgba: [UInt8], width: Int, height: Int) -> RGB? {
        let count = width * height
        guard count > 0, rgba.count >= count * 4 else { return nil }
        struct Bucket { var weight = 0.0, r = 0.0, g = 0.0, b = 0.0, pixels = 0 }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        var useful = 0
        for i in 0..<count {
            let o = i * 4
            guard rgba[o + 3] >= 128 else { continue }
            let c = RGB(r: Double(rgba[o]) / 255, g: Double(rgba[o + 1]) / 255, b: Double(rgba[o + 2]) / 255)
            let hsb = c.hsb
            if hsb.s < 0.2 || hsb.b < 0.15 || (hsb.b > 0.97 && hsb.s < 0.25) { continue }
            useful += 1
            let w = hsb.s * hsb.b
            let k = min(Int(hsb.h * 12), 11)
            buckets[k].weight += w
            buckets[k].r += c.r * w
            buckets[k].g += c.g * w
            buckets[k].b += c.b * w
            buckets[k].pixels += 1
        }
        guard Double(useful) >= Double(count) * 0.05,
              let best = buckets.max(by: { $0.weight < $1.weight }), best.weight > 0
        else { return nil }
        return RGB(r: best.r / best.weight, g: best.g / best.weight, b: best.b / best.weight)
    }
}

/// Colores de la tarjeta del reproductor derivados del color del disco, con contraste comprobado:
/// textos ≥ 4,5:1 sobre el fondo y acento (barras y progreso) ≥ 3:1.
public struct CardPalette: Equatable, Sendable {
    public var background: RGB
    public var border: RGB
    public var primaryText: RGB
    public var secondaryText: RGB
    public var track: RGB
    public var accent: RGB

    public init(background: RGB, border: RGB, primaryText: RGB, secondaryText: RGB, track: RGB, accent: RGB) {
        self.background = background
        self.border = border
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.track = track
        self.accent = accent
    }

    /// Sin portada o sin color: los grises de la barra lateral.
    public static let neutral = CardPalette(
        background: RGB(hex: 0x1B1D21), border: RGB(hex: 0x2A2D33),
        primaryText: RGB(hex: 0xE8E9EB), secondaryText: RGB(hex: 0x9DA0A7),
        track: RGB(hex: 0x3A3D44), accent: RGB(hex: 0xC9CCD1))

    public static func make(from base: RGB?) -> CardPalette {
        guard let base else { return .neutral }
        let hsb = base.hsb
        let h = hsb.h
        let s = min(hsb.s, 0.55)
        let primary = RGB(hex: 0xFFF3E0)

        var bgBrightness = 0.26
        var background = RGB(RGB.HSB(h: h, s: s, b: bgBrightness))
        while RGB.contrast(primary, background) < 7, bgBrightness > 0.05 {
            bgBrightness -= 0.02
            background = RGB(RGB.HSB(h: h, s: s, b: bgBrightness))
        }

        var accentSaturation = min(max(hsb.s, 0.45), 0.65)
        var accent = RGB(RGB.HSB(h: h, s: accentSaturation, b: 0.96))
        while RGB.contrast(accent, background) < 3.5, accentSaturation > 0 {
            accentSaturation = max(accentSaturation - 0.05, 0)
            accent = RGB(RGB.HSB(h: h, s: accentSaturation, b: 0.96))
        }

        return CardPalette(
            background: background,
            border: RGB(RGB.HSB(h: h, s: s, b: 0.40)),
            primaryText: primary,
            secondaryText: RGB(RGB.HSB(h: h, s: min(hsb.s, 0.25), b: 0.88)),
            track: RGB(RGB.HSB(h: h, s: s, b: 0.42)),
            accent: accent)
    }
}
