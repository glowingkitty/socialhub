// Group chats (docs/specs/group-chats.md): what the chat list, the chat, "New group" and group
// info share, plus the demo's browser-local group actions. Accounts go through the shared Rust
// core (`LiveSession` group ops: MLS commits with a fresh epoch for every add and removal, the
// sealed name/photo record, the guideline and image checks); nothing of that is done in Swift.
//
// Web counterparts: frontend/src/lib/group-chats.ts (isGroup, systemText, messagePreview,
// groupCandidates, demoGroups), frontend/src/lib/types.ts (GroupMeta, GroupEvent);
// tests: frontend/tests/flows/group-chats.spec.ts
import Foundation

public enum GroupChats {
    public static let nameMax = 60
    /// Members of one group, you and guests included (server `limits.group_members`; owner, 5 Dec 2026).
    public static let memberMax = 20
    /// "Invite people" shows this many people you most recently chatted with.
    public static let recentLimit = 4

    /// "Group is full (20/20)" (web `groupFullText`).
    public static func fullText(_ members: Int = memberMax, max: Int = memberMax) -> String { L10n.Groups.full(count: members, max: max) }
    /// The size of a group: its own where that follows a plan, else the one for all.
    public static func max(_ group: GroupMeta?) -> Int { group?.capacity ?? memberMax }
    /// The "Invite people" entry at the top of a group chat (web `GroupChatTop`).
    public static func inviteSubtitle(_ members: Int, max: Int = memberMax) -> String {
        members >= max ? fullText(members, max: max) : L10n.Groups.shareLinkMembers(count: members, max: max)
    }
    /// Group info's members heading: "6 of 20 members", or the full text.
    public static func membersHeading(_ members: Int, max: Int = memberMax) -> String {
        members >= max ? fullText(members, max: max) : L10n.Groups.membersOfMax(count: members, max: max)
    }
    public static var nameMissing: String { L10n.Groups.nameMissing }
    public static func inviteNote(max: Int = memberMax) -> String { L10n.Groups.inviteNote(max: max) }
    public static var detailsNote: String { L10n.Groups.nameNote }
    public static var noRecent: String { L10n.Groups.noRecentChats }

