// Group invite links (docs/specs/group-invite-links.md): the link format
// `<web>/g/<token>#k=<secret>` (parse and build), the admin choices (how long a link works, how
// many may join), the meta line, and what a link that doesn't work means for the person opening
// it. Pure logic; the app draws it (Features/Chats/GroupInviteLinkView.swift,
// Features/Chats/GroupJoinSheet.swift) and `LiveGroupLinks.swift` talks to the core.
//
// The token names the group's current link (the server keeps only its hash). The secret in the
// fragment, which never reaches a server, opens the group's preview and makes the join request's
// proof; a member's device checks that proof before it adds the new device to the MLS group.
//
// Web counterparts: frontend/src/lib/group-invite.ts (parseGroupInvite, groupInviteUrl,
// EXPIRY_CHOICES, MAX_JOIN_CHOICES, expiryText, inviteProblem),
// frontend/src/lib/components/GroupInviteLink.tsx (expiryChoice, copy),
// frontend/src/lib/components/GroupJoinPanel.tsx (copy)
import Foundation

/// A received group invite link: the token and the secret from the fragment.
public struct GroupInvite: Equatable, Hashable, Sendable {
    public var token: String
    public var key: String
    public init(token: String, key: String) { self.token = token; self.key = key }
}

/// A group's link as its admins see it (web `GroupInviteLink`).
public struct GroupInviteLink: Codable, Equatable, Hashable, Sendable {
    public var token: String
    public var key: String
    public var version: Int
    /// ISO 8601 time, or nil when it never expires.
    public var expiresAt: String?
    /// Most people who can join through it, or nil for no limit.
    public var maxJoins: Int?
    /// People who asked to join through this link so far.
    public var joins: Int
    public var active: Bool
    /// "Approve each person who joins" (the default) instead of "Anyone with the link can join".
    public var approval: Bool
    public init(token: String, key: String, version: Int, expiresAt: String?, maxJoins: Int?, joins: Int, active: Bool,
                approval: Bool = true) {
        self.token = token; self.key = key; self.version = version; self.expiresAt = expiresAt
        self.maxJoins = maxJoins; self.joins = joins; self.active = active; self.approval = approval
    }

    private enum CodingKeys: String, CodingKey { case token, key, version, expiresAt, maxJoins, joins, active, approval }
    /// Links saved before approval existed decode with approval on (the default).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(token: try c.decode(String.self, forKey: .token), key: try c.decode(String.self, forKey: .key),
                  version: try c.decode(Int.self, forKey: .version), expiresAt: try c.decodeIfPresent(String.self, forKey: .expiresAt),
                  maxJoins: try c.decodeIfPresent(Int.self, forKey: .maxJoins), joins: try c.decode(Int.self, forKey: .joins),
                  active: try c.decode(Bool.self, forKey: .active), approval: try c.decodeIfPresent(Bool.self, forKey: .approval) ?? true)
    }
    public var invite: GroupInvite { GroupInvite(token: token, key: key) }

    /// The core's `group_link*` result (web `toInviteLink`); nil without a token.
    public init?(_ json: JSONValue) {
        guard let token = json["token"].text, let key = json["key"].text else { return nil }
        self.init(token: token, key: key, version: json["version"].int ?? 1,
                  expiresAt: json["expires_at"].text, maxJoins: json["max_joins"].int,
                  joins: json["joins"].int ?? 0, active: json["active"].bool ?? false,
                  approval: json["approval"].bool ?? true)
    }
}

/// Someone asking to join through the link, as admins see it (web `GroupJoinRequest`). The name
/// arrives end-to-end encrypted with the request and is opened on the admin's device.
public struct GroupJoinRequest: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var personId: String
    public var name: String
    public var guest: Bool
    public var approved: Bool
    public init(id: String, personId: String, name: String, guest: Bool = false, approved: Bool = false) {
        self.id = id; self.personId = personId; self.name = name; self.guest = guest; self.approved = approved
    }
}

