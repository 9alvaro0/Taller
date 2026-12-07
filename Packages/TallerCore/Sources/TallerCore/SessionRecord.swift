import Foundation

/// Una sesión persistida: una carpeta de repo y el estado de Claude en ella.
public struct SessionRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var path: String
    public var claudeSessionID: String?
    public var claudeWasRunning: Bool

    public init(
        id: UUID = UUID(),
        path: String,
        claudeSessionID: String? = nil,
        claudeWasRunning: Bool = false
    ) {
        self.id = id
        self.path = path
        self.claudeSessionID = claudeSessionID
        self.claudeWasRunning = claudeWasRunning
    }

    enum CodingKeys: String, CodingKey {
        case id, path, claudeSessionID, claudeWasRunning
    }

    /// Tolera ficheros antiguos: las claves opcionales que falten toman su valor por defecto.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        path = try c.decode(String.self, forKey: .path)
        claudeSessionID = try c.decodeIfPresent(String.self, forKey: .claudeSessionID)
        claudeWasRunning = try c.decodeIfPresent(Bool.self, forKey: .claudeWasRunning) ?? false
    }
}
