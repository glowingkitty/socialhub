// The chat list as this device last showed it, so Chats opens instantly (docs/specs/chat-list.md;
// web frontend/src/lib/backend/chat-list-cache.ts and real.ts `restoreChatList`/`snapshotChatList`).
//
// What: per chat its id, title, members, group name and thumbnail, the last message (preview line),
// the row's local state (unread, pinned, archived, muted, reminder) and the order; per chat partner
// the shown name and small picture. Only what is already decrypted on this device; nothing is sent.
// How it is kept is the app's part (`ChatListVault`): one sealed file (AES-GCM, key in the Keychain,
// this device only, Data Protection). Cleared on sign-out, account deletion and account change.
import Foundation

/// Where the app keeps the sealed list (CryptoKit + Keychain in the app; in memory in tests).
public protocol ChatListVault: Sendable {
    /// The list's plain bytes, or nil (none, or it doesn't open: then it is removed).
    func load() -> Data?
    func save(_ plain: Data) throws
    func clear()
}

/// An in-memory vault (tests, previews).
public final class MemoryChatListVault: ChatListVault, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    public init(_ data: Data? = nil) { self.data = data }
    public func load() -> Data? { lock.withLock { data } }
    public func save(_ plain: Data) throws { lock.withLock { data = plain } }
    public func clear() { lock.withLock { data = nil } }
}

public struct ChatListSnapshot: Codable, Equatable, Sendable {
    public static let version = 2
    public var v: Int
    /// The account (or online guest) the list belongs to; another one never sees it.
    public var account: String
    public var savedAt: Date
    public var chats: [CachedChat]
    public var people: [CachedPerson]

    public struct CachedChat: Codable, Equatable, Sendable {
        public var id: String
        public var personIds: [String]
        public var title: String
        public var waitingSince: String?
        /// Group name, admins and the photo thumbnail (bytes) with its record version.
        public var group: GroupMeta?
        public var community: ChatCommunity? = nil
        public var groupPhotoVersion: Int?
        public var enrolling: Bool?
        public var postQuantum: Bool
        public var listSequence: Int?
        /// Started through a profile link: "received" or "sent" (Conversation.link).
        public var link: String? = nil
        /// The other person is marked as met, so you can call (Conversation.met).
        public var met: Bool? = nil
        /// The last message (preview line), as the row showed it.
        public var last: CachedMessage?
        /// The row's local state and position.
        public var unread: Int
        public var pinned: Bool?
        public var archived: Bool?
        public var mutedUntil: String?
        public var reminder: String?
        /// The server's last activity (the list's order; optional so older caches decode).
        public var lastActivityAt: String? = nil
    }

    public struct CachedMessage: Codable, Equatable, Sendable {
        public var id: String
        public var authorId: String
        public var sender: String
        public var text: String
        public var createdAt: String
        public var attachment: String?
        public var system: GroupEvent?
        public var media: [ChatMedia]?
        public var stickerId: String?
        public var call: CallRecord?
        public var deleted: Bool?
        public var copiesDiffer: Bool?
        /// Disappearing messages: a cached preview vanishes on time too (docs/specs/disappearing-messages.md).
        public var expiresAt: String?
    }

    public struct CachedPerson: Codable, Equatable, Sendable {
        public var id: String
        public var coreId: String
        public var username: String
        public var cardName: String?
        public var name: String
        public var connected: Bool
        public var closeFriend: Bool
        /// Their shown picture's small JPEG (direct chat partners only).
        public var picture: Data?
        public var pictureAi: Bool
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decoded(_ data: Data) -> ChatListSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(ChatListSnapshot.self, from: data), snapshot.v == version,
              !snapshot.account.isEmpty else { return nil }
        return snapshot
    }
}

extension LiveSession {
    /// The account the cache is kept under: accounts and online guests (offline guests have no chats).
    public var chatListAccount: String? { online ? status?.accountId : nil }

