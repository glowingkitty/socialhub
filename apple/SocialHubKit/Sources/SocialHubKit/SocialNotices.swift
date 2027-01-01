// In-app notices for connection requests, accepted connections, new chat messages and your hidden
// posts (moderation; docs/specs/posting.md "Strikes"): the
// banner queue (5 s at the front for each banner) and the pending-requests summary and badge. Presentation
// state only; what to announce is decided by the caller.
//
// Web counterparts: frontend/src/lib/notifications.ts, frontend/src/lib/social.ts,
// frontend/src/lib/components/RequestCards.tsx, NavBadge.tsx
import Foundation

public enum BannerKind: String, Sendable, CaseIterable {
    case request, accepted, message, moderation

    public var label: String {
        switch self {
        case .request: L10n.Notifications.kindRequest
        case .accepted: L10n.Notifications.kindAccepted
        case .message: L10n.Notifications.newMessage
        case .moderation: L10n.Notifications.kindModeration
        }
    }
}

/// Where tapping a banner leads.
public enum BannerTarget: Equatable, Sendable {
    case requests
    case person(String)
    case chat(String)
    /// A hidden-post notice: its link (the own post pinned, or Settings → Moderation status) and id.
    case moderation(link: String, notice: String)
}

public struct InAppBanner: Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: BannerKind
    public var title: String
    public var body: String?
    public var avatar: String
    public var target: BannerTarget?
    /// Whose picture the banner shows: their photo (`avatar`), else their generated avatar
    /// (web real.ts resolves the same with `avatarSrc`); nil shows the person glyph.
    public var personId: String?
    public var groupPhoto: Data? = nil
    /// The account-wide receipt to claim when this banner reaches the front of the stack.
    public var acceptanceReceipt: String? = nil

    public init(id: String, kind: BannerKind, title: String, body: String? = nil, avatar: String = "", target: BannerTarget? = nil,
                personId: String? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.body = body; self.avatar = avatar; self.target = target
        self.personId = personId
    }

    public static func request(_ request: PendingRequest) -> InAppBanner {
        InAppBanner(id: "request-\(request.id)", kind: .request, title: L10n.Notifications.bannerRequestTitle(name: request.name),
                    body: L10n.Notifications.bannerRequestBody, avatar: request.avatar, target: .requests, personId: request.personId)
    }

    public static func accepted(id: String, name: String, personId: String, avatar: String = "") -> InAppBanner {
        InAppBanner(id: "accepted-\(id)", kind: .accepted, title: L10n.Notifications.bannerAcceptedTitle(name: name),
                    body: L10n.Notifications.bannerAcceptedBody, avatar: avatar, target: .person(personId), personId: personId)
    }

    public static func message(id: String, sender: String, text: String, conversationId: String, avatar: String = "",
                               personId: String? = nil, groupPhoto: Data? = nil) -> InAppBanner {
        var banner = InAppBanner(id: "message-\(id)", kind: .message, title: sender, body: text.isEmpty ? L10n.Notifications.bannerMessageFallback : text,
                                 avatar: avatar, target: .chat(conversationId), personId: personId)
        banner.groupPhoto = groupPhoto
        return banner
    }

    /// Your post or comment was hidden (a confirmed report): no content of the post, never who
    /// reported it (web moderation-notices.ts `announce`).
    public static func moderation(_ notice: ModerationNotice) -> InAppBanner {
        InAppBanner(id: "moderation-\(notice.id)", kind: .moderation, title: notice.isFreeze ? L10n.Notifications.moderationFrozen : notice.isComment ? L10n.Notifications.moderationCommentHidden : notice.isMessage ? L10n.Notifications.moderationMessage : L10n.Notifications.moderationPostHidden,
                    body: notice.isFreeze ? L10n.Notifications.moderationFrozenBody : L10n.Notifications.moderationBody, target: .moderation(link: notice.link, notice: notice.id))
    }

    /// What the banner's button and the VoiceOver announcement say.
    public var spokenLabel: String {
        body.map { L10n.Notifications.bannerSpokenBody(kind: kind.label, title: title, body: $0) }
            ?? L10n.Notifications.bannerSpoken(kind: kind.label, title: title)
    }
}

public struct BannerQueue: Equatable, Sendable {
    /// Visible time before a banner leaves by itself (paused while touched or hovered).
    public static let visibleSeconds: Double = 5
    /// Remaining time never drops below this after a pause.
    public static let minimumRemaining: Double = 1.2

    public private(set) var list: [InAppBanner] = []
    public init(_ list: [InAppBanner] = []) { self.list = list }

    /// Adds a banner unless one with the same id shows; returns whether it was added.
    @discardableResult
    public mutating func push(_ banner: InAppBanner) -> Bool {
        guard !list.contains(where: { $0.id == banner.id }) else { return false }
        list.append(banner)
        return true
    }

    public mutating func dismiss(_ id: String) { list.removeAll { $0.id == id } }
    public mutating func clear() { list = [] }
}

/// An incoming connection request (web `PendingRequest`).
public struct PendingRequest: Identifiable, Equatable, Sendable {
    public var id: String
    /// "acct:<id>" of the other person.
    public var personId: String
    /// Their private name from the request's sealed introduction, else their known name.
    public var name: String
    public var avatar: String
    /// The private photo they sent with the request (decoded by the core; never on the server).
    public var photo: Data?
    /// How they asked: `qr` (scanned in person), `link` (your invite link), or nil (direct).
    public var via: String?
    /// Where they say you met, when the request names it (shown under the card).
    public var place: String?
    /// When they sent it.
    public var sentAt: Date?
    public init(id: String, personId: String, name: String, avatar: String = "", photo: Data? = nil, via: String? = nil,
                place: String? = nil, sentAt: Date? = nil) {
        self.id = id; self.personId = personId; self.name = name; self.avatar = avatar
        self.photo = photo; self.via = via; self.place = place; self.sentAt = sentAt
    }

    /// The People tab badge: nothing at 0, "9+" over 9.
    public static func badge(_ count: Int) -> String? {
        count <= 0 ? nil : count > 9 ? "9+" : String(count)
    }

    /// VoiceOver suffix of the badged tab.
    public static func badgeAccessibility(_ count: Int) -> String {
        L10n.Notifications.a11yRequestsBadge(count: count)
    }
}
