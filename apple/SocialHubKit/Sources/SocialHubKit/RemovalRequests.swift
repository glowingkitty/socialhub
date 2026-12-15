// Priority report reasons, removal requests (DSA Art. 16 notice and action) and the on-device
// nude image blur policy (owner decision 6 Dec 2026, fix 7; docs/specs/removal-requests.md).
// The wording is the web's word for word. The request goes through the shared core
// (`removal_request {about, reason, explanation, email, good_faith}`, no session needed); the
// blur uses Apple's SensitiveContentAnalysis on the device only (the app decides here only
// *whether* to ask the system; nothing ever leaves the device).
//
// Web counterparts: frontend/src/lib/report-reasons.ts, frontend/src/lib/components/RemovalRequestForm.tsx,
// frontend/src/lib/backend/real.ts (removalRequest), frontend/src/lib/backend/fixtures.ts (removalRequest)
import Foundation

/// The priority report reasons' labels (web `report-reasons.ts`).
public enum PriorityReasons {
    public static var intimateImage: String { L10n.Requests.removalReasonIntimate }
    public static var sextortion: String { L10n.Requests.removalReasonSextortion }
    public static var fakeImage: String { L10n.Requests.removalReasonFake }
    public static var impersonation: String { L10n.Requests.removalReasonImpersonation }
    public static var childSafety: String { L10n.Requests.removalReasonChild }
    /// The server's `reports::PRIORITY`.
    public static let all: Set<String> = ["intimate_image", "sextortion", "fake_image", "impersonation", "child_safety"]
}

/// What a removal request can be about: the priority reasons and any other illegal content.
public enum RemovalReason: String, CaseIterable, Sendable {
    case intimateImage = "intimate_image"
    case sextortion
    case fakeImage = "fake_image"
    case impersonation
    case childSafety = "child_safety"
    case illegalContent = "illegal_content"

    case placeOwner = "place_owner"
    case wrongInformation = "wrong_information"
    case privacy
    case imageCopyright = "image_copyright"
    case other

    public static let listingReasons: [Self] = [.placeOwner, .wrongInformation, .privacy, .imageCopyright, .other]
    public static var generalReasons: [Self] { allCases.filter { !listingReasons.contains($0) } }

    public var label: String {
        switch self {
        case .intimateImage: PriorityReasons.intimateImage
        case .sextortion: PriorityReasons.sextortion
        case .fakeImage: PriorityReasons.fakeImage
        case .impersonation: PriorityReasons.impersonation
        case .childSafety: PriorityReasons.childSafety
        case .illegalContent: L10n.Requests.removalReasonOther
        case .placeOwner: L10n.Requests.removalReasonOwner
        case .wrongInformation: L10n.Requests.removalReasonWrong
        case .privacy: L10n.Requests.removalReasonPrivacy
        case .imageCopyright: L10n.Requests.removalReasonCopyright
        case .other: L10n.Requests.removalReasonOtherCatalog
        }
    }
}

public struct CatalogRemovalTarget: Equatable, Sendable {
    public enum Kind: String, Sendable { case space, event, photo = "space_photo" }
    public let kind: Kind
    public let id: String
    public init(kind: Kind, id: String) { self.kind = kind; self.id = id }
    public var label: String { kind == .photo ? L10n.Requests.removePhoto : L10n.Requests.catalogRemoval }
}

/// One removal request (web `RemovalRequest`).
public struct RemovalRequest: Equatable, Sendable {
    public var target: CatalogRemovalTarget?
    public var about: String
    public var reason: RemovalReason?
    public var explanation: String
    public var email: String
    public var goodFaith: Bool