/// What a join waits for (web `JoinWaiting`).
public enum JoinWaiting: String, Equatable, Sendable {
    /// An admin approves each person who joins.
    case approval
    /// Accepted, but the group is full.
    case room
    /// A member's device adds this one.
    case device
}

/// What a link shows before joining (web `GroupInvitePreview`).
public struct GroupInvitePreview: Equatable, Hashable, Sendable {
    public var chatId: String
    public var name: String
    /// The small JPEG from the sealed preview, or nil for the generated avatar.
    public var photo: Data?
    public var members: Int
    public var member: Bool
    public var full: Bool
    /// An admin approves each person who joins.
    public var approval: Bool
    /// Most members (20).
    public var capacity: Int
    public init(chatId: String, name: String, photo: Data? = nil, members: Int, member: Bool = false, full: Bool = false,
                approval: Bool = true, capacity: Int = GroupChats.memberMax) {
        self.approval = approval; self.capacity = capacity
        self.chatId = chatId; self.name = name; self.photo = photo; self.members = members; self.member = member; self.full = full
    }
}

public enum GroupInvites {
    // MARK: Link format

    /// `/g/<43 base64url characters>` with an optional trailing slash and a fragment whose `k` is
    /// 43 base64url characters; nil otherwise (web `parseGroupInvite`).
    public static func parse(path: String, fragment: String?) -> GroupInvite? {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 4, parts.last == "" { parts.removeLast() }
        guard parts.count == 3, parts[0].isEmpty, parts[1] == "g", InviteLinks.isToken(parts[2]) else { return nil }
        let key = InviteLinks.value("k", in: fragment) ?? ""
        guard InviteLinks.isToken(key) else { return nil }
        return GroupInvite(token: parts[2], key: key)
    }

    /// A group invite link the app opened (universal link, pasted or scanned): only the SocialHub
    /// web hosts (the same as post share links).
    public static func parse(_ url: URL) -> GroupInvite? {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host?.lowercased(),
              ShareLinks.hosts.contains(host) else { return nil }
        return parse(path: url.path, fragment: url.fragment)
    }

    public static func parse(_ text: String) -> GroupInvite? {
        URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { parse($0) }
    }

    /// The link to share (web `groupInviteUrl`).
    public static func url(_ invite: GroupInvite, origin: String = ShareLinks.liveOrigin) -> String {
        let base = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        return "\(base)/g/\(invite.token)#k=\(invite.key)"
    }

    // MARK: Admin choices

    public struct ExpiryChoice: Equatable, Hashable, Sendable {
        /// Days; 0 = never.
        public var days: Int
        public var label: String
    }
    /// Expiry choices (web `EXPIRY_CHOICES`).
    public static let expiryChoices: [ExpiryChoice] = [
        ExpiryChoice(days: 1, label: "1 day"),
        ExpiryChoice(days: 7, label: "7 days"),
        ExpiryChoice(days: 30, label: "30 days"),
        ExpiryChoice(days: 0, label: "Never"),
    ]
    /// A new link works for 30 days (owner, 6 Dec 2026; web `DEFAULT_EXPIRY_DAYS`).
    public static let defaultExpiryDays = 30
    /// Most-joins choices (0 = no limit; web `MAX_JOIN_CHOICES`).
    public static let maxJoinChoices = [0, 10, 25, 50, 100]

    public static func maxJoinLabel(_ value: Int) -> String { value == 0 ? "No limit" : "Up to \(value)" }

    /// The expiry choice closest to a link's remaining time (30 days for a fresh link; web
    /// GroupInviteLink `expiryChoice`).
    public static func expiryChoice(_ link: GroupInviteLink?, now: Date = Date()) -> Int {
        guard let link else { return defaultExpiryDays }
        guard let text = link.expiresAt, let date = SharedFormatters.parseISO(text) else { return 0 }
        let days = date.timeIntervalSince(now) / 86_400
        return expiryChoices.filter { $0.days != 0 }.reduce(defaultExpiryDays) { best, choice in
            abs(Double(choice.days) - days) < abs(Double(best) - days) ? choice.days : best
        }
    }

