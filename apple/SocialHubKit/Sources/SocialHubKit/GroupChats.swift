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
    /// Members of one group, you included (server `limits.group_members`).
    public static let memberMax = 100
    /// A group with a guest in it (server `anonymous::GROUP_LIMIT`).
    public static let guestGroupMax = 5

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
            .filter { query.isEmpty || "\($0.name) \($0.privateName ?? "") \($0.handle)".lowercased().contains(query) }
            .sorted { a, b in
                (a.closeFriend == true) != (b.closeFriend == true) ? a.closeFriend == true : a.name.localizedCompare(b.name) == .orderedAscending
            }
    }

    static func names(_ ids: [String], name: (String) -> String) -> String {
        let list = ids.map { $0 == "me" ? "you" : name($0) }
        if list.count > 2 { return list.dropLast().joined(separator: ", ") + " and " + list.last! }
        return list.joined(separator: " and ")
    }

    /// The line shown for a group event, e.g. "Lena added Noah and you" (web `systemText`).
    /// `connected` says whether you know the author; a joiner you don't know shows the name they
    /// gave in their "joined" line.
    public static func systemText(_ event: GroupEvent, authorId: String, connected: (String) -> Bool = { _ in false },
                                  name: (String) -> String) -> String {
        let who = authorId == "me" ? "You" : name(authorId)
        let ids = event.ids ?? []
        switch event.type {
        case .created: return "\(who) created the group" + (event.name.map { " \u{201C}\($0)\u{201D}" } ?? "")
        case .added: return "\(who) added \(names(ids, name: name))"
        case .removed: return "\(who) removed \(names(ids, name: name))"
        case .left: return "\(who) left"
        case .renamed: return "\(who) renamed the group to \u{201C}\(event.name ?? "")\u{201D}"
        case .photo: return "\(who) changed the group photo"
        case .photo_removed: return "\(who) removed the group photo"
        case .admin:
            return event.admin == true ? "\(who) made \(names(ids, name: name)) an admin" : "\(who) made \(names(ids, name: name)) a member"
        case .joined:
            let given = event.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let known = authorId == "me" ? "You" : connected(authorId) || given.isEmpty ? name(authorId) : given
            return "\(known) joined via invite link"
        }
    }

    /// Chat list excerpt and banner text of a message (web `messagePreview`).
    public static func preview(_ message: Message, name: (String) -> String) -> String {
        if let system = message.system { return systemText(system, authorId: message.authorId, name: name) }
        if let media = message.media, !media.isEmpty, message.text.isEmpty { return ChatMediaLogic.summary(media) }
        return message.text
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
        guard !personIds.isEmpty else { throw CoreError("400: invalid_group_members") }
        guard personIds.count + 1 <= GroupChats.memberMax else { throw CoreError("400: too_many_members") }
        var chat = Conversation(id: "group-\(UUID().uuidString)", personIds: personIds, title: title, unread: 0, messages: [])
        chat.group = GroupMeta(name: title, photo: photo, admins: ["me"], creatorId: "me")
        conversations.insert(chat, at: 0)
        stamp(0, GroupEvent(type: .created, name: title), at: date)
        return chat.id
    }

    mutating func addToGroup(_ id: String, personIds: [String], at date: Date = Date()) throws {
        let index = try adminIndex(id)
        let fresh = personIds.filter { !conversations[index].personIds.contains($0) }
        guard conversations[index].personIds.count + fresh.count + 1 <= GroupChats.memberMax else { throw CoreError("400: too_many_members") }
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
