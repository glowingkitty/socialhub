// The seam to the shared Rust client core (crates/socialhub-apple-core through the C module
// `SocialHubCore`; the app's `FFICore` implements `CoreBridge`). Every op is the web worker's
// op with the same JSON arguments and results (crates/socialhub-web-core `Session::call`).
//
// Durability follows the web worker ("commit before reply"): `CoreClient` takes the encrypted
// journal record after EVERY core call (also a failed one) and stores it through
// `JournalStore` before the result reaches the caller; the master key goes to `MasterKeyStore`
// (the Keychain in the app). `sign_out` clears both. A failed write poisons the client: the
// device must be reopened, like the worker's `journal_write_failed_reload_required`.
//
// Web counterparts: frontend/src/lib/backend/core.worker.ts (also `profile_image`), frontend/src/lib/backend/errors.ts,
// frontend/src/lib/backend/AccountGate.tsx (account error messages)
import Foundation

/// An error from the core (`"<status>: <code>"` or `"<code>"`) or a local precondition
/// (`profile_required`, `account_required`).
public struct CoreError: Error, Equatable, Sendable, CustomStringConvertible {
    public var raw: String
    public init(_ raw: String) { self.raw = raw }

    /// The code without the HTTP status prefix ("429: message_rate_limited" → "message_rate_limited").
    public var code: String {
        var text = Substring(raw)
        if text.count >= 4, text.prefix(3).allSatisfy(\.isNumber), text.dropFirst(3).first == ":" {
            text = text.dropFirst(4)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    public var description: String { raw }

    public static let profileRequired = CoreError("profile_required")
    public static let accountRequired = CoreError("account_required")
}

/// Core and server error codes → short, friendly sentences (web `errors.ts`, same table).
public enum CoreErrors {
    public static let fallback = "Something went wrong. Try again."

    static let friendly: [(String, String)] = [
        // Group chats (docs/specs/group-chats.md); before the generic "rate_limited".
        ("group_name_not_allowed", "That group name breaks the community guidelines. Try another one."),
        ("group_name_check_unavailable", "Group names can’t be checked right now. Try again in a few minutes."),
        ("invalid_group_name", "Give the group a name of up to 60 characters."),
        ("group_rate_limited", "You’ve created a lot of groups today. Try again tomorrow."),
        ("group_check_rate_limited", "You’ve tried a lot of group names in a short time. Try again in a while."),
        ("too_many_members", "A group can have up to 20 members."),
        ("group_full", "Group is full (20/20)."),
        ("admin_required", "Only group admins can do that."),
        ("creator_stays_admin", "The person who created the group stays an admin."),
        ("peer_key_package_pending", "Someone you chose hasn’t opened SocialHub on any device yet. Try again later."),
        ("in_person_connection_required", "You can only add people you’ve met in person."),
        ("pending_outbox_requires_retry", "A previous change is still being sent. Try again in a moment."),
        ("device_enrollment_pending", "This device is still being added to this chat. It happens by itself when the other person or another of your devices opens SocialHub; then send again."),
        // Interests (docs/specs/interests.md); before the generic codes they contain.
        ("interest_check_unavailable", "Tags can’t be checked right now, so they can’t be added. Try again later."),
        ("interest_check_rate_limited", "You’ve tried a lot of tags in a short time. Try again in a while."),
        ("invalid_interest_tag", "Use 2–40 letters, numbers, spaces and & ' - + . # / only."),
        ("invalid_interest", "One of these interests isn’t available any more. Remove it and try again."),
        ("interest_check_required", "One of your public tags needs to be checked again: make it private, then public."),
        ("public_posting_paused", "You can’t add public tags while public posting is paused. Keep them private for now."),
        // About me on the own profile: the public text and links (docs/specs/private-profile.md).
        ("about_guidelines", "This text can’t be public: it breaks the community guidelines. Change it or keep it for people you’ve met."),
        ("about_check_unavailable", "Public text can’t be checked right now, so it wasn’t saved. Try again later."),
        ("invalid_public_about", "Keep the public text to 500 characters."),
        ("invalid_public_link", "That link can’t be shown publicly. Use an https:// link."),
        ("too_many_public_links", "You can show up to 8 ways to reach you publicly."),
        ("document_too_large", "Documents can be up to 10 MB."),
        ("unsupported_public_document", PostDocument.publicError),
        ("private_profile_too_large", "That’s too much text for your profile. Shorten it a little."),
        // Ways to reach you, as the core checks them (contact_model::validate_account).
        ("invalid_account", "That way to reach you can’t be saved. Check the username, number or link."),
        ("unsafe_account_href", "That link can’t be saved. Use a link that starts with https://."),
        ("too_many_accounts", "You can save up to 50 ways to reach you."),
        ("profile_rate_limited", "You’ve changed your profile a lot in a short time. Wait a minute, then try again."),
        ("invalid_accounts", "Your ways to reach you can’t be saved. Remove the last one and try again."),
        ("invalid_phone", "Type a phone number, e.g. +49 151 2345678."),
        ("invalid_email", "Type an email address, e.g. name@example.org."),
        ("message_rate_limited", "You’re sending messages very fast. Try again in a moment."),
        ("connection_rate_limited", "You’ve sent a lot of connection requests today. Try again tomorrow."),
        ("daily_connection_limit", "You’ve made a lot of new connections today. Try again tomorrow."),
        ("qr_rate_limited", "Your QR code refreshed very often. Wait a moment, then try again."),
        ("registration_rate_limited", "Too many new devices from this network right now. Try again later."),
        ("rate_limited", "That was a lot at once. Try again in a moment."),
        ("message_too_large", "That message is too long to send."),
        // Native only: the 4 MiB check before upload (web real.ts throws this sentence).
        ("attachment_too_large", "The attachment is larger than 4 MiB."),
        ("account_required", "Create an account to send files."),
        ("username_taken", "That username is already taken."),
        ("invalid_username", "Use 3–40 lowercase letters, numbers or _, starting with a letter."),
        ("guest_daily_call_limit", "Guests can talk for up to 30 minutes per day. Try again tomorrow or create a free account."),
        ("own_connection_code", "This is your QR code. Scan someone else’s to connect."),
        ("connection_code_expired", "This connection link expired. Ask them to show a fresh code."),
        ("connection_code_used", "That QR code was already used. Ask them to show a fresh one."),
        ("already_connected", "You’re already connected."),
        ("call_needs_update", "Calls need everyone in this chat on the current app version. Ask them to update, then try again."),
        ("pairing_needs_link", "That device needs an update first, or open its pairing link or QR code instead of typing the code."),
        ("profile_required", "Choose a username first."),
        ("transport_failed", "The server can’t be reached. Check your connection."),
    ]

    /// Account dialog wording (web AccountGate `message`): unknown codes are shown as they are.
    static let account: [(String, String)] = [
        ("invalid_verification", "That code isn’t right or has expired. Check the email and try again."),
        ("wrong_password", "That password isn’t right. Try again (no new code needed)."),
        ("too_many_attempts", "Too many attempts. Wait a little, then try again."),
        ("passkey_window_unavailable", "SocialHub couldn’t show the passkey prompt in this window. Tap this window and try again."),
        ("passkey_unavailable", "No ready passkey was found for this email. Check the address or sign in another way and add a passkey."),
        ("passkey_assert_failed", "The system couldn’t confirm the passkey. Try again."),
        ("passkey_unlock_failed", "The system couldn’t use this passkey to unlock the account. Try again with the same passkey."),
        ("passkey_register_failed", "The system couldn’t create a passkey. Try again."),
        ("passkey_cancelled", "The passkey prompt was closed."),
        ("passkey_prf_unavailable", "This passkey can’t unlock your account here (no PRF support)."),
        ("passkey_setup_incomplete", "This passkey was never fully set up, so it can’t unlock your account. Log in with an email code, then add a passkey in Settings → Account."),
        ("passkey_unknown", "This passkey isn’t linked to an account any more. Log in with an email code, then add a new passkey in Settings → Account."),
        ("passkey_verification_failed", "The passkey couldn’t be verified. Try again, or log in with an email code."),
        ("password_too_short", "Choose a password with at least 12 characters."),
        ("password_too_long", "That password is too long."),
        ("invalid_migration_code", "That code is wrong or expired. Check your code and try again."),
        ("invalid_credentials", "Wrong email or password."),
        ("invalid_authenticator_code", "That code is wrong. Enter the current code from your authenticator app."),
        ("login_expired", "This login has expired. Start over."),
        ("no_recovery_key", "That didn’t work. Check the code and your recovery key."),
        ("account_not_found", "That didn’t work. Check the code and your recovery key."),
        ("invalid_recovery_key", "That recovery key isn’t right. Check it and try again."),
        ("wrong_recovery_key", "That recovery key isn’t right. Check it and try again."),
        ("email_already_registered", "An account already uses this email. Log in instead."),
        ("guest_data_requires_signup", "Sign up on this device to keep your guest contacts and chats. To log in to a different account, delete the app’s data first."),
        ("username_taken", "That username is already taken. Pick another one."),
        ("invalid_username", "Use 3–40 lowercase letters, numbers or _, starting with a letter."),
        ("signup_full", "The beta is full for now. Thank you for your interest! Please try again later."),
        ("signup_email_not_allowed", "This email address hasn’t been approved for the preview."),
        ("signup_email_domain_not_allowed", "Use an email address approved for this preview."),
        ("transport_failed", "The server can’t be reached."),
    ]

    public static func code(_ error: Error) -> String {
        if let error = error as? CoreError { return error.code }
        return CoreError(String(describing: error)).code
    }

    public static func message(_ error: Error, fallback: String = CoreErrors.fallback) -> String {
        let code = code(error)
        return friendly.first { code.contains($0.0) }?.1 ?? fallback
    }

    /// A scanned connection QR could not be used (web AddContactPage `confirmRequest`).
    public static func scanMessage(_ error: Error) -> String {
        let code = code(error)
        if code.contains("unavailable") || code.contains("expired") {
            return "That QR code expired. Ask them to show it again and scan once more."
        }
        return message(error, fallback: "Couldn’t connect from that QR code. Ask them to show a fresh one.")
    }

    /// Sign up / log in errors (web AccountGate): known codes get a sentence, others show as is.
    public static func accountMessage(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return account.first { raw.contains($0.0) }?.1 ?? raw
    }
}

/// The shared core behind one device handle. Implementations serialize calls (one at a time)
/// and keep them off the main thread; every method may block on the network.
public protocol CoreBridge: Sendable {
    /// One op; returns the envelope's `result` or throws `CoreError(error)`.
    func call(_ op: String, _ args: JSONValue, bytes: Data?) async throws -> JSONValue
    /// Reopens the device from its journal record and base64 master key; returns `status`.
    func restore(record: JSONValue, master: String) async throws -> JSONValue
    /// The encrypted journal record written since the last take, nil when unchanged.
    func takeJournal() async -> JSONValue?
    /// The base64 master key, nil before an identity exists.
    func master() async -> String?
    /// Decrypted bytes of a chat attachment.
    func chatFile(chat: String, message: String) async throws -> Data
    /// Decrypted bytes of a post's media item: `part` is "thumb" (alias "preview"), "feed", "poster" or "full"
    /// (`sh_core_post_media`, the web worker's `post_media` op).
    func postMedia(post: String, index: Int, part: String) async throws -> Data
    /// Decrypted photo of a contact (`sh_core_contact_photo`, the web worker's `photo` op).
    func contactPhoto(id: String) async throws -> Data
    /// A profile image's bytes (`sh_core_profile_image`, the web worker's `profile_image` op):
    /// `person` is "me" or a core id, `kind` "public" or "private" (decrypted here; a connection's
    /// only), `size` "thumb" or "large".
    func profileImage(person: String, kind: String, size: String) async throws -> Data
    /// A profile background's bytes (`sh_core_profile_background`, the web worker's
    /// `profile_background` op): `person` "me" or a core id, `kind` "public" or "private"
    /// (decrypted here; a connection's only), `size` "card" (≈640 px) or "header" (≈1600 px).
    func profileBackground(person: String, kind: String, size: String) async throws -> Data
    /// A group chat's photo (`sh_core_group_photo`, the web worker's `group_photo` op): decrypted
    /// for members and verified against its image check; `size` "thumb" or "large".
    func groupPhoto(chat: String, size: String) async throws -> Data
    /// One size of a chat photo or video (`sh_core_chat_media`, the web worker's `chat_media`
    /// op): `part` "thumb", "feed", "poster" or "full"; `410` once expired.
    func chatMedia(chat: String, message: String, index: Int, part: String) async throws -> Data
    /// Decrypted artwork of a library sticker (`sh_core_sticker_bytes`, the web worker's
    /// `sticker_bytes` op): `part` "main", "still" or "anim" (docs/specs/stickers.md).
    func stickerBytes(id: String, part: String) async throws -> Data
    /// One file of a looked-up Telegram pack (`sh_core_telegram_sticker_file`, the web worker's
    /// `telegram_sticker_file` op), with the `file_id` and `ticket` from `telegram_sticker_set`.
    func telegramStickerFile(fileId: String, ticket: String) async throws -> Data
    /// A part of a received own-pack sticker (`sh_core_chat_sticker`, the web worker's
    /// `chat_sticker` op): `part` "media", "still" or "anim".
    func chatSticker(chat: String, message: String, part: String) async throws -> Data
    /// An encrypted backup file of this device's chat history (`sh_core_chat_backup_file`, the web
    /// worker's `chat_backup_file` op; docs/specs/chat-history.md). Records when it was made.
    func chatBackupFile() async throws -> Data
    /// Packets stored in the journal wait for an acknowledgement (`relay_ack_pending`).
    func relayAckPending() async -> Bool
}

public extension CoreBridge {
    func stickerBytes(id: String, part: String) async throws -> Data { throw CoreError("sticker_part_missing") }
    func telegramStickerFile(fileId: String, ticket: String) async throws -> Data { throw CoreError("telegram_import_unavailable") }
    func chatSticker(chat: String, message: String, part: String) async throws -> Data { throw CoreError("404: sticker_part_missing") }
    func chatBackupFile() async throws -> Data { throw CoreError("chat_backup_unavailable") }
    func relayAckPending() async -> Bool { false }
}

/// Where the encrypted journal record lives (a protected file in the app).
public protocol JournalStore: Sendable {
    func load() throws -> JSONValue?
    func save(_ record: JSONValue) throws
    func clear() throws
}

/// Where the master key lives (the Keychain in the app).
public protocol MasterKeyStore: Sendable {
    func load() -> String?
    func save(_ master: String) throws
    func clear() throws
}

/// In-memory stores: unit tests and UI test launches (nothing reaches disk or the Keychain).
public final class MemoryJournalStore: JournalStore, @unchecked Sendable {
    private let lock = NSLock()
    private var record: JSONValue?
    /// Every saved record in order (tests check what was committed when).
    public private(set) var saves: [JSONValue] = []
    public var failWrites = false
    public init(record: JSONValue? = nil) { self.record = record }
    public func load() throws -> JSONValue? { lock.withLock { record } }
    public func save(_ record: JSONValue) throws {
        try lock.withLock {
            if failWrites { throw CoreError("journal_write_failed") }
            self.record = record
            saves.append(record)
        }
    }
    public func clear() throws { lock.withLock { record = nil } }
}

public final class MemoryMasterKeyStore: MasterKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var master: String?
    public init(master: String? = nil) { self.master = master }
    public func load() -> String? { lock.withLock { master } }
    public func save(_ master: String) throws { lock.withLock { self.master = master } }
    public func clear() throws { lock.withLock { master = nil } }
}

/// The app's door to the core: serialized calls with the journal committed before each result.
public actor CoreClient {
    public let apiURL: String
    private let bridge: CoreBridge
    private let journal: JournalStore
    private let masterStore: MasterKeyStore
    private var storedMaster: String?
    private var poisoned = false

    public init(apiURL: String, bridge: CoreBridge, journal: JournalStore, masterStore: MasterKeyStore) {
        self.apiURL = apiURL
        self.bridge = bridge
        self.journal = journal
        self.masterStore = masterStore
        self.storedMaster = masterStore.load()
    }

    /// One op; the journal it wrote is stored before this returns (or throws).
    public func call(_ op: String, _ args: JSONValue = [:], bytes: Data? = nil) async throws -> JSONValue {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let result: JSONValue
        do {
            result = try await bridge.call(op, args, bytes: bytes)
        } catch {
            // Deleted on another device, or this device was signed out from another one
            // (docs/specs/account-security.md): forget this device's journal and key as well.
            if CoreError.wipesDevice(error) {
                forget()
                throw error
            }
            // A failed call may still have written (a session refresh): commit it too.
            try? await commit()
            throw error
        }
        if op == "sign_out" || op == "delete_account" {
            try? journal.clear()
            try? masterStore.clear()
            storedMaster = nil
            _ = await bridge.takeJournal()
            return result
        }
        try await commit()
        return try await afterCommit(op, result)
    }

    /// Device-owned history (docs/specs/chat-history.md; web core.worker.ts `afterCommit`): only
    /// now, with the journal holding the packets or the import stored, may the server learn that
    /// they are kept here, or that an imported transfer can be deleted. Each step commits what it
    /// changed; a failed step stays pending in the journal and runs after a later call.
    private func afterCommit(_ op: String, _ result: JSONValue) async throws -> JSONValue {
        var result = result
        if op == "history_transfer_import", result["status"].string == "imported" {
            if let done = try? await bridge.call("history_transfer_complete", [:], bytes: nil) { result = done }
            try await commit()
        }
        if op != "relay_ack", await bridge.relayAckPending() {
            _ = try? await bridge.call("relay_ack", [:], bytes: nil)
            try await commit()
        }
        return result
    }

    /// The encrypted chat backup file; the time it was made is committed before it is handed out.
    public func chatBackupFile() async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.chatBackupFile()
        try await commit()
        return bytes
    }

