import Foundation

/// The dismissible "Post once, share everywhere" card at the top of Posts (docs/specs/crossposting.md
/// "Connect card"; web connect-accounts-card.ts). Closing it or connecting Buffer hides it for good:
/// the account's encrypted preferences (all its devices), with a copy on this device.
public enum ConnectAccountsCard {
    public static let preferenceKey = "buffer_connect_card_dismissed"
    /// The networks Buffer channels can post to (Discord and Telegram connect directly).
    public static let services = ["instagram", "facebook", "threads", "twitter", "linkedin", "bluesky", "mastodon"]

    public static func hasBufferAccount(_ connection: BufferConnection) -> Bool {
        connection.connected && connection.accounts.contains { $0.provider == .buffer }
    }

    /// `connection` and `dismissed` are nil while unknown: nothing shows, so it never flashes.
    public static func shows(account: Bool, connection: BufferConnection?, dismissed: Bool?) -> Bool {
        guard account, dismissed == false, let connection else { return false }
        return !hasBufferAccount(connection)
    }

    private static func storageKey(_ account: String) -> String { "socialhub.buffer-connect-card.\(account)" }

    /// The synced choice (or this device's copy, which only ever says "hidden"); nil when unknown.
    @MainActor
    public static func loadDismissed(session: LiveSession) async -> Bool? {
        guard let account = session.status?.accountId else { return nil }
        if UserDefaults.standard.bool(forKey: storageKey(account)) { return true }
        guard let preferences = try? await session.loadPreferences(), case .object(let settings) = preferences else { return nil }
        let dismissed = settings[preferenceKey] == .bool(true)
        if dismissed { UserDefaults.standard.set(true, forKey: storageKey(account)) }
        return dismissed
    }

    @MainActor
    public static func dismiss(session: LiveSession) async {
        if let account = session.status?.accountId { UserDefaults.standard.set(true, forKey: storageKey(account)) }
        try? await session.setPreference(preferenceKey, .bool(true))
    }
}