    /// "Expires in 6 days", "Expires today", "Expires tomorrow", "Never expires", "Expired"
    /// (web `expiryText`).
    public static func expiryText(_ expiresAt: String?, now: Date = Date()) -> String {
        guard let expiresAt else { return "Never expires" }
        guard let date = SharedFormatters.parseISO(expiresAt) else { return "Never expires" }
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "Expired" }
        let days = Int((seconds / 86_400).rounded(.down))
        if days < 1 { return "Expires today" }
        return days == 1 ? "Expires tomorrow" : "Expires in \(days) days"
    }

    /// "Expires in 6 days · 3 people joined of 10" (web GroupInviteLink `.gl-meta`).
    public static func metaLine(_ link: GroupInviteLink, now: Date = Date()) -> String {
        let state = link.active ? expiryText(link.expiresAt, now: now) : "This link has stopped working"
        let joined = link.joins == 1 ? "1 person joined" : "\(link.joins) people joined"
        return "\(state) · \(joined)" + (link.maxJoins.map { $0 > 0 ? " of \($0)" : "" } ?? "")
    }

    // MARK: Problems

    /// The message for a link that doesn't work, from the server's error codes (web
    /// `inviteProblem`); nil for other errors.
    public static func problem(_ error: Error) -> String? {
        problem(message: (error as? CoreError)?.raw ?? String(describing: error))
    }

    public static func problem(message: String) -> String? {
        func has(_ codes: String...) -> Bool { codes.contains { message.contains($0) } }
        if has("group_link_expired") { return "This invite link has expired. Ask an admin of the group for a new one." }
        if has("group_link_unavailable", "invalid_group_link") || containsWord(message, "gone") {
            return "This invite link doesn\u{2019}t work anymore. It was reset or turned off by an admin. Ask them for a new one."
        }
        if has("group_link_full") { return "This invite link has reached its limit of people who can join. Ask an admin for a new one." }
        if has("group_full") { return "\(GroupChats.fullText()). Ask an admin to make room." }
        if has("removed_from_group") { return "An admin removed you from this group, so the link can\u{2019}t add you again." }
        if has("declined") { return declined }
        if has("refused") { return "This invite link couldn\u{2019}t be checked. Ask an admin of the group for a new one." }
        if has("group_join_rate_limited", "group_link_rate_limited", "group_link_busy") {
            return "Too many people are joining right now. Try again in a few minutes."
        }
        return nil
    }

    /// `\bword\b` (web `/\bgone\b/`).
    static func containsWord(_ text: String, _ word: String) -> Bool {
        let isWord: (Character) -> Bool = { $0.isLetter || $0.isNumber || $0 == "_" }
        var search = text.startIndex
        while let range = text.range(of: word, range: search..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !(before.map(isWord) ?? false) && !(after.map(isWord) ?? false) { return true }
            search = range.upperBound
        }
        return false
    }

    // MARK: Copy (web GroupInviteLink.tsx, GroupJoinPanel.tsx)

    public static func lead(_ groupName: String) -> String {
        "Anyone with this link can ask to join \u{201C}\(groupName)\u{201D}, also without an account. They see messages from when they join."
    }
    /// "Who can join" (web GroupInviteLink): 1 = approve each person (default), 0 = anyone.
    public static let approvalChoices: [(Int, String)] = [(1, "Approve each person who joins"), (0, "Anyone with the link can join")]
    public static let approvalNote = "An admin approves each person who joins."
    public static let declined = "An admin of the group declined your request to join."
    /// The link view of a full group (web `.gl-full`).
    public static func linkFull(_ members: Int) -> String {
        "\(GroupChats.fullText(members)). The link admits no one until there\u{2019}s room; requests wait."
    }
    /// The join sheet of a full group (web GroupJoinPanel).
    public static func joinFull(_ preview: GroupInvitePreview) -> String {
        "Group is full (\(preview.members)/\(preview.capacity)). Ask an admin to make room."
    }
    /// While a join waits (web GroupJoinPanel `waiting`).
    public static func waitingText(_ reason: JoinWaiting, capacity: Int = GroupChats.memberMax) -> String {
        switch reason {
        case .approval: "Asked to join. Waiting for an admin to accept you\u{2026} You can leave this open."
        case .room: "Accepted. Group is full (\(capacity)/\(capacity)), so you\u{2019}re added as soon as there\u{2019}s room."
        case .device: waiting
        }
    }
    /// A join request card at the top of a group chat (web `GroupChatTop`).
    public static let requestLine = "wants to join via invite link"
    public static let requestGuest = " \u{00B7} no account yet"
    public static func requestFull(_ members: Int) -> String { "\(GroupChats.fullText(members)). They\u{2019}re added when there\u{2019}s room." }
    public static let off = "The invite link is off. Anyone with a new link can join without an account."
    public static let resetConfirm = "The current link stops working at once. People who haven\u{2019}t joined yet need the new one."
    public static let revokeConfirm = "The link stops working at once. You can make a new one later."
    public static let privacy = "The link\u{2019}s key stays in the link and on members\u{2019} devices, so the server can\u{2019}t read the group\u{2019}s name or let anyone in by itself. A member\u{2019}s device checks each person who joins and adds them. Guests can send text and stickers and join calls; photos, videos, voice messages and files need a free account."
    public static func shareText(_ groupName: String) -> String { "Join \u{201C}\(groupName)\u{201D} on SocialHub" }

    public static func members(_ count: Int) -> String {
        (count == 1 ? "1 member" : "\(count) members") + " · end-to-end encrypted"
    }
    public static let joinNote = "You\u{2019}ll see messages from when you join. No account needed."
    public static let nameHelp = "How the group sees you. End-to-end encrypted; it stays on this device until you create an account."
    public static let consentError = "Accept the Terms of Use and the Privacy Policy to join."
    public static let waiting = "Waiting for a member\u{2019}s device to add you\u{2026} This usually takes a few seconds."
    public static let openFailed = "This invite link couldn\u{2019}t be opened. Check your connection and try again."
    public static let joinFailed = "You couldn\u{2019}t join. Try again."
    public static let fixtureOnly = "Group invite links open in the live app."

    /// How often the joiner asks whether a member's device added it (web `JOIN_POLL_MS`).
    public static let pollInterval: Duration = .milliseconds(1500)
    /// Demo: how long until the sample group's admin accepts, or someone asks to join a new link.
    public static let demoApproval: Duration = .milliseconds(1800)
    /// How often one chat's join requests are handled at most (web `lastJoinPass`, 4 s).
    public static let maintainInterval: TimeInterval = 4
}

