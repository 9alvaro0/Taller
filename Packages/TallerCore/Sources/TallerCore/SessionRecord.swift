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
}
