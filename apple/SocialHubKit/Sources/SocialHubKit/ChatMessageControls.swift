// Wire and fixture presentation for encrypted chat controls. Web: types.ts, backend/real.ts.
import Foundation

public struct ChatMediaPolicy: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable { case once, timed }
    public var kind: Kind
    public var seconds: Int?

    public static let once = Self(kind: .once)
    public static func timed(_ seconds: Int) -> Self { Self(kind: .timed, seconds: seconds) }
    public var wire: JSONValue {
        var fields: [String: JSONValue] = ["kind": .string(kind.rawValue)]
        if let seconds { fields["seconds"] = .number(Double(seconds)) }
        return .object(fields)
    }
}

public struct ChatMediaExpiry: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Hashable, Sendable { case unopened, sent, opened, expired }
    public var policy: ChatMediaPolicy
    public var status: Status
    public var endsAt: Date?
    public init(policy: ChatMediaPolicy, status: Status, endsAt: Date? = nil) {
        self.policy = policy; self.status = status; self.endsAt = endsAt
    }
    init?(_ value: JSONValue) {
        guard let kind = value["policy"]["kind"].text.flatMap(ChatMediaPolicy.Kind.init(rawValue:)),
              let status = value["status"].text.flatMap(Status.init(rawValue:)) else { return nil }
        self.init(policy: ChatMediaPolicy(kind: kind, seconds: value["policy"]["seconds"].int),
                  status: status, endsAt: value["ends_at"].double.map { Date(timeIntervalSince1970: $0 / 1000) })
    }

    public func expired(at now: Date) -> Bool {
        status == .expired || (endsAt.map { now >= $0 } ?? false)
    }
}

public struct ChatReaction: Codable, Hashable, Identifiable, Sendable {
    public struct Person: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var name: String
    }
    public var id: String { emoji }
    public var emoji: String
    public var people: [Person]
    public var mine: Bool

    static func applying(_ emoji: String, active: Bool, to reactions: [Self]?) -> [Self] {
        var next = (reactions ?? []).compactMap { reaction -> Self? in
            guard (active && reaction.mine) || reaction.emoji == emoji else { return reaction }
            var others = reaction
            others.people.removeAll { $0.id == "me" }
            others.mine = false
            return others.people.isEmpty ? nil : others
        }
        guard active else { return next }
        let me = Person(id: "me", name: L10n.Chats.you)
        if let index = next.firstIndex(where: { $0.emoji == emoji }) {
            next[index].mine = true
            next[index].people.append(me)
        } else {
            next.append(Self(emoji: emoji, people: [me], mine: true))
        }
        return next
    }
}

public struct ChatMessageDetails: Codable, Hashable, Sendable {
    public var sequence: Int?
    public var replyTo: String?
    public var linkPreview: ChatLinkPreview?
    public var place: ChatPlace?
    /// Spaces and events named with "@" (docs/specs/chat-mentions.md).
    public var mentions: [ChatMention]?
    /// A shared post, event, space or project (docs/specs/chat-shared-items.md).
    public var shared: SharedItem?
    public var edited: Bool?
    public var editedAt: Int?
    public var deleted: Bool?
    /// Its two encrypted copies don't match: a notice instead of a text, shown like a deleted
    /// message (docs/specs/chat-same-message.md).
    public var copiesDiffer: Bool?
    public var pinnedAt: Int?
    public var forwarded: Bool?
    public var canEdit: Bool?
    public var canDelete: Bool?
    public var reactions: [ChatReaction]?
    public var expiry: ChatMediaExpiry?
    /// The first message of a chat opened by an accepted message request (web
    /// `Message.messageRequest`; docs/specs/message-requests.md): "Message request" above it.
    public var messageRequest: Bool?
    /// A reply to a profile picture: the owner and picture ids (docs/specs/profile-picture-history.md).
    public var pictureReply: PictureReply?

    public init() {}

    public init(wire: JSONValue, personId: (String) -> String) {
        sequence = wire["sequence"].int
        replyTo = wire["reply_to"].text
        linkPreview = ChatLinkPreview(wire: wire["link_preview"])
        place = ChatPlace(wire: wire["place"])
        let mentions = (wire["mentions"].array ?? []).compactMap(ChatMention.init(wire:))
        self.mentions = mentions.isEmpty ? nil : mentions
        shared = SharedItem(wire: wire["shared"])
        edited = wire["edited"].bool
        editedAt = wire["edited_at"].int
        deleted = wire["deleted"].bool
        copiesDiffer = wire["copies_differ"].bool
        pinnedAt = wire["pinned_at"].int
        forwarded = wire["forwarded"].bool
        canEdit = wire["can_edit"].bool
        canDelete = wire["can_delete"].bool
        expiry = ChatMediaExpiry(wire["media_expiry"])
        messageRequest = wire["message_request"].bool == true ? true : nil
        pictureReply = PictureReply(wire: wire["picture_reply"]) ?? PictureReply(wire: wire["body"]["picture_reply"])
        reactions = wire["reactions"].array?.compactMap { reaction in
            guard let emoji = reaction["emoji"].text else { return nil }
            let people: [ChatReaction.Person] = (reaction["people"].array ?? []).compactMap { person in
                guard let id = person["id"].text, let name = person["name"].text else { return nil }
                return .init(id: personId(id), name: name)
            }
            return ChatReaction(emoji: emoji, people: people, mine: reaction["mine"].bool == true)
        }
    }
}

