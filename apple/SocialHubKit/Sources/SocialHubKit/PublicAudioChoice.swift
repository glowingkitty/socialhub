import Foundation

/// The one-time "public audio" decision (docs/specs/posting.md "Audio clips"; web
/// public-audio-choice.ts): the first post for Everyone with an audio clip asks whether to post the
/// audio or only its transcript. Kept per account in the encrypted preferences (synced to the
/// account's devices) with a copy on this device; Settings → Privacy resets it.
public enum PublicAudioChoice: String, Sendable {
    case audio
    case transcript

    public static let preferenceKey = "public_post_audio"

    public static func parse(_ value: String?) -> PublicAudioChoice? {
        value.flatMap(PublicAudioChoice.init(rawValue:))
    }

    /// The device copy's key; UI tests keep the choice in memory unless they name a key.
    public static func storageKey(account: String?, arguments: [String] = ProcessInfo.processInfo.arguments) -> String? {
        if arguments.contains("-SHUITest") {
            guard let index = arguments.firstIndex(of: "-SHPublicAudioTestKey"), arguments.indices.contains(index + 1) else { return nil }
            return "socialhub.public-post-audio.test.\(arguments[index + 1])"
        }
        return "socialhub.public-post-audio.\(account ?? "local")"
    }

    public static func local(account: String?) -> PublicAudioChoice? {
        guard let key = storageKey(account: account) else { return nil }
        return parse(UserDefaults.standard.string(forKey: key))
    }

    private static func cache(_ choice: PublicAudioChoice?, account: String?) {
        guard let key = storageKey(account: account) else { return }
        if let choice { UserDefaults.standard.set(choice.rawValue, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// The synced preference when the account has one, else the device copy.
    @MainActor
    public static func load(session: LiveSession?) async -> PublicAudioChoice? {
        let account = session?.status?.accountId
        guard let session, let preferences = try? await session.loadPreferences(),
              case .object(let settings) = preferences, let value = settings[preferenceKey] else { return local(account: account) }
        let synced = parse(value.string)
        cache(synced, account: account)
        return synced
    }

    /// Remember (or with nil, forget) the decision on this device and for the account's others.
    @MainActor
    public static func save(_ choice: PublicAudioChoice?, session: LiveSession?) async {
        cache(choice, account: session?.status?.accountId)
        try? await session?.setPreference(preferenceKey, choice.map { .string($0.rawValue) } ?? .null)
    }
}
