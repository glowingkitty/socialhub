import Foundation

/// Selects locally visible messages for native speech playback.
public enum ReadAloud {
    public enum Content: Equatable, Sendable {
        case speech(String)
        case voice([Int])
    }

    public static func content(_ message: Message, now: Date = Date()) -> Content? {
        guard message.system == nil, message.call == nil, message.callTranscript == nil, message.callSummary == nil, message.messageSummary == nil,
              message.details?.deleted != true, !message.isUnsent, message.chatPlace == nil, message.sticker == nil,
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

    public static func canStart(_ message: Message, now: Date = Date()) -> Bool {
        text(message, now: now) != nil
    }

    /// Whether the unread snapshot (first unread through its end) holds anything the chain
    /// speaks: incoming text or a voice recording. Images, files, stickers, call events and
    /// the like alone give no "Speak new messages". Rows not loaded yet count as speakable.
    public static func hasSpeakableUnread(in messages: [Message], from first: String, through end: UnreadEnd,
                                          now: Date = Date()) -> Bool {
        guard let start = messages.firstIndex(where: { $0.id == first }) else { return true }
        guard let last = messages.lastIndex(where: { $0.id == end.id }), start <= last else { return true }
        return messages[start...last].contains { $0.authorId != "me" && end.includes($0) && content($0, now: now) != nil }
    }

    public static func messageIDs(in chat: Conversation, startingAt id: String) -> [String] {
        guard let start = chat.messages.firstIndex(where: { $0.id == id }), canStart(chat.messages[start]) else { return [] }
        return chat.messages[start...].map(\.id)
    }

    /// The inclusive end of the opening unread snapshot. Sequence protects the cutoff if
    /// that last row is subsequently deleted from the local history.
    public struct UnreadEnd: Sendable {
        public let id: String
        private let sequence: Int?

        public init(_ message: Message) {
            id = message.id
            sequence = message.details?.sequence
        }

        public func includes(_ message: Message) -> Bool {
            guard let sequence, let position = message.details?.sequence else { return true }
            return position <= sequence
        }

        /// A fully visible range of recordings can play before any speech model is installed.
        public func isRecordingsOnly(from first: String, in history: [Message], paged: Bool) -> Bool {
            guard let start = history.firstIndex(where: { $0.id == first }),
                  let end = history.lastIndex(where: { $0.id == id }), start <= end else { return false }
            let rows = history[start...end]
            if paged {
                let sequences = rows.compactMap { $0.details?.sequence }
                guard sequences.count == rows.count,
                      zip(sequences, sequences.dropFirst()).allSatisfy({ $0.1 - $0.0 == 1 }) else { return false }
            }
            return rows.contains { row in
                guard row.authorId != "me", case .voice = ReadAloud.content(row) else { return false }
                return true
            } && rows.allSatisfy { $0.authorId == "me" || ReadAloud.text($0) == nil }
        }

        public func clips(in page: [Message]) -> (clips: [Clip], reachedEnd: Bool) {
            var result: [Clip] = []
            for message in page {
                if !includes(message) { return (result, true) }
                if message.authorId != "me" { result.append(contentsOf: ReadAloud.clips(for: message)) }
                if message.id == id { return (result, true) }
            }
            return (result, false)
        }
    }

    public enum Voice: String, Sendable {
        case f1 = "F1", f2 = "F2", f3 = "F3", f4 = "F4", f5 = "F5"
        case m1 = "M1", m2 = "M2", m3 = "M3", m4 = "M4", m5 = "M5"

        public static let fallback = Voice.f1
        public static let own = Voice.f5

        public static func assign(chatID: String, participants: Set<String>,
                                  visibleGender: (String) -> PeopleGender?) -> [String: Voice] {
            var result: [String: Voice] = ["me": .own]
            var used: Set<Voice> = [.fallback, .own]
            for id in participants.sorted() where id != "me" {
                let pool: [Voice]
                switch visibleGender(id) {
                case .woman: pool = [.f2, .f3, .f4]
                case .man: pool = [.m1, .m2, .m3, .m4, .m5]
                default:
                    result[id] = .fallback
                    continue
                }
                // Swift's Hasher is seeded per process. FNV-1a gives repeatable
                // preferences, and the sorted roster resolves collisions consistently.
                let seed = (chatID + "\u{0}" + id).utf8.reduce(UInt64(14695981039346656037)) {
                    ($0 ^ UInt64($1)) &* 1099511628211
                }
                let preferred = Int(seed % UInt64(pool.count))
                let options = pool[preferred...] + pool[..<preferred]
                let voice = options.first { !used.contains($0) } ?? pool[preferred]
                result[id] = voice
                used.insert(voice)
            }
            return result
        }
    }

    public struct Clip: Equatable, Sendable {
        public enum Source: Equatable, Sendable {
            case speech(String)
            case voice(Int)
        }

        public let messageID: String
        public let authorID: String
        public let content: Content
        public let source: Source
        private let attachment: ChatMedia?

        fileprivate init(message: Message, content: Content, source: Source) {
            messageID = message.id
            authorID = message.authorId
            self.content = content
            self.source = source
            if case .voice(let index) = source { attachment = message.media?[index] }
            else { attachment = nil }
        }

        public func matches(_ message: Message) -> Bool {
            guard message.id == messageID, message.authorId == authorID, ReadAloud.content(message) == content else { return false }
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
