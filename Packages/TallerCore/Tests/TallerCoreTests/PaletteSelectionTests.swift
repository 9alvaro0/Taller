import Testing
@testable import TallerCore

/// Qué fila queda resaltada en ⌘K cuando la lista cambia sola.
@Suite("PaletteSearch.retainedSelection")
struct PaletteSelectionTests {
    /// Como en ⌘K: a las filas que envían algo a la conversación no se llega sin querer.
    private func notPrompt(_ id: String) -> Bool { !id.hasPrefix("prompt-") }

    private func retained(_ current: String?, from previous: [String], to now: [String]) -> String? {
        PaletteSearch.retainedSelection(current: current, previous: previous, now: now, canFallBack: notPrompt)
    }

    @Test("Claude termina y aparecen las órdenes delante: sigue el prompt elegido")
    func filasInsertadasDelante() {
        let working = ["s1", "nueva-sesion", "prompt-uno", "prompt-dos"]
        let idle = ["s1", "nueva-sesion", "prompt-/compact", "prompt-/clear", "prompt-/cost", "prompt-uno", "prompt-dos"]
        #expect(retained("prompt-dos", from: working, to: idle) == "prompt-dos")
        // Con índices, la fila 3 habría pasado a ser `/clear`.
        #expect(idle[working.firstIndex(of: "prompt-dos")!] == "prompt-/clear")
    }

    @Test("La fila elegida se queda aunque sea un prompt y la lista se reordene")
    func mismaFilaAunqueCambieDeSitio() {
        #expect(retained("prompt-uno", from: ["a", "prompt-uno"], to: ["prompt-uno", "b", "a"]) == "prompt-uno")
        #expect(retained("a", from: ["a", "b"], to: ["a", "b"]) == "a")
    }

    @Test("Si desaparece, pasa a la vecina de debajo; si no hay, a la de encima")
    func vecinaMasCercana() {
        #expect(retained("s2", from: ["s1", "s2", "s3", "nueva-sesion"], to: ["s1", "s3", "nueva-sesion"]) == "s3")
        #expect(retained("s3", from: ["s1", "s2", "s3"], to: ["s1", "s2"]) == "s2")
        // Las dos de al lado tampoco están: la siguiente más cercana.
        #expect(retained("c", from: ["a", "b", "c", "d", "e"], to: ["a", "e"]) == "e")
    }

    @Test("Nunca cae en una fila que envía algo a la conversación")
    func noCaeEnUnPrompt() {
        // Claude empieza a trabajar con `/clear` resaltado: se van las órdenes, quedan los prompts.
        let idle = ["s1", "retomar", "prompt-/compact", "prompt-/clear", "prompt-/cost", "prompt-uno"]
        let working = ["s1", "retomar", "prompt-uno"]
        #expect(retained("prompt-/clear", from: idle, to: working) == "retomar")
        // Se cierra la sesión resaltada y lo único que queda debajo son prompts.
        #expect(retained("s1", from: ["s1", "prompt-/clear"], to: ["prompt-/clear"]) == nil)
    }

    @Test("Sin vecinas que valgan, la primera fila que valga; si no hay, ninguna")
    func primeraFilaONada() {
        #expect(retained("x", from: ["x"], to: ["prompt-uno", "s9", "s8"]) == "s9")
        #expect(retained("x", from: [], to: ["s9"]) == "s9")
        #expect(retained("x", from: ["x"], to: []) == nil)
    }

    @Test("Sin resaltado previo no se inventa uno")
    func sinResaltado() {
        #expect(retained(nil, from: [], to: ["s1", "nueva-sesion"]) == nil)
    }
}
