// Web counterpart: frontend/src/lib/share-recipients.ts.
import Foundation

public enum ShareRecipients {
    public static func eligible(
        _ chats: [Conversation], audience: ItemAudience, own: Bool, author: Person?,
        people: [Person], fixtureConnections: [[String]] = []
    ) -> [Conversation] {
        let eligibleIds: Set<String>?
        switch (audience, own) {
        case (.everyone, _):
            eligibleIds = nil
        case (.met, true):
            eligibleIds = Set(people.filter(\.connected).map(\.id))
        case (.close, true):
            eligibleIds = Set(people.filter { $0.closeFriend == true }.map(\.id))
        case (.met, false):
            eligibleIds = Set(MutualConnections.of(author, people: people, pairs: fixtureConnections).map(\.id))
        default:
            eligibleIds = []
        }
        return ChatMessages.recipients(chats).filter { chat in
            chat.enrolling != true && chat.group?.pending != true && !chat.personIds.isEmpty
                && (eligibleIds.map { Set(chat.personIds).isSubset(of: $0) } ?? true)
        }
    }
}