public enum ChatMessageAction: Sendable {
    case edit(String, String), delete(String), hide([String]), clear(Int), pin(String, Bool)
    case react(String, String, Bool), openMedia(String), closeMedia(String)

    public var wire: JSONValue {
        switch self {
        case let .edit(id, text): ["kind":"edit", "message":.string(id), "text":.string(text)]
        case let .delete(id): ["kind":"delete", "message":.string(id)]
        case let .hide(ids): ["kind":"hide", "messages":.array(ids.map(JSONValue.string))]
        case let .clear(sequence): ["kind":"clear", "through":.number(Double(sequence))]
        case let .pin(id, value): ["kind":"pin", "message":.string(id), "pinned":.bool(value)]
        case let .react(id, emoji, active): ["kind":"react", "message":.string(id), "emoji":.string(emoji), "active":.bool(active)]
        case let .openMedia(id): ["kind":"open_media", "message":.string(id)]
        case let .closeMedia(id): ["kind":"close_media", "message":.string(id)]
        }
    }
}

extension Message {
    public var isUnsent: Bool { upload.map { $0.phase != .sent } ?? false }

    public var mayEdit: Bool {
        !isUnsent && details?.place == nil && (details?.canEdit ?? (mayDelete && sticker == nil && media?.isEmpty != false && !text.isEmpty))
    }

    public var mayDelete: Bool {
        !isUnsent && (details?.canDelete ?? (authorId == "me" && details?.deleted != true
            && (sentAt.map { Date().timeIntervalSince($0) < 86_400 } ?? false)))
    }

    /// Someone else's message, view-once media included. Stickers have their own Report.
    public var mayReport: Bool { authorId != "me" && (details?.deleted != true || details?.copiesDiffer == true) && sticker == nil && system == nil && call == nil }
    public var mayForward: Bool { !isUnsent && details?.expiry == nil && details?.deleted != true && system == nil && call == nil }
}

extension Conversation {
    /// Local fixture actions use the same presentation fields as the live Rust projection.
    public mutating func applyFixtureAction(_ action: ChatMessageAction) {
        func update(_ id: String, _ apply: (inout Message, inout ChatMessageDetails) -> Void) {
            guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
            var detail = messages[index].details ?? ChatMessageDetails()
            apply(&messages[index], &detail)
            messages[index].details = detail
        }
        switch action {
        case let .hide(ids): messages.removeAll { ids.contains($0.id) }
        case let .clear(sequence):
            // For everyone (docs/specs/chat-clear.md): the messages go, a clear line stays.
            messages.removeAll { ($0.details?.sequence ?? 0) <= sequence }
            var line = ChatMessages.make(text: "")
            line.system = GroupEvent(type: .cleared, through: sequence)
            var detail = ChatMessageDetails()
            detail.sequence = Int(Date().timeIntervalSince1970 * 1000)
            line.details = detail
            messages.append(line)
        case let .edit(id, text):
            update(id) {
                $0.text = text
                $1.linkPreview = nil
                $1.place = nil
                $1.edited = true
                $1.editedAt = Int(Date().timeIntervalSince1970 * 1000)
            }
        case let .delete(id):
            update(id) { message, detail in
                message.text = L10n.Chats.thisMessageDeleted; message.media = nil; message.sticker = nil
                detail.deleted = true; detail.expiry = nil; detail.pinnedAt = nil; detail.reactions = nil
            }
        case let .pin(id, value):
            update(id) { _, detail in detail.pinnedAt = value ? Int(Date().timeIntervalSince1970 * 1000) : nil }
        case let .react(id, emoji, active):
            update(id) { _, detail in
                detail.reactions = ChatReaction.applying(emoji, active: active, to: detail.reactions)
            }
        case let .openMedia(id):
            update(id) { _, detail in
                detail.expiry?.status = .opened
                if let seconds = detail.expiry?.policy.seconds { detail.expiry?.endsAt = Date().addingTimeInterval(Double(seconds)) }
            }
        case let .closeMedia(id):
            update(id) { message, detail in
                detail.expiry?.status = .expired; message.media = nil; message.text = ""
            }
        }
    }
}
