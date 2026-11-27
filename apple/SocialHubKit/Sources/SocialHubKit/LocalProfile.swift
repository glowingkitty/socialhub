// The local profile of someone using SocialHub without an account: a chosen username and the
// record of accepting the Terms of Use and Privacy Policy. Both live only on this device
// (UserDefaults, the same keys and JSON as the web's localStorage) and exist before any device
// key: the fixture identity is created only after the consent sheet's "Continue".
// Local usernames need not be unique; signup checks that.
//
// Web counterparts: frontend/src/lib/local-profile.ts, frontend/src/lib/backend/AccountGate.tsx
// (username check), crates/socialhub-server/src/api.rs (username_candidates)
import Foundation

/// Bump a version when the document changes; an older stored version asks again.
public enum LegalVersions {
    public static let terms = "2026-11-27-r3-draft"
    public static let privacy = "2026-11-27-r3-draft"
}

public struct LocalConsent: Codable, Equatable, Sendable {
    public var acceptedAt: String
    public var terms: String
    public var privacy: String
    public init(acceptedAt: String, terms: String, privacy: String) {
        self.acceptedAt = acceptedAt; self.terms = terms; self.privacy = privacy
    }
    public var isCurrent: Bool { terms == LegalVersions.terms && privacy == LegalVersions.privacy }
}

/// Why the username and consent sheet opened (decides its note).
public enum ProfileReason: String, Sendable, CaseIterable {
    case profile, share, connect, chat, contact

    public var note: String {
        switch self {
        case .profile: "Create your profile on this device."
        case .share: "Choose a username before you share your QR code."
        case .connect: "Choose a username before you connect with someone."
        case .chat: "Choose a username before you start chatting."
        case .contact: "Choose a username before you save contacts."
        }
    }
}

public enum LocalUsername {
    /// Same rules as account usernames, so a local name can be kept when signing up.
    public static func problem(_ value: String) -> String {
        if value.count < 3 { return "Use at least 3 characters." }
        if value.count > 40 { return "Use at most 40 characters." }
        guard let first = value.unicodeScalars.first, ("a"..."z").contains(first) else { return "Start with a letter." }
        if !value.unicodeScalars.allSatisfy(allowed) { return "Use lowercase letters, numbers and _ only." }
        return ""
    }

    /// Typing help: lowercase, runs of spaces and dashes become one underscore, other characters drop.
    public static func normalize(_ value: String) -> String {
        var out = ""
        var inSeparator = false
        for scalar in value.lowercased().unicodeScalars {
            if scalar == "-" || CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !inSeparator { out.unicodeScalars.append("_") }
                inSeparator = true
                continue
            }
            inSeparator = false
            if allowed(scalar) { out.unicodeScalars.append(scalar) }
        }
        return String(out.prefix(40))
    }

    private static func allowed(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_"
    }

    /// Alternatives offered when a name is taken (same order as the server's candidates).
    public static func candidates(for name: String) -> [String] {
        var out: [String] = []
        func push(_ suffix: String) {
            let keep = min(max(0, 40 - suffix.count), name.count)
            let candidate = String(name.prefix(keep)) + suffix
            if problem(candidate).isEmpty, candidate != name, !out.contains(candidate) { out.append(candidate) }
        }
        for n in 2...9 { push("_\(n)") }
        for n in [42, 7, 23, 99, 11, 2026] { push(String(n)) }
        for n in 10...99 { push("_\(n)") }
        return out
    }
}

/// Result of the signup availability check (web `UsernameCheck`).
public struct UsernameCheck: Equatable, Sendable {
    public var valid: Bool
    public var available: Bool
    public var suggestions: [String]
    public init(valid: Bool, available: Bool, suggestions: [String]) {
        self.valid = valid; self.available = available; self.suggestions = suggestions
    }

    /// Fixture check against a set of taken names, like the server's `username_check`.
    public static func fixture(_ name: String, taken: Set<String>) -> UsernameCheck {
        guard LocalUsername.problem(name).isEmpty else { return UsernameCheck(valid: false, available: false, suggestions: []) }
        let available = !taken.contains(name)
        let suggestions = available ? [] : Array(LocalUsername.candidates(for: name).filter { !taken.contains($0) }.prefix(3))
        return UsernameCheck(valid: true, available: available, suggestions: suggestions)
    }
}

/// UserDefaults storage under the web's localStorage keys (JSON strings).
public struct LocalProfileStore {
    public static let profileKey = "socialhub-local-profile"
    public static let consentKey = "socialhub-consent"

    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private struct StoredProfile: Codable { var username: String }

    public var username: String {
        read(StoredProfile.self, Self.profileKey)?.username ?? ""
    }

    public var consent: LocalConsent? { read(LocalConsent.self, Self.consentKey) }

    public var hasProfile: Bool { !username.isEmpty && consent?.isCurrent == true }

    /// A username and an older consent: the sheet asks again as "Updated terms".
    public var needsRenewal: Bool { !username.isEmpty && consent != nil && consent?.isCurrent != true }

    @discardableResult
    public func accept(username: String, now: Date = Date()) -> LocalConsent {
        let consent = LocalConsent(acceptedAt: Self.isoString(now), terms: LegalVersions.terms, privacy: LegalVersions.privacy)
        write(StoredProfile(username: username), Self.profileKey)
        write(consent, Self.consentKey)
        return consent
    }

    /// A renamed local profile (or the account username after signup).
    public func setUsername(_ username: String) {
        write(StoredProfile(username: username), Self.profileKey)
    }

    /// Writes a consent record as is (tests and previews of an outdated acceptance).
    public func storeConsent(_ consent: LocalConsent) { write(consent, Self.consentKey) }

    public func forget() {
        defaults.removeObject(forKey: Self.profileKey)
        defaults.removeObject(forKey: Self.consentKey)
    }

    /// JavaScript `Date.toISOString()` format: UTC with milliseconds.
    public static func isoString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    private func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let raw = defaults.string(forKey: key), let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value), let raw = String(data: data, encoding: .utf8) else { return }
        defaults.set(raw, forKey: key)
    }
}