    /// Remove the journal and the master key (account deleted).
    private func forget() {
        try? journal.clear()
        try? masterStore.clear()
        storedMaster = nil
    }

    public func chatFile(chat: String, message: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.chatFile(chat: chat, message: message)
        try await commit()
        return bytes
    }

    public func contactPhoto(id: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.contactPhoto(id: id)
        try await commit()
        return bytes
    }

    public func postMedia(post: String, index: Int, part: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.postMedia(post: post, index: index, part: part)
        try await commit()
        return bytes
    }

    public func profileImage(person: String, kind: String, size: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.profileImage(person: person, kind: kind, size: size)
        try await commit()
        return bytes
    }

    public func profileBackground(person: String, kind: String, size: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.profileBackground(person: person, kind: kind, size: size)
        try await commit()
        return bytes
    }

    public func chatMedia(chat: String, message: String, index: Int, part: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.chatMedia(chat: chat, message: message, index: index, part: part)
        try await commit()
        return bytes
    }

    public func groupPhoto(chat: String, size: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.groupPhoto(chat: chat, size: size)
        try await commit()
        return bytes
    }

    public func stickerBytes(id: String, part: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.stickerBytes(id: id, part: part)
        try await commit()
        return bytes
    }

    public func chatSticker(chat: String, message: String, part: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.chatSticker(chat: chat, message: message, part: part)
        try await commit()
        return bytes
    }

    public func telegramStickerFile(fileId: String, ticket: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.telegramStickerFile(fileId: fileId, ticket: ticket)
        try await commit()
        return bytes
    }

    /// Reopens this device when a journal for this server and a master key exist.
    /// Returns nil when there is nothing to restore; throws when restoring failed.
    public func restoreIfPossible() async throws -> JSONValue? {
        guard let record = try? journal.load(), let master = masterStore.load() else { return nil }
        // A journal written for another server (a changed SocialHubAPIURL) is ignored.
        guard record["api_url"].string == apiURL else { return nil }
        let status = try await bridge.restore(record: record, master: master)
        storedMaster = master
        try await commit()
        return status
    }

    private func commit() async throws {
        guard let record = await bridge.takeJournal() else { return }
        do {
            // The key first: a journal without its key could never be opened.
            if let master = await bridge.master(), master != storedMaster {
                try masterStore.save(master)
                storedMaster = master
            }
            try journal.save(record)
        } catch {
            poisoned = true
            throw CoreError("journal_write_failed_reopen_required")
        }
    }
}
