import Testing
@testable import TallerCore

@Suite struct CardPaletteTests {
    /// Píxeles RGBA de un color, repetidos `count` veces.
    private func pixels(_ hex: UInt32, _ count: Int) -> [UInt8] {
        let px: [UInt8] = [UInt8((hex >> 16) & 0xFF), UInt8((hex >> 8) & 0xFF), UInt8(hex & 0xFF), 255]
        return Array([[UInt8]](repeating: px, count: count).joined())
    }

    @Test func contrasteEntreBlancoYNegro() {
        let c = RGB.contrast(RGB(hex: 0xFFFFFF), RGB(hex: 0x000000))
        #expect(abs(c - 21) < 0.01)
        #expect(RGB.contrast(RGB(hex: 0x000000), RGB(hex: 0xFFFFFF)) == c)
    }

    @Test func colorUnicoEsElDominante() throws {
        let c = try #require(DominantColor.from(rgba: pixels(0xD0587E, 16), width: 4, height: 4))
        let e = RGB(hex: 0xD0587E)
        #expect(abs(c.r - e.r) < 0.02 && abs(c.g - e.g) < 0.02 && abs(c.b - e.b) < 0.02)
    }

    @Test func sinColorDevuelveNil() {
        let blancoYNegro = pixels(0xFFFFFF, 8) + pixels(0x000000, 8)
        #expect(DominantColor.from(rgba: blancoYNegro, width: 4, height: 4) == nil)
        #expect(DominantColor.from(rgba: pixels(0x808080, 16), width: 4, height: 4) == nil)
    }

    @Test func transparentesSeIgnoran() {
        var px = pixels(0xD0587E, 16)
        for i in stride(from: 3, to: px.count, by: 4) { px[i] = 0 }
        #expect(DominantColor.from(rgba: px, width: 4, height: 4) == nil)
    }

    @Test func dominaElColorMasPresente() throws {
        let c = try #require(DominantColor.from(rgba: pixels(0x3D5BC9, 12) + pixels(0xD03030, 4), width: 4, height: 4))
        #expect(c.b > c.r)
    }

    @Test func datosIncompletosDevuelvenNil() {
        #expect(DominantColor.from(rgba: [1, 2, 3], width: 4, height: 4) == nil)
        #expect(DominantColor.from(rgba: [], width: 0, height: 0) == nil)
    }

    @Test(arguments: [0xD0587E, 0xF6C177, 0x3D5BC9, 0x62D394, 0xFFFF00, 0x101010, 0xFFFFFF, 0x0000FF] as [UInt32])
    func paletaLegible(hex: UInt32) {
        check(CardPalette.make(from: RGB(hex: hex)))
    }

    @Test func paletaNeutra() {
        #expect(CardPalette.make(from: nil) == .neutral)
        check(.neutral)
    }

    private func check(_ p: CardPalette) {
        #expect(RGB.contrast(p.primaryText, p.background) >= 4.5)
        #expect(RGB.contrast(p.secondaryText, p.background) >= 4.5)
        #expect(RGB.contrast(p.accent, p.background) >= 3)
        #expect(RGB.contrast(p.track, p.background) >= 1.2)
    }
}
