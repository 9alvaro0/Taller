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
}
