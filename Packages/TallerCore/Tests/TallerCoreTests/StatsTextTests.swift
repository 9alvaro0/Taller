import Foundation
import Testing
@testable import TallerCore

@Suite struct StatsTextTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    /// Miércoles 9 de diciembre de 2026, 15:00 en Madrid.
    private let now = Date(timeIntervalSince1970: 1_796_824_800)

    @Test("Duraciones cortas: segundos, minutos, horas y minutos, y solo horas a partir de 10")
    func duraciones() {
        #expect(StatsText.duration(45) == "45 s")
        #expect(StatsText.duration(360) == "6 min")
        #expect(StatsText.duration(7500) == "2 h 5 min")
        #expect(StatsText.duration(7200) == "2 h")
        #expect(StatsText.duration(41 * 3600 + 1200) == "41 h")
    }

    @Test("Variación con signo y porcentajes enteros")
    func porcentajes() {
        #expect(StatsText.change(0.124) == "+12 %")
        #expect(StatsText.change(-0.08) == "−8 %")
        #expect(StatsText.change(0.001) == "0 %")
        #expect(StatsText.percent(0.956) == "96 %")
    }

    @Test("Fechas: día con nombre, hoy, ayer y fecha corta con año si no es el actual")
    func fechas() {
        #expect(StatsText.day(now, calendar: calendar) == "miércoles 9 dic")
        #expect(StatsText.lastSeen(now.addingTimeInterval(-3600), now: now, calendar: calendar) == "hoy")
        #expect(StatsText.lastSeen(now.addingTimeInterval(-86_400), now: now, calendar: calendar) == "ayer")
        #expect(StatsText.lastSeen(now.addingTimeInterval(-2 * 86_400), now: now, calendar: calendar) == "7 dic")
        #expect(StatsText.lastSeen(now.addingTimeInterval(-400 * 86_400), now: now, calendar: calendar) == "4 nov 2025")
        #expect(StatsText.clock(now, calendar: calendar) == "15:00")
    }

    @Test("Hora pico, tiempo que falta y días")
    func horasYDias() {
        #expect(StatsText.peak(weekday: 1, hour: 17) == "martes 17–18 h")
        #expect(StatsText.remaining(until: now.addingTimeInterval(114 * 60), now: now) == "en 1 h 54 min")
        #expect(StatsText.remaining(until: now.addingTimeInterval(20), now: now) == "en 1 min")
        #expect(StatsText.remaining(until: now.addingTimeInterval(7200), now: now) == "en 2 h")
        #expect(StatsText.days(1) == "1 día")
        #expect(StatsText.days(14) == "14 días")
    }

    @Test("Tokens: como «Hoy» y, a partir de mil millones, en «mil M»")
    func tokens() {
        #expect(StatsText.tokens(6_800_000) == "6,8 M")
        #expect(StatsText.tokens(999_000_000) == "999 M")
        #expect(StatsText.tokens(2_706_800_000) == "2,7 mil M")
        #expect(StatsText.tokens(3_000_000_000) == "3 mil M")
    }

    @Test("Herramientas MCP con el nombre corto; el resto tal cual")
    func nombresDeHerramientas() {
        #expect(StatsText.toolName("mcp__ccd_turn__update_plan") == "update_plan")
        #expect(StatsText.toolName("mcp__a__b__c") == "c")
        #expect(StatsText.toolName("mcp__raro") == "mcp__raro")
        #expect(StatsText.toolName("Bash") == "Bash")
    }

    @Test("Cifras con punto de miles solo a partir de cinco cifras")
    func cifras() {
        #expect(StatsText.count(950) == "950")
        #expect(StatsText.count(1284) == "1284")
        #expect(StatsText.count(12_840) == "12.840")
        #expect(StatsText.count(1_234_567) == "1.234.567")
    }
}