// MARK: The demo (links kept with the group on this device; web `demoGroups` link ops)

public extension DemoState {
    /// The group a link from elsewhere opens in the demo (it has no server to ask).
    static let sampleInviteGroup = "Climbing crew"

    private func linkGroupIndex(_ id: String, admin: Bool) throws -> Int {
        guard let index = conversations.firstIndex(where: { $0.id == id }), conversations[index].group != nil else {
            throw CoreError("404: chat_not_found")
        }
        if admin, !GroupChats.isAdmin(conversations[index]) { throw CoreError("403: admin_required") }
        return index
    }

    static func demoLinkActive(_ link: GroupInviteLink, now: Date) -> Bool {
        let notExpired = link.expiresAt.flatMap(SharedFormatters.parseISO).map { $0 > now } ?? true
        return notExpired && (link.maxJoins.map { link.joins < $0 } ?? true)
    }

    private static func randomToken() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func expiry(days: Int, now: Date) -> String? {
        days == 0 ? nil : SharedFormatters.isoMilliseconds(now.addingTimeInterval(Double(days) * 86_400))
    }

    func groupLink(_ id: String, now: Date = Date()) throws -> GroupInviteLink? {
        let index = try linkGroupIndex(id, admin: false)
        guard var link = conversations[index].group?.inviteLink else { return nil }
        link.active = Self.demoLinkActive(link, now: now)
        return link
    }

