import Foundation
import Testing
@testable import TallerCore

@Suite struct TerminalScrollbackTests {
    @Test func sinValorGuardadoUsaElPorDefecto() {
        #expect(TerminalScrollback.resolve(stored: nil) == TerminalScrollback.defaultLines)
    }

    @Test func respetaCadaOpcionDeAjustes() {
        for lines in TerminalScrollback.options {
            #expect(TerminalScrollback.resolve(stored: lines) == lines)
        }
    }

    @Test(arguments: [0, -1, 500, 9_999, 1_000_000])
    func unValorQueNoEsOpcionVuelveAlPorDefecto(_ stored: Int) {
        #expect(TerminalScrollback.resolve(stored: stored) == TerminalScrollback.defaultLines)
    }

    @Test func elPorDefectoEsUnaOpcionYSuperaElDeSwiftTerm() {
        #expect(TerminalScrollback.options.contains(TerminalScrollback.defaultLines))
        #expect(TerminalScrollback.defaultLines > 500)
    }

    @Test func tituloConSeparadorDeMiles() {
        #expect(TerminalScrollback.title(for: 10_000, locale: Locale(identifier: "es_ES")) == "10.000 líneas")
    }
}
