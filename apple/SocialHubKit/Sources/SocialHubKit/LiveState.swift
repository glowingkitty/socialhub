// Live core results in the app's `DemoState`, so the existing screens render live connections
// and chats exactly like fixtures (web real.ts `rememberPerson` / `applyChat` / `readChat` write
// into the `demo` store the same way). Live data is never written to the demo JSON: the web's
// real build persists nothing plaintext either; the encrypted core journal is the only record.
//
// Web counterparts: frontend/src/lib/backend/real.ts (rememberPerson, applyChat, readChat,
// initializeRealBackend), frontend/src/lib/demo.ts (no persistence in the real build)
import Foundation

extension Person {
    /// A person known only by name and username (a live connection, a scanned code): no photo,
    /// no location or details.
    public static func live(id: String, name: String, handle: String, connected: Bool = false,
                            closeFriend: Bool = false) -> Person {
        Person(id: id, name: name, handle: handle, location: "", tagline: "", about: "", avatar: "", cover: "",
               connected: connected, following: false, mutual: 0, interests: [], closeFriend: closeFriend)
    }
}

extension LivePerson {
    /// The person-shaped card the screens show: username, their shown profile picture (none:
    /// the initials placeholder) and the interests they show you.
    public var asPerson: Person {
        var person = Person.live(id: id, name: name, handle: username, connected: connected, closeFriend: closeFriend)
        person.mutualIds = mutualIds
        person.avatar = picture ?? ""
        person.avatarAi = picture != nil && pictureAi ? true : nil
        person.filterProfile = filterProfile
        person.privateFilterProfile = privateFilterProfile
        person.interests = interests
        person.privateInterests = privateInterests
        person.privateAbout = privateAbout
        person.privateHomeCity = privateHomeCity
        person.currentCity = sharedCity
        person.privateStory = privateStory
        person.verified = picture != nil ? verified : nil
        person.background = background
        person.meetingPlace = meetingPlace
        // A card carries the address only when its owner allows this account (people-map.md).
        person.homeAddress = homeAddress
        person.homeAddressVisibility = homeAddress == nil ? nil : .met
        person.connectedAt = connectedAt
        person.guest = anonymous ? true : nil
        person.lastSeen = lastSeen
        return person
    }
}

extension LiveMessage {
    var sentDate: Date? {
        SharedFormatters.parseISO(createdAt)
    }

    public func asMessage(timeZone: TimeZone = .current) -> Message {
        let date = sentDate
        var message = Message(id: id, authorId: authorId, text: text,
                              time: date.map { ChatMessages.clock($0, timeZone: timeZone) } ?? "", sentAt: date, system: system, media: media)
        message.sticker = ownSticker ?? stickerId.flatMap(StickerCatalog.sticker)
        message.call = call
        message.callTranscript = callTranscript
        message.callSummary = callSummary
        message.messageSummary = messageSummary
        message.attachment = attachment
        message.details = details
        message.upload = upload
        message.expiresAt = DisappearingTimer.parseExpiry(expiresAt)
        return message
    }
}

public enum LiveMirror {
    public static let personPrefix = "acct:"