    mutating func createGroupLink(_ id: String, reset: Bool = false, expiresInDays: Int? = nil, maxJoins: Int? = nil,
                                  approval: Bool? = nil, now: Date = Date()) throws -> GroupInviteLink {
        let index = try linkGroupIndex(id, admin: true)
        let old = conversations[index].group?.inviteLink
        if old != nil, !reset {
            return try updateGroupLink(id, expiresInDays: expiresInDays, maxJoins: maxJoins, approval: approval, now: now)
        }
        let daysLeft = old.map { link -> Int in
            guard let date = link.expiresAt.flatMap(SharedFormatters.parseISO) else { return 0 }
            return max(1, Int((date.timeIntervalSince(now) / 86_400).rounded()))
        }
        let days = expiresInDays ?? daysLeft ?? GroupInvites.defaultExpiryDays
        let most = maxJoins ?? old?.maxJoins
        let link = GroupInviteLink(token: Self.randomToken(), key: Self.randomToken(), version: (old?.version ?? 0) + 1,
                                   expiresAt: Self.expiry(days: days, now: now), maxJoins: most == 0 ? nil : most,
                                   joins: 0, active: true, approval: approval ?? old?.approval ?? true)
        conversations[index].group?.inviteLink = link
        conversations[index].group?.joinRequests = nil
        return link
    }

    mutating func updateGroupLink(_ id: String, expiresInDays: Int? = nil, maxJoins: Int? = nil, approval: Bool? = nil,
                                  now: Date = Date()) throws -> GroupInviteLink {
        let index = try linkGroupIndex(id, admin: true)
        guard var link = conversations[index].group?.inviteLink else { throw CoreError("404: group_link_unavailable") }
        if let expiresInDays { link.expiresAt = Self.expiry(days: expiresInDays, now: now) }
        if let maxJoins { link.maxJoins = maxJoins == 0 ? nil : maxJoins }
        if let approval { link.approval = approval }
        link.active = Self.demoLinkActive(link, now: now)
        conversations[index].group?.inviteLink = link
        return link
    }

    mutating func revokeGroupLink(_ id: String) throws {
        let index = try linkGroupIndex(id, admin: true)
        conversations[index].group?.inviteLink = nil
        conversations[index].group?.joinRequests = nil
    }

    /// Demo: someone asks to join a group whose link you just made (the demo has no other people
    /// with links; web `demoAskToJoin`). With approval on, admins see the request with Accept and
    /// Decline; with "Anyone with the link can join" they're added at once. Returns whether
    /// anything changed.
    @discardableResult
    mutating func demoAskToJoin(_ id: String, now: Date = Date()) -> Bool {
        guard let index = conversations.firstIndex(where: { $0.id == id }), var link = conversations[index].group?.inviteLink,
              Self.demoLinkActive(link, now: now), conversations[index].personIds.count + 1 < GroupChats.memberMax
        else { return false }
        // The first to ask is the demo's guest, Anna (no account); then the demo's people.
        let person: Person
        if !conversations[index].personIds.contains(GroupProfiles.demoGuestId) {
            person = demoGuest()
        } else if let next = people.first(where: { !DemoFiller.isDemoFiller($0) && !conversations[index].personIds.contains($0.id) }) {
            person = next
        } else {
            return false
        }
        link.joins += 1
        conversations[index].group?.inviteLink = link
        if link.approval {
            let request = GroupJoinRequest(id: "request-\(UUID().uuidString)", personId: person.id, name: person.name,
                                           guest: person.guest == true)
            let open = conversations[index].group?.joinRequests ?? []
            conversations[index].group?.joinRequests = open + [request]
        } else {
            addJoiner(index, personId: person.id, name: person.name, at: now)
        }
        return true
    }

    private mutating func addJoiner(_ index: Int, personId: String, name: String, at date: Date) {
        conversations[index].personIds.append(personId)
        conversations[index].messages.append(Message(id: UUID().uuidString, authorId: personId, text: "", time: ChatMessages.clock(date),
                                                     sentAt: date, system: GroupEvent(type: .joined, name: name, via: "link")))
        // The demo's guest says hello, so there's a message whose name and photo open their profile.
        if personId == GroupProfiles.demoGuestId {
            conversations[index].messages.append(Message(id: UUID().uuidString, authorId: personId, text: GroupProfiles.demoGuestHello,
                                                         time: ChatMessages.clock(date), sentAt: date))
        }
    }

