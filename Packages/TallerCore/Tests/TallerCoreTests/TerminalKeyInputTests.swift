import Foundation
import Testing
@testable import TallerCore

@Suite struct TerminalKeyInputTests {
    private typealias Modifiers = TerminalKeyInput.Modifiers

    private func decide(
        _ keyCode: UInt16,
        _ modifiers: TerminalKeyInput.Modifiers = [],
        marked: Bool = false,
        characters: String? = nil
    ) -> TerminalKeyInput.Decision {
        TerminalKeyInput.decide(
            keyCode: keyCode, modifiers: modifiers, hasMarkedText: marked, charactersIgnoringModifiers: characters
        )
    }

    // MARK: ⇧↵

    @Test(arguments: [UInt16(36), 76])
    func mayusculasReturnEnviaElSaltoDeLinea(_ keyCode: UInt16) {
        #expect(decide(keyCode, .shift, characters: "\r") == .sendShiftReturn)
    }

    @Test func laSecuenciaEsEscapeYRetornoDeCarro() {
        #expect(TerminalKeyInput.shiftReturnSequence == "\u{1b}\r")
    }

    @Test func returnSinModificadoresPasaComoEntrada() {
        #expect(decide(36, characters: "\r") == .passThrough(notifiesKeypress: true))
    }

    @Test func duranteUnaComposicionDeIMEElReturnNoSeIntercepta() {
        #expect(decide(36, .shift, marked: true, characters: "\r") == .passThrough(notifiesKeypress: true))
    }

    @Test(arguments: [
        Modifiers([.shift, .option]),
        Modifiers([.shift, .control]),
        Modifiers([.shift, .capsLock]),
        Modifiers([.shift, .numericPad]),
        Modifiers([.shift, .function]),
    ])
    func mayusculasConOtroModificadorNoEsMayusculasReturn(_ modifiers: TerminalKeyInput.Modifiers) {
        #expect(decide(36, modifiers, characters: "\r") == .passThrough(notifiesKeypress: true))
    }

    @Test func comandoMayusculasReturnEsUnAtajo() {
        #expect(decide(36, [.shift, .command], characters: "\r") == .passThrough(notifiesKeypress: false))
    }

    @Test func mayusculasConOtraTeclaPasaComoEntrada() {
        #expect(decide(0, .shift, characters: "a") == .passThrough(notifiesKeypress: true))
    }

    // MARK: ⌘

    @Test(arguments: ["k", "f", "j", "w", "c", "+"])
    func losAtajosConComandoNoCuentanComoEntrada(_ characters: String) {
        #expect(decide(40, .command, characters: characters) == .passThrough(notifiesKeypress: false))
    }

    @Test(arguments: ["v", "V"])
    func pegarCuentaComoEntrada(_ characters: String) {
        #expect(decide(9, .command, characters: characters) == .passThrough(notifiesKeypress: true))
        #expect(decide(9, [.command, .shift], characters: characters) == .passThrough(notifiesKeypress: true))
    }

    @Test func comandoSinCaracteresNoCuentaComoEntrada() {
        #expect(decide(9, .command, characters: nil) == .passThrough(notifiesKeypress: false))
    }

    // MARK: Resto de teclas

    @Test(arguments: [
        Modifiers([]),
        Modifiers.control,
        Modifiers.option,
        Modifiers([.numericPad, .function]),
    ])
    func sinComandoCualquierTeclaCuentaComoEntrada(_ modifiers: TerminalKeyInput.Modifiers) {
        #expect(decide(8, modifiers, characters: "c") == .passThrough(notifiesKeypress: true))
        #expect(decide(123, modifiers, characters: nil) == .passThrough(notifiesKeypress: true))
    }

    // MARK: Modificadores

    /// Los bits tienen que coincidir con los de `NSEvent.ModifierFlags`: la app construye
    /// `Modifiers` con su `rawValue`.
    @Test func losBitsSonLosDeAppKit() {
        #expect(Modifiers.capsLock.rawValue == 0x1_0000)
        #expect(Modifiers.shift.rawValue == 0x2_0000)
        #expect(Modifiers.control.rawValue == 0x4_0000)
        #expect(Modifiers.option.rawValue == 0x8_0000)
        #expect(Modifiers.command.rawValue == 0x10_0000)
        #expect(Modifiers.numericPad.rawValue == 0x20_0000)
        #expect(Modifiers.help.rawValue == 0x40_0000)
        #expect(Modifiers.function.rawValue == 0x80_0000)
    }
}
