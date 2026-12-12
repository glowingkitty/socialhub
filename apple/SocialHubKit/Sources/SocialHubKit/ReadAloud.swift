import Foundation

/// Selects locally visible text for native speech playback.
public enum ReadAloud {
    public enum Content: Equatable, Sendable {
        case speech(String)
        case voice([Int])
    }

    public static func content(_ message: Message, now: Date = Date()) -> Content? {
        guard message.system == nil, message.call == nil, message.callTranscript == nil, message.callSummary == nil,
              message.details?.deleted != true,
              message.details?.expiry.map({ $0.status == .opened && !$0.expired(at: now) }) ?? true,
              message.expiresAt.map({ $0 > now }) ?? true else { return nil }
        let audio = (message.media ?? []).indices.filter { message.media?[$0].kind == .audio }
        if !audio.isEmpty { return .voice(audio) }
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : .speech(text)
    }

    public static func text(_ message: Message, now: Date = Date()) -> String? {
        guard case .speech(let text) = content(message, now: now) else { return nil }
        return text
    }

    public static func messageIDs(in chat: Conversation, startingAt id: String) -> [String] {
        guard let start = chat.messages.firstIndex(where: { $0.id == id }), text(chat.messages[start]) != nil else { return [] }
        return chat.messages[start...].map(\.id)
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