    /// The demo's guest: someone without an account who joins by link (web `demoGuest`).
    private mutating func demoGuest() -> Person {
        if let found = people.first(where: { $0.id == GroupProfiles.demoGuestId }) { return found }
        var guest = Person.live(id: GroupProfiles.demoGuestId, name: "Anna", handle: "")
        guest.guest = true
        people.append(guest)
        return guest
    }

    /// Admins accept a join request (web `approveJoin`): the person is added with the joined line.
    mutating func approveJoin(_ id: String, request: String, now: Date = Date()) throws {
        let index = try linkGroupIndex(id, admin: true)
        guard let found = conversations[index].group?.joinRequests?.first(where: { $0.id == request }) else {
            throw CoreError("404: join_request_gone")
        }
        guard conversations[index].personIds.count + 1 < GroupChats.memberMax else { throw CoreError("409: group_full") }
        addJoiner(index, personId: found.personId, name: found.name, at: now)
        conversations[index].group?.joinRequests?.removeAll { $0.id == request }
    }

    /// Admins decline a join request (web `declineJoin`).
    mutating func declineJoin(_ id: String, request: String) throws {
        let index = try linkGroupIndex(id, admin: true)
        conversations[index].group?.joinRequests?.removeAll { $0.id == request }
    }

    private static func sampleId(_ invite: GroupInvite) -> String { "group-link-\(invite.token.prefix(12))" }
    private var sampleMembers: [String] { Array(people.filter { !DemoFiller.isDemoFiller($0) }.prefix(4).map(\.id)) }

    func inspectGroupLink(_ invite: GroupInvite, now: Date = Date()) throws -> GroupInvitePreview {
        if let own = conversations.first(where: { $0.group?.inviteLink?.token == invite.token }), let link = own.group?.inviteLink {
            if !Self.demoLinkActive(link, now: now) {
                let expired = link.expiresAt.flatMap(SharedFormatters.parseISO).map { $0 <= now } ?? false
                throw CoreError(expired ? "410: group_link_expired" : "409: group_link_full")
            }
            let members = own.personIds.count + 1
            return GroupInvitePreview(chatId: own.id, name: own.title, photo: own.group?.photo, members: members, member: true,
                                      full: members >= GroupChats.memberMax, approval: link.approval)
        }
        let id = Self.sampleId(invite)
        let joined = conversations.first { $0.id == id }
        // "FULL" at the token's end lets a demo link show a full group (web demo, 20/20).
        let full = joined == nil && invite.token.hasSuffix("FULL")
        return GroupInvitePreview(chatId: id, name: Self.sampleInviteGroup,
                                  members: full ? GroupChats.memberMax : (joined?.personIds.count ?? sampleMembers.count) + (joined == nil ? 0 : 1),
                                  member: joined != nil, full: full)
    }

    /// Joins the sample group (or returns the group you're already in) and returns its id.
    mutating func joinGroupLink(_ invite: GroupInvite, now: Date = Date()) throws -> String {
        let preview = try inspectGroupLink(invite, now: now)
        if preview.member { return preview.chatId }
        if preview.full { throw CoreError("409: group_full") }
        let members = sampleMembers
        var chat = Conversation(id: preview.chatId, personIds: members, title: Self.sampleInviteGroup, unread: 0, messages: [])
        chat.group = GroupMeta(name: Self.sampleInviteGroup, admins: Array(members.prefix(1)), creatorId: members.first ?? "")
        chat.messages = [
            Message(id: UUID().uuidString, authorId: members.first ?? "me", text: "", time: ChatMessages.clock(now), sentAt: now,
                    system: GroupEvent(type: .created, name: Self.sampleInviteGroup)),
            Message(id: UUID().uuidString, authorId: "me", text: "", time: ChatMessages.clock(now), sentAt: now,
                    system: GroupEvent(type: .joined, via: "link")),
        ]
        conversations.insert(chat, at: 0)
        return chat.id
    }
}
