import Foundation

/// Qué hace Taller con una pulsación de tecla cuando una terminal tiene el teclado.
///
/// Es la parte pura del monitor de teclado de la app (`TerminalKeyMonitor`): recibe los datos
/// del evento y decide; quien lo llama ejecuta la decisión sobre la vista de la terminal.
public enum TerminalKeyInput {
    /// Modificadores de un evento de teclado, con los mismos bits que
    /// `NSEvent.ModifierFlags` (TallerCore no depende de AppKit). Se construye con el
    /// `rawValue` de los modificadores ya filtrados con `.deviceIndependentFlagsMask`.
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: UInt

        public init(rawValue: UInt) {
            self.rawValue = rawValue
        }

        public static let capsLock = Modifiers(rawValue: 1 << 16)
        public static let shift = Modifiers(rawValue: 1 << 17)
        public static let control = Modifiers(rawValue: 1 << 18)
        public static let option = Modifiers(rawValue: 1 << 19)
        public static let command = Modifiers(rawValue: 1 << 20)
        public static let numericPad = Modifiers(rawValue: 1 << 21)
        public static let help = Modifiers(rawValue: 1 << 22)
        public static let function = Modifiers(rawValue: 1 << 23)
    }

    public enum Decision: Equatable, Sendable {
        /// ⇧↵: cuenta como pulsación, se envía `shiftReturnSequence` a la terminal y el
        /// evento se consume (no llega a SwiftTerm).
        case sendShiftReturn
        /// El evento sigue su camino sin tocar; `notifiesKeypress` dice si cuenta como
        /// entrada de teclado del usuario.
        case passThrough(notifiesKeypress: Bool)
    }

    /// ESC + CR: lo que Claude Code entiende como salto de línea sin enviar el mensaje.
    public static let shiftReturnSequence = "\u{1b}\r"

    /// Códigos de tecla de Return y del Enter del teclado numérico.
    public static let returnKeyCodes: Set<UInt16> = [36, 76]

    /// - Parameters:
    ///   - keyCode: código de tecla del evento.
    ///   - modifiers: modificadores independientes del dispositivo.
    ///   - hasMarkedText: si hay una composición de IME en curso en la terminal.
    ///   - charactersIgnoringModifiers: los caracteres del evento sin modificadores.
    public static func decide(
        keyCode: UInt16,
        modifiers: Modifiers,
        hasMarkedText: Bool,
        charactersIgnoringModifiers: String?
    ) -> Decision {
        // Solo ⇧ exacto. Durante una composición de IME el ↵ lo gestiona el método de entrada.
        if returnKeyCodes.contains(keyCode) && modifiers == .shift && !hasMarkedText {
            return .sendShiftReturn
        }
        // ⌘ solo cuenta como entrada de teclado si pega (⌘V); el resto son atajos.
        let isInput = !modifiers.contains(.command) || charactersIgnoringModifiers?.lowercased() == "v"
        return .passThrough(notifiesKeypress: isInput)
    }
}