    public init(about: String = "", reason: RemovalReason? = nil, explanation: String = "", email: String = "", goodFaith: Bool = false, target: CatalogRemovalTarget? = nil) {
        self.target = target
        self.about = about; self.reason = target?.kind == .photo ? .imageCopyright : reason; self.explanation = explanation; self.email = email; self.goodFaith = goodFaith
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Every field filled, a plausible email address and the statement of good faith (web `ready`).
    public var isReady: Bool {
        let address = Self.trimmed(email)
        let emailReady = (target != nil && address.isEmpty)
            || address.range(of: #"\S+@\S+\.\S+"#, options: .regularExpression) != nil
        return (target != nil || !Self.trimmed(about).isEmpty) && reason != nil
            && !Self.trimmed(explanation).isEmpty && emailReady && goodFaith
    }

    /// The `removal_request` op's arguments.
    public var args: JSONValue {
        var result: JSONValue = ["about": .string(Self.trimmed(about)), "reason": .string(reason?.rawValue ?? ""),
                                 "explanation": .string(Self.trimmed(explanation)), "email": .string(Self.trimmed(email)), "good_faith": .bool(goodFaith)]
        if let target { result["target"] = ["kind": .string(target.kind.rawValue), "id": .string(target.id)] }
        return result
    }
}

/// The server's confirmation of receipt (DSA Art. 16(4)).
public struct RemovalReceipt: Equatable, Sendable {
    public var id: String
    public init(id: String) { self.id = id }
    public init?(_ json: JSONValue) {
        guard json["status"].string == "received", let id = json["id"].text, !id.isEmpty else { return nil }
        self.id = id
    }
}

/// The form's words (web `RemovalRequestForm.tsx`).
public enum RemovalRequestCopy {
    public static var settingsLabel: String { L10n.Requests.removalSettingsLabel }
    public static let path = "/removal-request"
    public static var intro: String { L10n.Requests.removalIntro }
    public static var danger: String { L10n.Requests.removalDanger }
    public static var aboutLabel: String { L10n.Requests.removalAbout }
    public static var aboutHint: String { L10n.Requests.removalAboutHint }
    public static var reasonLegend: String { L10n.Requests.removalReasonLegend }
    public static var whyLabel: String { L10n.Requests.removalWhy }
    public static var whyHint: String { L10n.Requests.removalWhyHint }
    public static var emailLabel: String { L10n.Requests.removalEmail }
    public static var emailHint: String { L10n.Requests.removalEmailHint }
    public static var goodFaith: String { L10n.Requests.removalGoodFaith }
    public static var retention: String { L10n.Requests.removalRetention }
    public static var send: String { L10n.Requests.removalSend }
    public static var sending: String { L10n.Requests.removalSending }
    public static var receivedTitle: String { L10n.Requests.removalReceivedTitle }
    public static var receivedBody: String { L10n.Requests.removalReceivedBody }
    public static var emailed: String { L10n.Requests.removalEmailed }
    public static var another: String { L10n.Requests.removalAnother }
    public static let aboutLimit = 2000
    public static let whyLimit = 4000
    public static func reference(_ id: String) -> String { L10n.Requests.removalReference(id: id) }
    /// Settings: where the same form is public (web shows the page's own host).
    public static func publicNote(origin: String = ShareLinks.demoOrigin) -> String {
        let host = URL(string: origin)?.host ?? origin
        return L10n.Requests.removalPublicNote(address: host + path)
    }
    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("429") || raw.contains("rate") { return L10n.Requests.removalRateLimited }
        if raw.contains("invalid_email") { return L10n.Requests.removalInvalidEmail }
        return L10n.Requests.removalFailed
    }
}

/// Nude image blurring on Apple devices: no switch of our own and no scanning by us. When the
/// person turned on Sensitive Content Warning (or Communication Safety is on), incoming images in
/// chats and posts from people who are not close friends are checked by the system on the device
/// and blurred with "Show anyway". Web has nothing (an allowed platform difference).
public enum SensitiveContentPolicy {
    /// Whether to ask the system about an image at all: the system setting is on, and the image
    /// came from someone else who isn't a close friend.
    public static func shouldAnalyze(systemEnabled: Bool, own: Bool, closeFriend: Bool) -> Bool {
        systemEnabled && !own && !closeFriend
    }
    /// Settings → Privacy and security.
    public static var settingsNote: String { L10n.Requests.sensitiveNote }
    /// The same on a Mac (platform wording: System Settings).
    public static var settingsNoteMac: String { L10n.Requests.sensitiveNoteMac }
    /// The note for this platform.
    public static var note: String {
        #if os(macOS)
        settingsNoteMac
        #else
        settingsNote
        #endif
    }
    public static var blurred: String { L10n.Requests.sensitiveBlurred }
    public static var showAnyway: String { L10n.Requests.sensitiveShowAnyway }
}

extension LiveSession {
    /// Sends a removal request (no account needed) and returns the confirmation of receipt.
    public func removalRequest(_ request: RemovalRequest) async throws -> RemovalReceipt {
        let result = try await call(request.target == nil ? "removal_request" : "catalog_removal_request", request.args)
        guard let receipt = RemovalReceipt(result) else { throw CoreError("invalid_notice") }
        return receipt
    }
}
