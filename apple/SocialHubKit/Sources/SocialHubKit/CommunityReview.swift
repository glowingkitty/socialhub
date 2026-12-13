import Foundation

public enum CommunityReviewTier: String, Codable, Hashable, CaseIterable, Sendable {
    case off
    case onDeviceOnly = "on_device_only"
    case cloudReview = "cloud_review"

    public var label: String {
        switch self {
        case .off: L10n.Groups.communityReviewOff
        case .onDeviceOnly: L10n.Groups.communityReviewLocal
        case .cloudReview: L10n.Groups.communityReviewCloud
        }
    }
}

public enum CommunityReviewScope: String, Codable, Hashable, CaseIterable, Sendable {
    case images
    case imagesAndText = "images_and_text"

    public var label: String {
        switch self {
        case .images: L10n.Groups.communityReviewImages
        case .imagesAndText: L10n.Groups.communityReviewImagesText
        }
    }
}

public struct CommunityReviewPolicy: Codable, Hashable, Sendable {
    public let tier: CommunityReviewTier
    public let scope: CommunityReviewScope?
    public let rules: String
    public let version: Int
    public let acknowledged: Bool
    public let cloudAvailable: Bool

    public init?(_ value: JSONValue) {
        guard let tier = value["tier"].text.flatMap(CommunityReviewTier.init(rawValue:)),
              let version = value["version"].int else { return nil }
        self.tier = tier
        self.version = version
        scope = value["scope"].text.flatMap(CommunityReviewScope.init(rawValue:))
        rules = value["rules"].string ?? ""
        acknowledged = value["acknowledged"].bool == true
        cloudAvailable = value["cloud_available"].bool == true
    }

    public static func protects(_ chat: Conversation, _ message: Message) -> Bool {
        guard let community = chat.community, message.authorId != "me" else { return false }
        return community.moderation?.tier != .off
    }
}
