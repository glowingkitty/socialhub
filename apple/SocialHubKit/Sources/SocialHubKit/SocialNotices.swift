// In-app notices for connection requests, accepted connections and new chat messages: the
// banner queue (at most 3, 5 s each) and the pending-requests summary and badge. Presentation
// state only; what to announce is decided by the caller.
//
// Web counterparts: frontend/src/lib/notifications.ts, frontend/src/lib/social.ts,
// frontend/src/lib/components/PendingRequests.tsx, NavBadge.tsx
import Foundation

public enum BannerKind: String, Sendable, CaseIterable {
    case request, accepted, message

    public var label: String {
        switch self {
        case .request: "Connection request"
        case .accepted: "Connection accepted"
        case .message: "New message"
        }
    }
}

/// Where tapping a banner leads.
public enum BannerTarget: Equatable, Sendable {
    case requests
    case person(String)
    case chat(String)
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

    public init(id: String, kind: BannerKind, title: String, body: String? = nil, avatar: String = "", target: BannerTarget? = nil,
                personId: String? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.body = body; self.avatar = avatar; self.target = target
        self.personId = personId
    }

    public static func request(_ request: PendingRequest) -> InAppBanner {
        InAppBanner(id: "request-\(request.id)", kind: .request, title: "\(request.name) wants to connect",
                    body: "Tap to review the request", avatar: request.avatar, target: .requests, personId: request.personId)
    }

    public static func accepted(id: String, name: String, personId: String, avatar: String = "") -> InAppBanner {
        InAppBanner(id: "accepted-\(id)", kind: .accepted, title: "\(name) accepted your request",
                    body: "You can chat now", avatar: avatar, target: .person(personId), personId: personId)
    }

    public static func message(id: String, sender: String, text: String, conversationId: String, avatar: String = "",
                               personId: String? = nil) -> InAppBanner {
        InAppBanner(id: "message-\(id)", kind: .message, title: sender, body: text.isEmpty ? "Sent a message" : text,
                    avatar: avatar, target: .chat(conversationId), personId: personId)
    }

    /// What the banner's button and the VoiceOver announcement say.
    public var spokenLabel: String {
        "\(kind.label): \(title)" + (body.map { ". \($0)" } ?? "")
    }
}

public struct BannerQueue: Equatable, Sendable {
    /// At most this many banners show at once; older ones leave first.
    public static let maxBanners = 3
    /// Visible time before a banner leaves by itself (paused while touched or hovered).
    public static let visibleSeconds: Double = 5
    /// Remaining time never drops below this after a pause.
    public static let minimumRemaining: Double = 1.2

    public private(set) var list: [InAppBanner] = []
    public init(_ list: [InAppBanner] = []) { self.list = Array(list.suffix(Self.maxBanners)) }

    /// Adds a banner unless one with the same id shows; returns whether it was added.
    @discardableResult
    public mutating func push(_ banner: InAppBanner) -> Bool {
        guard !list.contains(where: { $0.id == banner.id }) else { return false }
        list = Array((list + [banner]).suffix(Self.maxBanners))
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
    public var name: String
    public var avatar: String
    public init(id: String, personId: String, name: String, avatar: String = "") {
        self.id = id; self.personId = personId; self.name = name; self.avatar = avatar
    }

    /// The slim row above the People grid.
    public static func summary(_ requests: [PendingRequest]) -> String {
        requests.count == 1 ? "\(requests[0].name) wants to connect" : "\(requests.count) people want to connect"
    }

    /// The People tab badge: nothing at 0, "9+" over 9.
    public static func badge(_ count: Int) -> String? {
        count <= 0 ? nil : count > 9 ? "9+" : String(count)
    }

    /// VoiceOver suffix of the badged tab.
    public static func badgeAccessibility(_ count: Int) -> String {
        "\(count) connection \(count == 1 ? "request" : "requests")"
    }
}