    /// The list as it is now, for the vault (nil before the first sync: only confirmed lists are
    /// saved). `conversations` carries the app's row state (unread, pinned, archived, muted).
    /// `transcript`: this account's saved transcript of voice message `index` of a message (the
    /// receiver's fallback), kept with the cached last message so its preview shows it at once
    /// (docs/specs/voice-transcription.md "Previews"); the one inside the message wins.
    public func chatListSnapshot(conversations: [Conversation], now: Date = Date(),
                                 transcript: (_ messageId: String, _ index: Int) -> VoiceTranscript? = { _, _ in nil }) -> ChatListSnapshot? {
        guard chatsSynced, !chatsFromCache, let account = chatListAccount else { return nil }
        let rows = Dictionary(conversations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var partners = Set<String>()
        let cached = chats.map { chat -> ChatListSnapshot.CachedChat in
            let row = rows[chat.id]
            chat.personIds.forEach { partners.insert($0) }
            // Never a message still on its way (it isn't the server's yet).
            let last = chat.messages.last(where: { $0.upload == nil && $0.messageSummary == nil && $0.callSummary == nil }).map { message in
                let media = message.media.map { items in
                    items.enumerated().map { index, item -> ChatMedia in
                        guard item.kind == .audio, (item.transcript?.text ?? "").isEmpty,
                              let saved = transcript(message.id, index), !saved.text.isEmpty else { return item }
                        var item = item
                        item.transcript = saved
                        return item
                    }
                }
                return ChatListSnapshot.CachedMessage(id: message.id, authorId: message.authorId, sender: message.sender, text: message.text,
                                                      createdAt: message.createdAt, attachment: message.attachment, system: message.system,
                                                      media: media, stickerId: message.stickerId, call: message.call, deleted: message.details?.deleted, copiesDiffer: message.details?.copiesDiffer,
                                                      expiresAt: message.expiresAt)
            }
            var group = chat.group
            group?.joinRequests = nil
            group?.inviteLink = nil
            return ChatListSnapshot.CachedChat(id: chat.id, personIds: chat.personIds, title: chat.title, waitingSince: chat.waitingSince,
                                               group: group, community: chat.community, groupPhotoVersion: groupPhotos[chat.id]?.version, enrolling: chat.enrolling,
                                               postQuantum: chat.postQuantum, listSequence: chat.listSequence, link: chat.link, met: chat.met, last: last,
                                               unread: row?.unread ?? 0, pinned: row?.pinned, archived: row?.archived,
                                               mutedUntil: row?.mutedUntil, reminder: row?.reminder, lastActivityAt: chat.lastActivityAt)
        }
        let direct = Set(chats.filter { $0.group == nil }.compactMap(\.personIds.first))
        let people = self.people.filter { partners.contains($0.id) }.map { person in
            ChatListSnapshot.CachedPerson(id: person.id, coreId: person.coreId, username: person.username, cardName: person.cardName,
                                          name: person.name, connected: person.connected, closeFriend: person.closeFriend,
                                          picture: direct.contains(person.id) ? profileImageStore.data(person.picture) : nil,
                                          pictureAi: person.pictureAi)
        }
        return ChatListSnapshot(v: ChatListSnapshot.version, account: account, savedAt: now, chats: cached, people: people)
    }

    /// Shows a cached list until the first sync replaces it. Only before anything is on screen,
    /// and never another account's (`expectedAccount`: the account the core opened, if known yet).
    /// Returns the rows' local state for the app (unread, pinned …), or nil when not applied.
    @discardableResult
    public func restoreChatList(_ snapshot: ChatListSnapshot, expectedAccount: String?) -> [Conversation]? {
        guard !chatsSynced, chats.isEmpty else { return nil }
        if let expectedAccount, expectedAccount != snapshot.account { return nil }
        for person in snapshot.people where !people.contains(where: { $0.id == person.id }) {
            let path = person.picture.map { profileImageStore.add($0, name: "cached-\(person.coreId)") } // i18n-ignore: file name
            people.append(LivePerson(id: person.id, coreId: person.coreId, username: person.username, cardName: person.cardName,
                                     name: person.name, connected: person.connected, closeFriend: person.closeFriend,
                                     picture: path, pictureAi: person.pictureAi && path != nil))
        }
        chats = snapshot.chats.map { cached in
            if let photo = cached.group?.photo { groupPhotos[cached.id] = (cached.groupPhotoVersion ?? 0, photo) }
            let last = cached.last.map {
                var message = LiveMessage(id: $0.id, authorId: $0.authorId, sender: $0.sender, text: $0.text, createdAt: $0.createdAt,
                            attachment: $0.attachment, system: $0.system, media: $0.media, stickerId: $0.stickerId, call: $0.call,
                            expiresAt: $0.expiresAt)
                if $0.deleted == true {
                    var details = ChatMessageDetails()
                    details.deleted = true
                    details.copiesDiffer = $0.copiesDiffer
                    message.details = details
                }
                return message
            }
            return LiveChat(id: cached.id, personIds: cached.personIds, title: cached.title, messages: last.map { [$0] } ?? [],
                            waitingSince: cached.waitingSince, group: cached.group, community: cached.community, enrolling: cached.enrolling,
                            postQuantum: cached.postQuantum, listSequence: cached.listSequence,
                            previewOnly: last == nil ? nil : true, link: cached.link, met: cached.met,
                            lastActivityAt: cached.lastActivityAt)
        }
        chatsFromCache = true
        chatsCachedAt = Date()
        onChange?()
        return snapshot.chats.map { cached in
            Conversation(id: cached.id, personIds: cached.personIds, title: cached.title, unread: cached.unread, messages: [],
                         pinned: cached.pinned, archived: cached.archived, mutedUntil: cached.mutedUntil, reminder: cached.reminder,
                         waitingSince: cached.waitingSince, serverWaiting: true, community: cached.community, link: cached.link, met: cached.met,
                         lastActivityAt: cached.lastActivityAt)
        }
    }

    /// The core opened another account (or none): the cached rows on screen go at once.
    public func dropCachedChats() {
        guard chatsFromCache else { return }
        chats = []
        groupPhotos = [:]
        chatsFromCache = false
        onChange?()
    }
}