    /// The line under a name in the picker: the private name and @handle, no relationship label.
    public static func pickerDetail(_ person: Person) -> String {
        var parts: [String] = []
        if let alias = person.privateName, !alias.isEmpty, alias != person.name { parts.append(alias) }
        if !person.handle.isEmpty { parts.append("@" + (person.handle.hasPrefix("@") ? String(person.handle.dropFirst()) : person.handle)) }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The people you most recently chatted with (web `recentGroupCandidates`): newest chats first
    /// (list order when there's no time), one-to-one chats before groups, filled up from your other
    /// people when there are fewer chats.
    public static func recentCandidates(_ conversations: [Conversation], candidates: [Person], limit: Int = recentLimit) -> [Person] {
        let allowed = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func stamp(_ chat: Conversation) -> Double { chat.messages.last?.sentAt?.timeIntervalSince1970 ?? -1 }
        let ordered = conversations.enumerated().sorted { a, b in
            let (sa, sb) = (stamp(a.element), stamp(b.element))
            if sa != sb { return sa > sb }
            let (ga, gb) = (isGroup(a.element), isGroup(b.element))
            if ga != gb { return !ga }
            return a.offset < b.offset
        }
        var out: [Person] = []
        for (_, chat) in ordered {
            for id in chat.personIds {
                guard let person = allowed[id], !out.contains(where: { $0.id == id }) else { continue }
                out.append(person)
                if out.count == limit { return out }
            }
        }
        for person in candidates where out.count < limit && !out.contains(where: { $0.id == person.id }) {
            out.append(person)
        }
        return out
    }

    public static func isGroup(_ chat: Conversation) -> Bool { chat.group != nil || chat.personIds.count > 1 }
    public static func isAdmin(_ chat: Conversation, _ who: String = "me") -> Bool { chat.group?.admins.contains(who) ?? false }

    /// One space between words, trimmed (the server normalizes the same way).
    public static func normalize(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The members you can choose: people you've met and close friends (close friends first);
    /// in live mode only real accounts. Web `groupCandidates`.
    public static func candidates(_ people: [Person], search: String, exclude: [String] = [], liveOnly: Bool = false) -> [Person] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return people
            .filter { CircleOrder.relation($0) != .other }
            .filter { !liveOnly || $0.id.hasPrefix(LiveMirror.personPrefix) }
            .filter { !exclude.contains($0.id) }
            .filter { query.isEmpty || "\($0.name) \($0.privateName ?? "") \($0.handle)".lowercased().contains(query) } // i18n-ignore: search text
            .sorted { a, b in
                (a.closeFriend == true) != (b.closeFriend == true) ? a.closeFriend == true : a.name.localizedCompare(b.name) == .orderedAscending
            }
    }

    static func names(_ ids: [String], name: (String) -> String) -> String {
        let list = ids.map { $0 == "me" ? L10n.Groups.youObject : name($0) }
        guard list.count >= 2, let last = list.last else { return list.joined() }
        return L10n.Groups.namesAnd(rest: list.dropLast().joined(separator: ", "), last: last)
    }

    /// The line shown for a group event, e.g. "Lena added Noah and you" (web `systemText`).
    /// `connected` says whether you know the author; a joiner you don't know shows the name they
    /// gave in their "joined" line.
    public static func systemText(_ event: GroupEvent, authorId: String, connected: (String) -> Bool = { _ in false },
                                  name: (String) -> String) -> String {
        let me = authorId == "me"
        let who = name(authorId)
        let ids = event.ids ?? []
        switch event.type {
        case .created:
            if let group = event.name { return me ? L10n.Groups.sysCreatedNamedYou(group: group) : L10n.Groups.sysCreatedNamed(name: who, group: group) }
            return me ? L10n.Groups.sysCreatedYou : L10n.Groups.sysCreated(name: who)
        case .added: return me ? L10n.Groups.sysAddedYou(people: names(ids, name: name)) : L10n.Groups.sysAdded(name: who, people: names(ids, name: name))
        case .removed: return me ? L10n.Groups.sysRemovedYou(people: names(ids, name: name)) : L10n.Groups.sysRemoved(name: who, people: names(ids, name: name))
        case .left: return me ? L10n.Groups.sysLeftYou : L10n.Groups.sysLeft(name: who)
        case .renamed: return me ? L10n.Groups.sysRenamedYou(group: event.name ?? "") : L10n.Groups.sysRenamed(name: who, group: event.name ?? "")
        case .cleared: return me ? L10n.Groups.sysClearedYou : L10n.Groups.sysCleared(name: who)
        case .photo: return me ? L10n.Groups.sysPhotoYou : L10n.Groups.sysPhoto(name: who)
        case .photo_removed: return me ? L10n.Groups.sysPhotoRemovedYou : L10n.Groups.sysPhotoRemoved(name: who)
        case .admin:
            let people = names(ids, name: name)
            if event.admin == true { return me ? L10n.Groups.sysMadeAdminYou(people: people) : L10n.Groups.sysMadeAdmin(name: who, people: people) }
            return me ? L10n.Groups.sysMadeMemberYou(people: people) : L10n.Groups.sysMadeMember(name: who, people: people)
        case .joined:
            if me { return L10n.Groups.sysJoinedYou }
            let given = event.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return L10n.Groups.sysJoined(name: connected(authorId) || given.isEmpty ? name(authorId) : given)
        // Disappearing messages (docs/specs/disappearing-messages.md), in one-to-one chats too.
        case .timer: return DisappearingTimer.systemText(who: me ? nil : who, seconds: event.seconds)
        }
    }

    /// Chat list excerpt and banner text of a message (web `messagePreview`).
    /// `transcript`: this account's saved transcript of the message's voice message, if any
    /// (`TranscriptLookup`; the one inside the message wins).
    public static func preview(_ message: Message, name: (String) -> String, transcript: String? = nil) -> String {
        if let system = message.system { return systemText(system, authorId: message.authorId, name: name) }
        if message.details?.copiesDiffer == true { return "⚠️ " + L10n.Chats.copiesDifferShort }
        if message.details?.deleted == true { return "🗑 " + L10n.Chats.messageDeleted }
        if let place = message.chatPlace { return place.name }
        // A shared post, event, space or project (docs/specs/chat-shared-items.md): never the bare
        // link; only the sender's snapshot (author, name), nothing of a post's content.
        if let shared = message.details?.shared {
            if shared.kind == .post {
                return "📝 " + (shared.author.map { L10n.Sharing.previewPost(name: $0) } ?? L10n.Sharing.previewPostUnnamed)
            }
            if let name = shared.name {
                return (shared.kind == .event ? "📅 " : shared.kind == .project ? "🛠 " : "📍 ") + name
            }
        }
        let media = message.media ?? []
        var icons: [String] = []
        if media.contains(where: { $0.kind == .image }) { icons.append("📷") }
        if media.contains(where: { $0.kind == .video }) { icons.append("🎥") }
        if message.attachment != nil || media.contains(where: { $0.kind == .file }) { icons.append("📎") }
        guard !icons.isEmpty else {
            return message.text.isEmpty && !media.isEmpty ? ChatMediaLogic.summary(media, transcript: transcript) : message.text
        }
        let caption = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var summary = caption
        if summary.isEmpty {
            summary = message.attachment ?? ChatMediaLogic.summary(media.filter { $0.kind != .audio })
            if summary.hasPrefix("📎 ") { summary.removeFirst("📎 ".count) }
        }
        return (icons + [summary]).joined(separator: " ")
    }

    /// The demo's stand-in for the guidelines check of a name (web `checkDemoName`).
    public static func checkDemoName(_ name: String) throws -> String {
        let normalized = normalize(name)
        guard !normalized.isEmpty, normalized.count <= nameMax else { throw CoreError("400: invalid_group_name") }
        guard Interests.demoTagCheck(normalized).ok else { throw CoreError("422: group_name_not_allowed") }
        return normalized
    }

    /// A group photo or a name rejected by the server's checks → the sentence to show (web
    /// NewGroupDialog/GroupInfo: image codes use the profile picture texts).
    public static func message(for error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("image_") {
            let reason = ProfileImageRejection.from(error)
            return (reason == .noFace ? ProfileImageRejection.guidelines : reason).text
        }
        return CoreErrors.message(error)
    }
}

// MARK: The demo (groups kept on this device; web `demoGroups`)

public extension DemoState {
    private func groupIndex(_ id: String) throws -> Int {
        guard let index = conversations.firstIndex(where: { $0.id == id }), conversations[index].group != nil else {
            throw CoreError("404: chat_not_found")
        }
        return index
    }
    private func adminIndex(_ id: String) throws -> Int {
        let index = try groupIndex(id)
        guard GroupChats.isAdmin(conversations[index]) else { throw CoreError("403: admin_required") }
        return index
    }
    private mutating func stamp(_ index: Int, _ event: GroupEvent, at date: Date) {
        conversations[index].messages.append(Message(id: UUID().uuidString, authorId: "me", text: "", time: ChatMessages.clock(date),
                                                     sentAt: date, system: event))
    }

