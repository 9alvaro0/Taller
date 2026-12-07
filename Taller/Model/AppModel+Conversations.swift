import Foundation
import TallerCore

/// Retomar conversaciones antiguas de Claude Code en una sesión nueva.
extension AppModel {
    /// Sesión que tiene abierta esa conversación de Claude Code, si alguna: la que la tiene en el
    /// registro o la que la pidió retomar (aunque Claude Code le diera otro id al bifurcarla).
    func session(forConversation conversationID: String) -> UUID? {
        registry.records.first { $0.claudeSessionID == conversationID }?.id
            ?? sessions.first { $0.requestedConversationID == conversationID }?.id
    }

    /// Conversaciones abiertas en alguna sesión, con las ids pedidas al retomar.
    var openConversationIDs: Set<String> {
        Set(registry.records.compactMap(\.claudeSessionID) + sessions.compactMap(\.requestedConversationID))
    }
}
