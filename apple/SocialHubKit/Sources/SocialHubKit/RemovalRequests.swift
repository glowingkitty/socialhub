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
    public static let intimateImage = "Intimate image shared without consent"
    public static let sextortion = "Threatening to share intimate images (sextortion)"
    public static let fakeImage = "Fake or AI image of me"
    public static let impersonation = "Impersonation"
    public static let childSafety = "Child safety"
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

    public var label: String {
        switch self {
        case .intimateImage: PriorityReasons.intimateImage
        case .sextortion: PriorityReasons.sextortion
        case .fakeImage: PriorityReasons.fakeImage
        case .impersonation: PriorityReasons.impersonation
        case .childSafety: PriorityReasons.childSafety
        case .illegalContent: "Other illegal content"
        }
    }
}

/// One removal request (web `RemovalRequest`).
public struct RemovalRequest: Equatable, Sendable {
    public var about: String
    public var reason: RemovalReason?
    public var explanation: String
    public var email: String
    public var goodFaith: Bool

    public init(about: String = "", reason: RemovalReason? = nil, explanation: String = "", email: String = "", goodFaith: Bool = false) {
        self.about = about; self.reason = reason; self.explanation = explanation; self.email = email; self.goodFaith = goodFaith
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Every field filled, a plausible email address and the statement of good faith (web `ready`).
    public var isReady: Bool {
        !Self.trimmed(about).isEmpty && reason != nil && !Self.trimmed(explanation).isEmpty
            && Self.trimmed(email).range(of: #"\S+@\S+\.\S+"#, options: .regularExpression) != nil && goodFaith
    }

    /// The `removal_request` op's arguments.
    public var args: JSONValue {
        ["about": .string(Self.trimmed(about)), "reason": .string(reason?.rawValue ?? ""),
         "explanation": .string(Self.trimmed(explanation)), "email": .string(Self.trimmed(email)), "good_faith": .bool(goodFaith)]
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
    public static let settingsLabel = "Request removal of content"
    public static let path = "/removal-request"
    public static let intro = "Ask us to remove something on SocialHub: an intimate image of you, a threat to share one, a fake or AI image of you, an account pretending to be you or someone else, something that endangers a child, or other illegal content. You don’t need an account."
    public static let danger = "If someone is in immediate danger, call the police first."
    public static let aboutLabel = "What is it about?"
    public static let aboutHint = "A link to the post, profile or message, or where you saw it."
    public static let reasonLegend = "Why should it be removed?"
    public static let whyLabel = "Explain why"
    public static let whyHint = "What it shows and why it is illegal or harms you. Don’t attach the image."
    public static let emailLabel = "Your email"
    public static let emailHint = "We use it only to confirm we received your request and to answer you."
    public static let goodFaith = "I believe in good faith that the information in this request is accurate and complete."
    public static let retention = "We keep your request for six months after our decision, then delete it."
    public static let send = "Send request"
    public static let sending = "Sending…"
    public static let receivedTitle = "We received your request"
    public static let receivedBody = "A person will review it and answer you by email."
    public static let emailed = "We also sent this confirmation to your email address."
    public static let another = "Send another request"
    public static let aboutLimit = 2000
    public static let whyLimit = 4000
    public static func reference(_ id: String) -> String { "Reference: \(id)" }
    /// Settings: where the same form is public (web shows the page's own host).
    public static func publicNote(origin: String = ShareLinks.demoOrigin) -> String {
        let host = URL(string: origin)?.host ?? origin
        return "Anyone can also use this form without an account at \(host)\(path)."
    }
    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("429") || raw.contains("rate") { return "You sent many requests recently. Try again later." }
        if raw.contains("invalid_email") { return "Enter a valid email address." }
        return "Couldn’t send the request. Try again."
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
    public static let settingsNote = "To blur nude images you receive, turn on Sensitive Content Warning in iPhone Settings > Privacy & Security."
    /// The same on a Mac (platform wording: System Settings).
    public static let settingsNoteMac = "To blur nude images you receive, turn on Sensitive Content Warning in System Settings > Privacy & Security."
    /// The note for this platform.
    public static var note: String {
        #if os(macOS)
        settingsNoteMac
        #else
        settingsNote
        #endif
    }
    public static let blurred = "This image may contain nudity."
    public static let showAnyway = "Show anyway"
}

extension LiveSession {
    /// Sends a removal request (no account needed) and returns the confirmation of receipt.
    public func removalRequest(_ request: RemovalRequest) async throws -> RemovalReceipt {
        let result = try await call("removal_request", request.args)
        guard let receipt = RemovalReceipt(result) else { throw CoreError("invalid_notice") }
        return receipt
    }
}
