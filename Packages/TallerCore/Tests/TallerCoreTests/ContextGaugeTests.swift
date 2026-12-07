import Testing
@testable import TallerCore

@Suite("ContextGauge")
struct ContextGaugeTests {
    @Test("Porcentaje sobre la ventana estándar")
    func percent() {
        #expect(ContextGauge(context: 0).percent == 0)
        #expect(ContextGauge(context: 100_000).percent == 50)
        #expect(ContextGauge(context: 138_999).percent == 69)
        #expect(ContextGauge(context: 200_000).percent == 100)
    }

    @Test("Umbrales 50, 70 y 85")
    func levels() {
        #expect(ContextGauge(context: 98_000).level == .normal)
        #expect(ContextGauge(context: 100_000).level == .notice)
        #expect(ContextGauge(context: 140_000).level == .warning)
        #expect(ContextGauge(context: 170_000).level == .critical)
    }

    @Test("Más allá de 200k pasa a la ventana de 1M")
    func extended() {
        let gauge = ContextGauge(context: 300_000)
        #expect(gauge.window == ContextGauge.extendedWindow)
        #expect(gauge.percent == 30)
        #expect(gauge.level == .normal)
    }

    @Test("Ventana configurada de 1M")
    func configuredWindow() {
        #expect(ContextGauge(context: 500_000, window: 1_000_000).percent == 50)
    }

    @Test("Valores negativos cuentan como cero")
    func negative() {
        #expect(ContextGauge(context: -5).percent == 0)
    }
}
