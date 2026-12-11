import Foundation

// Decode legacy photo records and preserve local history across upgrades.

/// The own verification (times in seconds since 1970 on Apple; the core uses milliseconds).
public struct VerificationStatus: Equatable, Sendable {
    public enum State: String, Sendable { case verified, expired, none }
    public var state: State
    public var verifiedAt: Date?
    public var expiresAt: Date?
    /// A verified private picture that was replaced and couldn't be confirmed as the same person:
    /// kept until `until` (30 days) for "Restore previous picture" (web `VerificationStatus.previous`).
    public var previous: PreviousPicture?
    public init(state: State, verifiedAt: Date? = nil, expiresAt: Date? = nil, previous: PreviousPicture? = nil) {
        self.state = state; self.verifiedAt = verifiedAt; self.expiresAt = expiresAt; self.previous = previous
    }

    public struct PreviousPicture: Equatable, Sendable {
        public var until: Date
        /// Its badge comes back with it.
        public var verified: Bool
        public init(until: Date, verified: Bool) { self.until = until; self.verified = verified }
    }

    /// From the core's `verification_status` / `verification_submit` JSON.
    public init(json: JSONValue) {
        state = State(rawValue: json["state"].string ?? "none") ?? .none
        verifiedAt = json["verified_at"].double.map { Date(timeIntervalSince1970: $0 / 1000) }
        expiresAt = json["expires_at"].double.map { Date(timeIntervalSince1970: $0 / 1000) }
        previous = json["previous"]["until"].double.map {
            PreviousPicture(until: Date(timeIntervalSince1970: $0 / 1000), verified: json["previous"]["verified"].bool == true)
        }
    }
}

/// What happened to the badge when the private picture was replaced (`profile_image_set`):
/// kept (same file), moved (this device confirmed the same person), removed, or none.
public enum PictureVerification: String, Sendable {
    case kept, moved, removed, none
}

/// A person's badge, shown with their private photo (web `Person.verified`).
public struct VerifiedBadge: Codable, Hashable, Sendable {
    public var at: Date
    public var expires: Date
    public init(at: Date, expires: Date) { self.at = at; self.expires = expires }
    public func shown(now: Date = Date()) -> Bool { expires > now }

    /// From `profile_image_status.verified` (`{verified_at, expires_at}` in ms) or nil.
    public init?(json: JSONValue) {
        guard let at = json["verified_at"].double, let expires = json["expires_at"].double else { return nil }
        self.at = Date(timeIntervalSince1970: at / 1000)
        self.expires = Date(timeIntervalSince1970: expires / 1000)
    }
}
