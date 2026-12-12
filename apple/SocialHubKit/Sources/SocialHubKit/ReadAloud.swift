import Foundation

/// Selects locally visible incoming messages for native speech playback.
public enum ReadAloud {
    public enum Content: Equatable, Sendable {
        case speech(String)
        case voice([Int])
    }

    public static func content(_ message: Message, now: Date = Date()) -> Content? {
        guard message.authorId != "me", message.system == nil, message.call == nil, message.callTranscript == nil, message.callSummary == nil,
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
        guard let start = chat.messages.firstIndex(where: { $0.id == id }), content(chat.messages[start]) != nil else { return [] }
        return chat.messages[start...].filter { $0.authorId != "me" }.map(\.id)
    }

    public struct Clip: Equatable, Sendable {
        public enum Source: Equatable, Sendable {
            case speech(String)
            case voice(Int)
        }

        public let messageID: String
        public let content: Content
        public let source: Source
        private let attachment: ChatMedia?

        fileprivate init(message: Message, content: Content, source: Source) {
            messageID = message.id
            self.content = content
            self.source = source
            if case .voice(let index) = source { attachment = message.media?[index] }
            else { attachment = nil }
        }

        public func matches(_ message: Message) -> Bool {
            guard message.id == messageID, ReadAloud.content(message) == content else { return false }
            if case .voice(let index) = source { return message.media?[index] == attachment }
            return true
        }
    }

    public static func clips(for message: Message) -> [Clip] {
        guard let content = content(message) else { return [] }
        let sources: [Clip.Source]
        switch content {
        case .speech(let text): sources = chunks(text).map(Clip.Source.speech)
        case .voice(let indices): sources = indices.map(Clip.Source.voice)
        }
        return sources.map { Clip(message: message, content: content, source: $0) }
    }

    /// Track navigation works at message boundaries, including multi-clip messages.
    public static func adjacentMessage(in clips: [Clip], at index: Int, forward: Bool,
                                       available: (Clip) -> Bool) -> Int? {
        guard clips.indices.contains(index) else { return nil }
        let current = clips[index].messageID
        func isAdjacent(_ position: Int) -> Bool { clips[position].messageID != current && available(clips[position]) }
        let candidate = forward
            ? clips.indices.dropFirst(index + 1).first(where: isAdjacent)
            : clips.indices.prefix(index).last(where: isAdjacent)
        guard let candidate else { return nil }
        return clips.firstIndex { $0.messageID == clips[candidate].messageID }
    }

    public struct Transport: Equatable, Sendable {
        public private(set) var paused = false
        private var resumeAfterInterruption = false

        public init() {}

        public mutating func pause() {
            paused = true
            resumeAfterInterruption = false
        }

        public mutating func resume() {
            paused = false
            resumeAfterInterruption = false
        }

        public mutating func interruptionBegan() {
            if !paused { resumeAfterInterruption = true }
            paused = true
        }

        public mutating func interruptionEnded(shouldResume: Bool) -> Bool {
            let resume = resumeAfterInterruption && shouldResume
            resumeAfterInterruption = false
            return resume
        }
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
