// The one audience icon language (owner decision, 29 Nov 2026), used wherever who-can-see or a
// connection level is shown: the post composer and its audience picker, the author's own post
// icons, the change-audience dialog, profiles (Met / Close friend), events and projects (badges
// and composers) and the People and Posts filters.
//   GLOBE = Public / Everyone · PEOPLE (two persons) = Met · STAR = Close friends.
// The heart is reserved for likes. The glyphs are the web's SVG paths (18×18 view box, 1.5
// stroke, round caps and joins); the app draws them with `AudienceIconView`.
//
// Web counterparts: frontend/src/lib/components/AudienceIcon.tsx (AUDIENCE_ICON, the paths),
// frontend/src/lib/components/PostCard.tsx (AUDIENCE_LABEL, LinkIcon, the author's icon labels)
import Foundation

public enum AudienceKind: String, CaseIterable, Sendable {
    case `public`, met, close

    /// A post, event or project audience ("public", "met", "close"); "invited" has no icon.
    public init?(audience: String?) {
        switch audience {
        case "public", "everyone": self = .public
        case "met": self = .met
        case "close", "close-friend": self = .close
        default: return nil
        }
    }

    public init?(item: ItemAudience?) {
        guard let item, item != .invited else { return nil }
        self.init(audience: item.rawValue)
    }

    /// Met ↔ Close friend on a profile.
    public init(relation: ProfileRelation) { self = relation == .closeFriend ? .close : .met }

    /// The Posts filters L10n.Posts.audienceLabelClose and "We’ve met" (others have no icon).
    public init?(postFilter: PostFilter) {
        switch postFilter {
        case .close: self = .close
        case .met: self = .met
        default: return nil
        }
    }

    /// The People filters L10n.Posts.audienceLabelClose and "Connected people" (others have no icon).
    public init?(circleFilter: CircleFilter) {
        switch circleFilter {
        case .close: self = .close
        case .met: self = .met
        default: return nil
        }
    }

    /// The glyph name (web `AUDIENCE_ICON`, `data-audience-icon`).
    public var glyph: String {
        switch self {
        case .public: "globe"
        case .met: "people"
        case .close: "star"
        }
    }

    /// The glyph as SVG path data in an 18×18 view box (web AudienceIcon.tsx; its circles as arcs).
    public var paths: [String] {
        switch self {
        case .public:
            [AudienceGlyph.circle(9, 9, 7),
             "M2 9h14M9 2c2 2.2 2.8 4.5 2.8 7S11 13.8 9 16C7 13.8 6.2 11.5 6.2 9S7 4.2 9 2Z"]
        case .met:
            [AudienceGlyph.circle(6.5, 6, 2.6), "M1.8 15c.4-2.8 2.3-4.4 4.7-4.4s4.3 1.6 4.7 4.4",
             AudienceGlyph.circle(12.6, 6.6, 2.2), "M12.4 10.6c2 .1 3.4 1.6 3.8 4.4"]
        case .close:
            ["m9 1.8 2.2 4.6 5 .7-3.6 3.5.9 5L9 13.2l-4.5 2.4.9-5L1.8 7.1l5-.7Z"]
        }
    }

    /// What the author's audience icon on a post says (web PostCard `AUDIENCE_LABEL`).
    public var postLabel: String {
        switch self {
        case .public: L10n.Posts.audienceLabelPublic
        case .met: L10n.Posts.audienceLabelMet
        case .close: L10n.Posts.audienceLabelClose
        }
    }
}

public enum AudienceGlyph {
    public static let viewBox: Double = 18
    public static let lineWidth: Double = 1.5

    /// An SVG circle as path data (two arcs).
    public static func circle(_ cx: Double, _ cy: Double, _ r: Double) -> String {
        func n(_ value: Double) -> String { String(format: "%g", value) }
        return "M\(n(cx - r)) \(n(cy))a\(n(r)) \(n(r)) 0 1 0 \(n(2 * r)) 0a\(n(r)) \(n(r)) 0 1 0 \(n(-2 * r)) 0Z"
    }
}

/// The author's own icons beside the name on a post (owner request, 29 Nov 2026): the audience,
/// and a link while a share link is active. Only the author sees them; other people never see
/// a post's audience (also not in the media viewer or on a shared link).
public enum PostOwnIcons {
    /// The link glyph (web PostCard `LinkIcon`, 18×18, 1.6 stroke).
    public static let linkPaths = [
        "M7.5 10.5a3 3 0 0 0 4.2 0l2.6-2.6a3 3 0 0 0-4.2-4.2l-1 1",
        "M10.5 7.5a3 3 0 0 0-4.2 0l-2.6 2.6a3 3 0 0 0 4.2 4.2l1-1",
    ]
    public static let linkLineWidth: Double = 1.6
    public static var linkLabel: String { L10n.Posts.a11ySharedByLink }
    public static var linkHint: String { L10n.Posts.sharedByLinkHint }

    /// Shown only on your own posts, never on a post opened by share link.
    public static func shows(own: Bool, sharedLink: Bool) -> Bool { own && !sharedLink }

    /// The link icon: own met or close-friends posts with an active share link.
    public static func showsLink(audience: String, sharedByLink: Bool?) -> Bool {
        sharedByLink == true && audience != "public"
    }

    /// "People you have met. Change who can see this" (web `aria-label`).
    public static func audienceLabel(_ audience: String, canChange: Bool = true) -> String {
        let label = (AudienceKind(audience: audience) ?? .met).postLabel
        return canChange ? L10n.Posts.a11yAudienceChange(audience: label) : label
    }
}