    /// A new group with you as creator and admin; returns its id.
    mutating func createGroup(name: String, personIds: [String], photo: Data? = nil, at date: Date = Date()) throws -> String {
        let title = try GroupChats.checkDemoName(name)
        // A group can start with only you (people join later by link; owner, 5 Dec 2026).
        guard personIds.count + 1 <= GroupChats.memberMax else { throw CoreError("409: group_full") }
        var chat = Conversation(id: "group-\(UUID().uuidString)", personIds: personIds, title: title, unread: 0, messages: [])
        chat.group = GroupMeta(name: title, photo: photo, admins: ["me"], creatorId: "me")
        conversations.insert(chat, at: 0)
        stamp(0, GroupEvent(type: .created, name: title), at: date)
        return chat.id
    }

    mutating func addToGroup(_ id: String, personIds: [String], at date: Date = Date()) throws {
        let index = try adminIndex(id)
        let fresh = personIds.filter { !conversations[index].personIds.contains($0) }
        guard conversations[index].personIds.count + fresh.count + 1 <= GroupChats.memberMax else { throw CoreError("409: group_full") }
        guard !fresh.isEmpty else { return }
        conversations[index].personIds += fresh
        stamp(index, GroupEvent(type: .added, ids: fresh), at: date)
    }

    mutating func removeFromGroup(_ id: String, personId: String, at date: Date = Date()) throws {
        let index = try adminIndex(id)
        guard personId != conversations[index].group?.creatorId else { throw CoreError("409: invalid_membership_change") }
        conversations[index].personIds.removeAll { $0 == personId }
        conversations[index].group?.admins.removeAll { $0 == personId }
        stamp(index, GroupEvent(type: .removed, ids: [personId]), at: date)
    }

    mutating func leaveGroup(_ id: String) throws {
        _ = try groupIndex(id)
        conversations.removeAll { $0.id == id }
    }

    mutating func renameGroup(_ id: String, name: String, at date: Date = Date()) throws {
        let index = try adminIndex(id)
        let title = try GroupChats.checkDemoName(name)
        conversations[index].title = title
        conversations[index].group?.name = title
        stamp(index, GroupEvent(type: .renamed, name: title), at: date)
    }

    mutating func setGroupPhoto(_ id: String, photo: Data?, at date: Date = Date()) throws {
        let index = try adminIndex(id)
        conversations[index].group?.photo = photo
        stamp(index, GroupEvent(type: photo == nil ? .photo_removed : .photo), at: date)
    }

    mutating func setGroupAdmin(_ id: String, personId: String, admin: Bool, at date: Date = Date()) throws {
        let index = try adminIndex(id)
        if !admin && personId == conversations[index].group?.creatorId { throw CoreError("409: creator_stays_admin") }
        var admins = (conversations[index].group?.admins ?? []).filter { $0 != personId }
        if admin { admins.append(personId) }
        conversations[index].group?.admins = admins
        stamp(index, GroupEvent(type: .admin, ids: [personId], admin: admin), at: date)
    }
}
