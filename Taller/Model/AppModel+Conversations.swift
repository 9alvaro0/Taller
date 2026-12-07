import Foundation
import TallerCore

/// Retomar conversaciones antiguas de Claude Code en una sesión nueva.
extension AppModel {
    /// Conversación de Claude Code de la sesión (la que retoma al reabrir), si se sabe.
    func claudeSessionID(for id: UUID) -> String? {
        registry.records.first { $0.id == id }?.claudeSessionID
    }

    /// Sesión que tiene abierta esa conversación de Claude Code, si alguna.
    func session(forConversation conversationID: String) -> UUID? {
        registry.records.first { $0.claudeSessionID == conversationID }?.id
    }
}
