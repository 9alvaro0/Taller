import Foundation

/// Una sesión persistida: una carpeta de repo y el estado de Claude en ella.
public struct SessionRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var path: String
    public var claudeSessionID: String?
    public var claudeWasRunning: Bool
    /// Argumentos extra para `claude` en este repo (p. ej. `--model opus`), tal como los
    /// escribe el usuario: van a la línea de órdenes sin entrecomillar. `nil` si no hay.
    public var claudeArguments: String?

    public init(
        id: UUID = UUID(),
        path: String,
        claudeSessionID: String? = nil,
        claudeWasRunning: Bool = false,
        claudeArguments: String? = nil
    ) {
        self.id = id
        self.path = path
        self.claudeSessionID = claudeSessionID
        self.claudeWasRunning = claudeWasRunning
        self.claudeArguments = Self.cleanArguments(claudeArguments)
    }

    /// Una sola línea sin espacios sobrantes; vacío pasa a `nil`. Un salto de línea partiría la
    /// orden en dos, así que se sustituye por un espacio.
    public static func cleanArguments(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let oneLine = raw.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return oneLine.isEmpty ? nil : oneLine
    }

    /// Por qué estos argumentos romperían la orden de arranque, o `nil` si son válidos. Van
    /// dentro de `claude …; exec "$SHELL" -l`, así que fuera de comillas no pueden llevar nada
    /// que corte o comente la orden (`; & | # < > ( )` o comillas invertidas) ni dejar una
    /// comilla o una `\` final sin cerrar.
    ///
    /// Dentro de comillas dobles la shell sigue sustituyendo órdenes, así que ahí tampoco se
    /// admite un `$(` ni una comilla invertida sin escapar: la orden se ejecutaría en cada
    /// arranque de la sesión. `$((…))` (aritmética) empieza por `$(` y cae con él. Sí se admite
    /// la expansión de variables (`"$HOME/x"`, `"${VAR}"`), las formas escapadas (`\$(`,
    /// `` \` ``) y cualquier cosa entre comillas simples, que es literal.
    public static func argumentsProblem(_ raw: String?) -> String? {
        guard let args = cleanArguments(raw) else { return nil }
        var quote: Character?
        var escaped = false
        // Si el carácter anterior, dentro de comillas dobles, fue un `$` sin escapar.
        var dollar = false
        for c in args {
            if escaped { escaped = false; continue }
            switch quote {
            case "'":
                if c == "'" { quote = nil }
            case "\"":
                if c == "\\" {
                    escaped = true
                } else if c == "\"" {
                    quote = nil
                } else if c == "`" || (c == "(" && dollar) {
                    let found = c == "`" ? "`" : "$("
                    return "No se admite «\(found)» dentro de comillas dobles: ejecutaría una orden en cada arranque."
                }
                dollar = c == "$"
            default:
                switch c {
                case "\\": escaped = true
                case "'", "\"": quote = c
                case ";", "&", "|", "#", "<", ">", "(", ")", "`":
                    return "No se admite «\(c)» fuera de comillas: cortaría la orden de arranque."
                default: break
                }
            }
        }
        if quote != nil { return "Falta cerrar una comilla." }
        if escaped { return "No puede terminar en «\\»." }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, path, claudeSessionID, claudeWasRunning, claudeArguments
    }

    /// Tolera ficheros antiguos: las claves opcionales que falten toman su valor por defecto.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        path = try c.decode(String.self, forKey: .path)
        claudeSessionID = try c.decodeIfPresent(String.self, forKey: .claudeSessionID)
        claudeWasRunning = try c.decodeIfPresent(Bool.self, forKey: .claudeWasRunning) ?? false
        claudeArguments = Self.cleanArguments(try c.decodeIfPresent(String.self, forKey: .claudeArguments))
    }
}
