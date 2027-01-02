// The local profile of someone using SocialHub without an account: their private name (how they
// introduce themselves, e.g. "Marco") and the record of accepting the Terms of Use and Privacy
// Policy. Guests have no public username (owner, 30 Nov 2026); the name travels only inside the
// end-to-end encrypted private profile and peer cards, and the username is chosen at signup.
// Both records live only on this device (UserDefaults, the same keys and JSON as the web's
// localStorage) and exist before any device key: the identity is created only after the consent
// sheet's "Continue", with this name as its private name.
//
// Web counterparts: frontend/src/lib/local-profile.ts, frontend/src/lib/backend/AccountGate.tsx
// (username check), crates/socialhub-server/src/api.rs (username_candidates)
import Foundation

/// Bump a version when the document changes; an older stored version asks again.
public enum LegalVersions {
    public static let terms = "2027-01-01-draft"
    public static let privacy = "2027-01-02-draft"
}

/// The consent checkbox (web `LocalProfileForm`, `GroupJoinPanel`, `ProfileLinkPanel`). Ticking
/// it confirms the minimum age of 16 (owner decision 7 Dec 2026); no birth date is asked or kept.
public enum ConsentCopy {
    public static var label: String { L10n.plain(L10n.Profile.consentLabel) }
    /// The same sentence with `<terms>` and `<privacy>` tags around the link text.
    public static var rich: String { L10n.Profile.consentLabel }
    /// Apple Watch: no checkbox; continuing is the acceptance.
    public static var watch: String { L10n.Profile.consentWatch }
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

/// Why the name and consent sheet opened (decides its note).
public enum ProfileReason: String, Sendable, CaseIterable {
    case profile, share, connect, chat, contact, event

    public var note: String {
        switch self {
        case .profile: L10n.Profile.localReasonProfile
        case .share: L10n.Profile.localReasonShare
        case .connect: L10n.Profile.localReasonConnect
        case .chat: L10n.Profile.localReasonChat
        case .contact: L10n.Profile.localReasonContact
        case .event: L10n.Profile.localReasonEvent
        }
    }
}

public enum LocalUsername {
    /// The account username rules (checked at signup).
    public static func problem(_ value: String) -> String {
        if value.count < 3 { return L10n.Profile.usernameTooShort }
        if value.count > 40 { return L10n.Profile.usernameTooLong }
        guard let first = value.unicodeScalars.first, ("a"..."z").contains(first) else { return L10n.Profile.usernameStartLetter }
        if !value.unicodeScalars.allSatisfy(allowed) { return L10n.Profile.usernameCharacters }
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

/// Storage under the web's localStorage keys (JSON strings). The private name and username are
/// in the sealed private settings (`PrivatePrefs`, PrivateFiles.swift; an older build's
/// UserDefaults copy moves there once); the consent record (versions and a time) stays in
/// UserDefaults.
public struct LocalProfileStore {
    public static let profileKey = "socialhub-local-profile"
    public static let consentKey = "socialhub-consent"

    private let defaults: UserDefaults
    private let prefs: PrivatePrefs
    /// `prefs`: nil uses the private settings that belong to `defaults` (the shared ones for
    /// `.standard`; a scratch store per suite in tests).
    public init(defaults: UserDefaults = .standard, prefs: PrivatePrefs? = nil) {
        self.defaults = defaults
        self.prefs = prefs ?? PrivatePrefs.for(defaults)
    }

    /// `name`: the private name. `username`: the account username after signup, or the local
    /// username a guest chose before 30 Nov 2026 (web `StoredProfile`).
    private struct StoredProfile: Codable { var name: String?; var username: String? }

    /// Migration (30 Nov 2026): a guest from before private names has only a local username; it
    /// becomes their name until they edit it. Nothing is dropped (web `migrateStoredProfile`).
    public static func migrate(name: String?, username: String?) -> (name: String, username: String) {
        let username = username ?? ""
        let trimmed = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? username : trimmed, username)
    }

    private var stored: (name: String, username: String) {
        let raw = prefs.string(forKey: Self.profileKey).flatMap { try? JSONDecoder().decode(StoredProfile.self, from: Data($0.utf8)) }
        return Self.migrate(name: raw?.name, username: raw?.username)
    }

    /// The private name (required for a guest identity).
    public var name: String { stored.name }
    /// The account username, or a pre-30-Nov-2026 guest's local username; empty for new guests.
    public var username: String { stored.username }

    public var consent: LocalConsent? { read(LocalConsent.self, Self.consentKey) }

    public var hasProfile: Bool { !name.isEmpty && consent?.isCurrent == true }

    /// A name and an older consent: the sheet asks again as "Updated terms".
    public var needsRenewal: Bool { !name.isEmpty && consent != nil && consent?.isCurrent != true }

    @discardableResult
    public func accept(name: String, now: Date = Date()) -> LocalConsent {
        let consent = LocalConsent(acceptedAt: Self.isoString(now), terms: LegalVersions.terms, privacy: LegalVersions.privacy)
        save(name: name.trimmingCharacters(in: .whitespacesAndNewlines), username: username)
        write(consent, Self.consentKey)
        return consent
    }

    /// The private name changed (Edit profile, signup step 1, or read back from the core).
    public func setName(_ name: String) {
        save(name: name.trimmingCharacters(in: .whitespacesAndNewlines), username: username)
    }

    /// The account username after signup or login.
    public func setUsername(_ username: String) {
        save(name: name, username: username)
    }

    private func save(name: String, username: String) {
        guard let data = try? JSONEncoder().encode(StoredProfile(name: name, username: username.isEmpty ? nil : username)),
              let raw = String(data: data, encoding: .utf8) else { return }
        prefs.set(raw, forKey: Self.profileKey)
    }

    /// Writes a consent record as is (tests and previews of an outdated acceptance).
    public func storeConsent(_ consent: LocalConsent) { write(consent, Self.consentKey) }

    public func forget() {
        prefs.removeObject(forKey: Self.profileKey)
        defaults.removeObject(forKey: Self.profileKey)
        defaults.removeObject(forKey: Self.consentKey)
    }

    /// JavaScript `Date.toISOString()` format: UTC with milliseconds.
    public static func isoString(_ date: Date) -> String {
        SharedFormatters.isoMilliseconds(date)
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
