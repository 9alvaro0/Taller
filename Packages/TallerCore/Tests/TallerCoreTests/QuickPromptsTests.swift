import Foundation
import Testing
@testable import TallerCore

@Suite("QuickPrompts")
struct QuickPromptsTests {
    @Test("Una línea por prompt, sin vacíos ni repetidos")
    func parse() {
        let raw = "  revisa los tests \n\n/compact\nrevisa los tests\r\nhaz commit\t"
        #expect(QuickPrompts.parse(raw) == ["revisa los tests", "haz commit"])
    }

    @Test("Quita caracteres de control")
    func controlCharacters() {
        #expect(QuickPrompts.parse("hola\u{1b}[31m mundo") == ["hola[31m mundo"])
    }

    @Test("Teclas: Ctrl-U, texto y retorno")
    func keystrokes() {
        #expect(QuickPrompts.keystrokes(for: "/compact") == "\u{15}/compact\r")
        #expect(QuickPrompts.keystrokes(for: "a\u{3}b") == "\u{15}ab\r")
    }

    @Test
    func lineaDeSesionEnLaBarraDeMenus() {
        let now = Date()
        #expect(SessionText.menuBarItem(name: "ACME2", activity: "Esperando · hace 4 min")
                == "ACME2 — Esperando · hace 4 min")
        #expect(SessionText.menuBarItem(name: "Taller", activity: "") == "Taller")
        let long = String(repeating: "x", count: 200)
        #expect(SessionText.menuBarItem(name: "A", activity: long).count == SessionText.menuBarItemMaxLength)
        #expect(SessionText.activity(.idle(since: now), now: now) == "Lista")
    }

    /// Con un permiso o una pregunta a la vista, el ↵ final confirmaría la opción resaltada.
    @Test
    func cuandoSePuedeEscribir() {
        let now = Date()
        #expect(QuickPrompts.acceptsPrompts(.idle(since: now)))
        #expect(QuickPrompts.acceptsPrompts(.working(since: now, activity: "Pensando")))
        #expect(!QuickPrompts.acceptsPrompts(.waiting(message: "Permiso para Bash")))
        #expect(!QuickPrompts.acceptsPrompts(.notStarted))
        #expect(!QuickPrompts.acceptsPrompts(.claudeExited))

        // Las órdenes de contexto, solo con Claude Code parado.
        #expect(QuickPrompts.acceptsCommands(.idle(since: now)))
        #expect(!QuickPrompts.acceptsCommands(.working(since: now, activity: "Pensando")))
        #expect(!QuickPrompts.acceptsCommands(.waiting(message: "")))
    }
}