    /// Replaces the live people and all conversations of `state` with the session's. Local chat
    /// list choices (pinned, archived, muted; the reminder for guests) stay; new incoming messages in a chat
    /// that is not open count as unread.
    /// `reminders`: the account's synced manual reminders (chat id → ISO time); nil for guests,
    /// who keep the reminder on this device.
    public static func apply(people: [LivePerson], chats: [LiveChat], openChatId: String?,
                             reminders: [String: String]? = nil,
                             to state: inout DemoState, timeZone: TimeZone = .current) {
        let kept = state.people.filter { !$0.id.hasPrefix(personPrefix) }
        let live = people.map(\.asPerson)
        if state.people != kept + live { state.people = kept + live }
        let existing = Dictionary(state.conversations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let next = chats.map { chat -> Conversation in
            let messages = chat.messages.map { $0.asMessage(timeZone: timeZone) }
            let old = existing[chat.id]
            var unread = old?.unread ?? 0
            let readThrough = max(chat.readThrough ?? 0, old?.readThrough ?? 0)
            // A cached preview (ChatListCache.swift) is not the history: reading it is no news.
            if let old, chat.id != openChatId, old.previewOnly != true, chat.previewOnly != true {
                // A shared AI summary is no news: it shows on a message already counted.
                if let previous = old.messages.compactMap({ $0.details?.sequence }).max() {
                    unread += messages.filter {
                        ($0.details?.sequence ?? 0) > max(previous, readThrough) && $0.authorId != "me" && $0.messageSummary == nil
                    }.count
                } else {
                    let before = old.messages.filter { $0.authorId != "me" && $0.messageSummary == nil }.count
                    let after = messages.filter { $0.authorId != "me" && $0.messageSummary == nil }.count
                    unread += max(0, after - before)
                }
            }
            // Read on another device: only what came after that position stays unread. A chat
            // marked unread by hand stays so until the position moves again.
            if readThrough > (old?.readThrough ?? 0) {
                unread = min(unread, messages.filter {
                    ($0.details?.sequence ?? 0) > readThrough && $0.authorId != "me" && $0.messageSummary == nil
                }.count)
            }
            if chat.id == openChatId { unread = 0 }
            // App-side media uploads stay at the end until the server returns their message id.
            // Texts on their way come with the session's messages.
            let ids = Set(messages.map(\.id))
            let sending = old?.messages.filter { $0.isUnsent && $0.media?.isEmpty == false && !ids.contains($0.id) } ?? []
            var next = Conversation(id: chat.id, personIds: chat.personIds, title: chat.title, unread: unread,
                                messages: messages + sending, pinned: old?.pinned, archived: old?.archived,
                                mutedUntil: chat.mutedSynced ? chat.mutedUntil : old?.mutedUntil,
                                reminder: reminders.map { $0[chat.id] } ?? old?.reminder,
                                waitingSince: chat.waitingSince, serverWaiting: true,
                                replyRemindedFor: old?.replyRemindedFor, group: chat.group, community: chat.community, enrolling: chat.enrolling,
                                postQuantum: chat.postQuantum ? true : nil, listSequence: chat.listSequence,
                                previewPending: chat.previewPending, previewOnly: chat.previewOnly, link: chat.link, met: chat.met,
                                disappearing: chat.disappearing == 0 ? nil : chat.disappearing,
                                disappearingCanChange: chat.disappearingCanChange, receipts: chat.receipts,
                                lastActivityAt: chat.lastActivityAt)
            next.readThrough = readThrough > 0 ? readThrough : nil
            return next
        }
        // Request chats (RequestChats.swift) live on this device until the request is accepted.
        let requests = state.conversations.filter { $0.request != nil && !chats.map(\.id).contains($0.id) }
        if state.conversations != requests + next { state.conversations = requests + next }
    }

    /// The account's live feed comes first while signed in (web real.ts `refreshFeed`), then the
    /// public sample posts as demo filler (`DemoFiller.appended`, web PostsPage); `fixtures` brings
    /// all sample posts back after signing out. Attachments decrypted on this device are kept per
    /// post id.
    public static func apply(posts: [Post]?, fixtures: @autoclosure () -> [Post],
                             media: [String: [PostAttachment]] = [:], to state: inout DemoState) {
        if let posts {
            let live = posts.map { post -> Post in
                var copy = post
                copy.live = true
                if let local = media[post.id], !local.isEmpty { copy.attachments = local }
                // Comments are read on demand; keep the ones already loaded for this post.
                if let old = state.posts.first(where: { $0.id == post.id }), copy.comments.isEmpty { copy.comments = old.comments }
                return copy
            }
            let next = DemoFiller.appended(live: live, samples: fixtures().filter { $0.audience == "public" },
                                           kept: state.posts, isLive: { $0.live == true })
            if state.posts != next { state.posts = next }
        } else if state.posts.contains(where: { $0.live == true }) {
            state.posts = fixtures().filter { $0.live != true }
        }
    }

    /// The account's events come first while signed in (web real.ts `events.refresh`), then the
    /// sample events as demo filler (web EventsPage); signed out, only the sample events.
    public static func apply(events: [EventItem]?, fixtures: @autoclosure () -> [EventItem], to state: inout DemoState) {
        if let events {
            let next = DemoFiller.appended(live: events, samples: fixtures(), kept: state.events, isLive: { $0.live == true })
            if state.events != next { state.events = next }
        } else if state.events.contains(where: { $0.live == true }) {
            state.events = fixtures().filter { $0.live != true }
        }
    }

    /// What may be written to the demo JSON in live mode: no live people, no chats, no live posts.
    public static func persistable(_ state: DemoState) -> DemoState {
        var copy = state
        copy.people.removeAll { $0.id.hasPrefix(personPrefix) }
        copy.conversations = []
        copy.posts.removeAll { $0.live == true }
        copy.events.removeAll { $0.live == true }
        copy.projects.removeAll { $0.live == true }
        // Contacts live in the core's encrypted journal only (LiveContacts.swift, F4).
        copy.contacts = []
        return copy
    }
}

/// The repository of live mode: settings and the fixture sections persist as before; contacts
/// stay in the encrypted core journal;
/// live people and chats never reach the file, and fixture chats are not shown.
public final class LiveStateRepository: SocialRepository, @unchecked Sendable {
    private let base: SocialRepository
    public init(base: SocialRepository) { self.base = base }
    public var fixtures: DemoFixtures { base.fixtures }
    public func loadState() -> DemoState { LiveMirror.persistable(base.loadState()) }
    public func save(_ state: DemoState) throws { try base.save(LiveMirror.persistable(state)) }
    public func loadSettings() -> DemoSettings { base.loadSettings() }
    public func save(_ settings: DemoSettings) throws { try base.save(settings) }
    public func reset() throws { try base.reset() }
}
