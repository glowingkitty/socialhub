import Foundation

/// Selects locally visible text for native speech playback.
public enum ReadAloud {
    public static func text(_ message: Message, now: Date = Date()) -> String? {
        guard message.system == nil, message.call == nil, message.callTranscript == nil,
              message.details?.deleted != true, message.details?.expiry == nil,
              message.expiresAt.map({ $0 > now }) ?? true else { return nil }
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Take the unread suffix before opening the chat clears its badge.
    public static func unreadIDs(_ chat: Conversation) -> [String] {
        chat.messages.filter { $0.authorId != "me" && $0.system == nil }
            .suffix(max(0, chat.unread))
            .filter { text($0) != nil }
            .map(\.id)
    }

    /// Bound input into speakable pieces, retaining every character.
    public static func chunks(_ text: String) -> [String] {
        var rest = text[...]
        var result: [String] = []
        while !rest.isEmpty {
            let prefix = rest.prefix(240)
            let end = prefix.endIndex == rest.endIndex
                ? prefix.endIndex
                : prefix.lastIndex(where: { $0.isWhitespace }).map { rest.index(after: $0) } ?? prefix.endIndex
            let part = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            if !part.isEmpty { result.append(part) }
            rest = rest[end...]
        }
        return result
    }
}
