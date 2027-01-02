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
    public static var fallback: String { L10n.Errors.fallback }

    /// Computed: the sentences follow the UI language (`errors.*`, the same keys as web `errors.ts`).
    static var friendly: [(String, String)] { [
        // Lockdown (docs/specs/lockdown.md LD-18 to LD-21): refused on this device.
        ("lockdown_public_comment", L10n.Privacy.lockdownNoComment),
        ("lockdown_public_like", L10n.Privacy.lockdownNoLike),
        ("lockdown_picture_like", L10n.Privacy.lockdownNoPictureLike),
        ("lockdown_public_post", L10n.Privacy.lockdownNoPost),
        ("lockdown_message_request", L10n.Privacy.lockdownNoRequest),
        // No place for another guest; its code contains two older ones, so it comes first
        // (docs/specs/guest-limit-and-numbers.md).
        ("guest_signup_full", L10n.Errors.guestsFull),
        // Group chats (docs/specs/group-chats.md); before the generic "rate_limited".
        ("community_cloud_acknowledgment_required", L10n.Groups.communityReviewCloudWarning),
        ("community_cloud_unavailable", L10n.Groups.communityReviewUnavailable),
        ("community_cloud_daily_cap", L10n.Groups.communityReviewCloudLimit),
        ("community_cloud_monthly_cap", L10n.Groups.communityReviewCloudLimit),
        ("community_cloud_rate_limited", L10n.Groups.communityReviewCloudLimit),
        ("community_cloud_blocked", L10n.Groups.communityReviewBlocked),
        ("community_cloud_not_cleared", L10n.Groups.communityReviewBlocked),
        ("community_media_wait", L10n.Groups.communityReviewWait),
        ("community_media_limit", L10n.Groups.communityReviewMediaLimit),
        ("group_name_not_allowed", L10n.Errors.groupNameNotAllowed),
        ("group_name_check_unavailable", L10n.Errors.groupNameCheckUnavailable),
        ("invalid_group_name", L10n.Errors.invalidGroupName),
        ("group_rate_limited", L10n.Errors.groupRateLimited),
        ("group_check_rate_limited", L10n.Errors.groupCheckRateLimited),
        ("too_many_members", L10n.Errors.tooManyMembers),
        ("group_full", L10n.Errors.groupFull),
        ("admin_required", L10n.Errors.adminRequired),
        ("creator_stays_admin", L10n.Errors.creatorStaysAdmin),
        ("peer_key_package_pending", L10n.Errors.peerKeyPackagePending),
        ("in_person_connection_required", L10n.Errors.inPersonConnectionRequired),
        ("pending_outbox_requires_retry", L10n.Errors.pendingOutboxRequiresRetry),
        ("device_enrollment_pending", L10n.Errors.deviceEnrollmentPending),
        // Interests (docs/specs/interests.md); before the generic codes they contain.
        ("interest_check_unavailable", L10n.Errors.interestCheckUnavailable),
        ("interest_check_rate_limited", L10n.Errors.interestCheckRateLimited),
        ("invalid_interest_tag", L10n.Errors.invalidInterestTag),
        ("invalid_interest", L10n.Errors.invalidInterest),
        ("interest_check_required", L10n.Errors.interestCheckRequired),
        ("public_posting_paused", L10n.Errors.publicPostingPaused),
        // Paid plans (docs/specs/subscriptions.md): publishing needs a subscription, the storage cap, the
        // profile photo checks, and a plan bought elsewhere.
        ("plan_required", L10n.Errors.planRequired),
        ("quota_storage", L10n.Errors.quotaStorage),
        ("quota_profile_checks", L10n.Errors.quotaProfileChecks),
        ("subscribed_in_app", L10n.Errors.subscribedInApp),
        ("subscription_of_another_account", L10n.Billing.purchaseFailed),
        // About me on the own profile: the public text and links (docs/specs/private-profile.md).
        ("about_guidelines", L10n.Errors.aboutGuidelines),
        ("about_check_unavailable", L10n.Errors.aboutCheckUnavailable),
        ("invalid_public_about", L10n.Errors.invalidPublicAbout),
        ("invalid_public_link", L10n.Errors.invalidPublicLink),
        ("too_many_public_links", L10n.Errors.tooManyPublicLinks),
        ("document_too_large", L10n.Errors.documentTooLarge),
        ("daily_files_limit", L10n.Errors.dailyFilesLimit),
        ("unsupported_public_document", PostDocument.publicError),
        ("private_profile_too_large", L10n.Errors.privateProfileTooLarge),
        // Ways to reach you, as the core checks them (contact_model::validate_account).
        ("invalid_account", L10n.Errors.invalidAccount),
        ("unsafe_account_href", L10n.Errors.unsafeAccountHref),
        ("too_many_accounts", L10n.Errors.tooManyAccounts),
        ("profile_rate_limited", L10n.Errors.profileRateLimited),
        ("invalid_accounts", L10n.Errors.invalidAccounts),
        ("invalid_phone", L10n.Errors.invalidPhone),
        ("invalid_email", L10n.Errors.invalidEmail),
        ("message_rate_limited", L10n.Errors.messageRateLimited),
        ("community_message_limit", L10n.Errors.messageRateLimited),
        ("connection_rate_limited", L10n.Errors.connectionRateLimited),
        ("daily_connection_limit", L10n.Errors.dailyConnectionLimit),
        ("qr_rate_limited", L10n.Errors.qrRateLimited),
        ("registration_rate_limited", L10n.Errors.registrationRateLimited),
        ("rate_limited", L10n.Errors.rateLimited),
        ("message_too_large", L10n.Errors.messageTooLarge),
        // Native only: the 4 MiB check before upload (web real.ts throws this sentence).
        ("attachment_too_large", L10n.Errors.attachmentTooLarge),
        ("account_required", L10n.Errors.accountRequiredFiles),
        ("username_taken", L10n.Errors.usernameTaken),
        ("invalid_username", L10n.Errors.invalidUsername),
        ("guest_daily_call_limit", L10n.Errors.guestDailyCallLimitMinutes),
        ("own_connection_code", L10n.Errors.ownConnectionCodeScan),
        ("connection_code_expired", L10n.Errors.connectionCodeExpiredLink),
        ("connection_code_used", L10n.Errors.connectionCodeUsed),
        ("qr_clock_skew", L10n.Errors.qrClockSkew),
        ("already_connected", L10n.Errors.alreadyConnected),
        ("call_needs_update", L10n.Errors.callNeedsUpdate),
        ("pairing_needs_link", L10n.Errors.pairingNeedsLink),
        ("profile_required", L10n.Errors.profileRequired),
        ("transport_failed", L10n.Errors.transportFailed),
    ] }

    /// Account dialog wording (web AccountGate `message`): unknown codes are shown as they are.
    static var account: [(String, String)] { [
        ("invalid_verification", L10n.Errors.invalidVerification),
        ("wrong_password", L10n.Errors.wrongPassword),
        ("too_many_attempts", L10n.Errors.tooManyAttempts),
        ("passkey_window_unavailable", L10n.Errors.passkeyWindowUnavailable),
        ("passkey_unavailable", L10n.Errors.passkeyUnavailable),
        ("passkey_assert_failed", L10n.Errors.passkeyAssertFailed),
        ("passkey_unlock_failed", L10n.Errors.passkeyUnlockFailed),
        ("passkey_register_failed", L10n.Errors.passkeyRegisterFailed),
        ("passkey_cancelled", L10n.Errors.passkeyCancelled),
        ("passkey_prf_unavailable", L10n.Errors.passkeyPrfUnavailable),
        ("passkey_setup_incomplete", L10n.Errors.passkeySetupIncomplete),
        ("passkey_unknown", L10n.Errors.passkeyUnknown),
        ("passkey_verification_failed", L10n.Errors.passkeyVerificationFailed),
        ("password_too_common", L10n.Onboarding.passwordStrengthCommon),
        ("password_too_short", L10n.Errors.passwordTooShort),
        ("password_too_long", L10n.Errors.passwordTooLong),
        ("invalid_migration_code", L10n.Errors.invalidMigrationCode),
        ("invalid_credentials", L10n.Errors.invalidCredentials),
        ("invalid_authenticator_code", L10n.Errors.invalidAuthenticatorCode),
        ("login_expired", L10n.Errors.loginExpired),
        ("no_recovery_key", L10n.Errors.recoveryFailed),
        ("account_not_found", L10n.Errors.recoveryFailed),
        ("invalid_recovery_key", L10n.Errors.invalidRecoveryKey),
        ("wrong_recovery_key", L10n.Errors.invalidRecoveryKey),
        ("invalid_backup_code", L10n.Errors.invalidBackupCode),
        ("invalid_reset_challenge", L10n.Errors.resetExpired),
        ("no_recovery_passkey", L10n.Errors.noRecoveryPasskey),
        ("email_already_registered", L10n.Errors.emailAlreadyRegistered),
        ("guest_data_requires_signup", L10n.Errors.guestDataRequiresSignupDevice),
        ("username_taken", L10n.Errors.usernameTakenPickAnother),
        ("invalid_username", L10n.Errors.invalidUsername),
        ("guest_signup_full", L10n.Errors.guestsFull), // before signup_full, which it contains
        ("signup_full", L10n.Errors.signupFull),
        ("signup_email_not_allowed", L10n.Errors.signupEmailNotAllowed),
        ("signup_email_domain_not_allowed", L10n.Errors.signupEmailDomainNotAllowed),
        ("transport_failed", L10n.Errors.serverUnreachable),
    ] }

    public static func code(_ error: Error) -> String {
        if let error = error as? CoreError { return error.code }
        return CoreError(String(describing: error)).code
    }

    public static func message(_ error: Error, fallback: String = CoreErrors.fallback) -> String {
        let code = code(error)
        // 402 `plan_horizon` names the days the plan allows (Plus: 92) when the message has them.
        if case .horizon(let days) = UpgradeReason.from(error, fallback: .general) {
            return L10n.Errors.planHorizon(days: L10nFormat.number(days))
        }
        return friendly.first { code.contains($0.0) }?.1 ?? fallback
    }

    /// A scanned connection QR could not be used (web AddContactPage `confirmRequest`).
    public static func scanMessage(_ error: Error) -> String {
        let code = code(error)
        if code.contains("unavailable") || code.contains("expired") {
            return L10n.Errors.scanExpired
        }
        return message(error, fallback: L10n.Errors.scanFailed)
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
    /// QR codes from `qr_material` (`sh_qr_codes`), made at once on the calling thread: never
    /// queued behind the core's network calls (docs/specs/offline-qr.md).
    func qrCodes(material: JSONValue, nowMs: Double, count: Int) throws -> JSONValue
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
    /// One part of an opened synced draft's media item (`sh_core_draft_media`, the web worker's
    /// `draft_media` op): `part` "file", "preview", "feed", "poster" or "document"
    /// (docs/specs/posting.md "Drafts").
    func draftMedia(handle: String, part: String) async throws -> Data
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
    func draftMedia(handle: String, part: String) async throws -> Data { throw CoreError("404: media_part_missing") }
    func telegramStickerFile(fileId: String, ticket: String) async throws -> Data { throw CoreError("telegram_import_unavailable") }
    func chatSticker(chat: String, message: String, part: String) async throws -> Data { throw CoreError("404: sticker_part_missing") }
    func chatBackupFile() async throws -> Data { throw CoreError("chat_backup_unavailable") }
    func relayAckPending() async -> Bool { false }
}

/// Where the encrypted journal record lives (a protected file in the app).
public protocol JournalStore: Sendable {
    func load() throws -> JSONValue?
    /// Header and encrypted slots are read independently for indexed journals.
    func loadChatHeader() throws -> JSONValue?
    func loadChatPage(slot: Int) throws -> JSONValue?
    func save(_ record: JSONValue) throws
    func clear() throws
}

public extension JournalStore {
    func loadChatHeader() throws -> JSONValue? { try load() }
    func loadChatPage(slot: Int) throws -> JSONValue? { nil }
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

public extension CoreBridge {
    func qrCodes(material: JSONValue, nowMs: Double, count: Int) throws -> JSONValue {
        throw CoreError("qr_codes_unavailable")
    }
}

/// The app's door to the core: serialized calls with the journal committed before each result.
public actor CoreClient {
    public let apiURL: String
    private let bridge: CoreBridge
    private let journal: JournalStore
    private let masterStore: MasterKeyStore
    private let makeLocalReader: (@Sendable () throws -> any CoreBridge)?
    private var storedMaster: String?
    private var poisoned = false
    private var journalRevision: UInt64 = 0
    /// Counts the wipes (`forget`): a call that was already running when the device was wiped must
    /// not write its journal or key back afterwards.
    private var wipeEpoch: UInt64 = 0
    private var projectingPage = false
    private var pageWaiters: [CheckedContinuation<Void, Never>] = []
    private var localReader: (account: String, bridge: any CoreBridge)?

    /// QR codes from material kept in memory, at once and on the calling thread (no queue).
    public nonisolated func qrCodes(material: JSONValue, nowMs: Double, count: Int) throws -> JSONValue {
        try bridge.qrCodes(material: material, nowMs: nowMs, count: count)
    }

    public init(apiURL: String, bridge: CoreBridge, journal: JournalStore, masterStore: MasterKeyStore,
                makeLocalReader: (@Sendable () throws -> any CoreBridge)? = nil) {
        self.apiURL = apiURL
        self.bridge = bridge
        self.journal = journal
        self.masterStore = masterStore
        self.makeLocalReader = makeLocalReader
    }

    /// One op; the journal it wrote is stored before this returns (or throws).
    public func call(_ op: String, _ args: JSONValue = [:], bytes: Data? = nil) async throws -> JSONValue {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let result: JSONValue
        let epoch = wipeEpoch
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
            if epoch == wipeEpoch { try? await commit() }
            throw error
        }
        if op == "sign_out" || op == "delete_account" {
            forget()
            _ = await bridge.takeJournal()
            return result
        }
        // Wiped while this call was running (deleted or signed out elsewhere): drop what it wrote.
        if epoch != wipeEpoch {
            _ = await bridge.takeJournal()
            throw CancellationError()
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
        if op == "message_schedule_prepare", let id = result["id"].text {
            result = try await bridge.call("message_schedule_commit", ["id": .string(id)], bytes: nil)
            try await commit()
        }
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

    func setInitialDevicePlatform(_ platform: DevicePlatform) async {
        _ = try? await bridge.call("device_platform", ["platform": .string(platform.rawValue)], bytes: nil)
    }

    /// A read-only view of the last durable journal. The live handle can be blocked inside
    /// an HTTP call, so the native app supplies a separate handle with its own queue.
    func cachedChatMessages(_ id: String, account: String, before: String? = nil,
                            after: String? = nil, around: String? = nil, pinned: Bool = false,
                            unreadAfter: Int? = nil, unreadFromDevice: Bool = false, related: [String]? = nil, limit: Int = 40) async throws -> [JSONValue] {
        var fields: [String: JSONValue] = ["id": .string(id), "local": true, "limit": .number(Double(limit))]
        if let related { fields["related"] = .array(related.map(JSONValue.string)) }
        if unreadFromDevice { fields["unreadFromDevice"] = true }
        if let unreadAfter { fields["unreadAfter"] = .number(Double(unreadAfter)) }
        if let before { fields["before"] = .string(before) }
        if let after { fields["after"] = .string(after) }
        if let around { fields["around"] = .string(around) }
        if pinned { fields["pinned"] = true }
        let args = JSONValue.object(fields)
        guard !poisoned else { throw CoreError("journal_write_failed_reopen_required") }
        guard let makeLocalReader else {
            return try await bridge.call("chat_messages", args, bytes: nil).array ?? []
        }
        let revision = journalRevision
        let reader: any CoreBridge
        if let localReader, localReader.account == account {
            reader = localReader.bridge
        } else {
            guard let master = storedMaster, let record = try journal.loadChatHeader(),
                  record["api_url"].string == apiURL else { throw CancellationError() }
            reader = try makeLocalReader()
            let status = CoreStatus(try await reader.call("chat_reader_restore", ["record": record, "master": .string(master)], bytes: nil))
            guard status.accountId == account, storedMaster == master, !poisoned else { throw CancellationError() }
            if journalRevision == revision { localReader = (account, reader) }
        }
        let rows = try await projectCachedPage(reader, args: args, revision: revision)
        // A write during the read leaves no usable page. An empty answer would read as "nothing
        // older" and cut the history off, so ask the writer, whose reads are serial.
        guard revision == journalRevision, !poisoned else {
            guard !poisoned, storedMaster != nil else { throw CancellationError() }
            return try await bridge.call("chat_messages", args, bytes: nil).array ?? []
        }
        if rows.contains(where: { !$0["media_expiry"].isNull }) {
            // The live handle owns active view-once playback. Other reads may use the
            // detached reader while this local query waits for the writer.
            let current = try await bridge.call("chat_messages", args, bytes: nil).array ?? []
            guard revision == journalRevision, !poisoned else { throw CancellationError() }
            return current
        }
        return rows
    }

    /// The FFI calls are serial, but awaiting each missing disk slot yields this actor.
    /// Keep a projection and all its supply retries together on the detached reader.
    private func projectCachedPage(_ reader: any CoreBridge, args: JSONValue, revision: UInt64) async throws -> [JSONValue] {
        if projectingPage {
            await withCheckedContinuation { pageWaiters.append($0) }
        } else {
            projectingPage = true
        }
        defer {
            if pageWaiters.isEmpty { projectingPage = false }
            else { pageWaiters.removeFirst().resume() }
        }
        try Task.checkCancellation()
        var supplied = Set<Int>()
        do {
            while revision == journalRevision, !poisoned, storedMaster != nil {
                do {
                    return try await reader.call("chat_messages", args, bytes: nil).array ?? []
                } catch let error as CoreError {
                    let prefix = "chat_journal_page_needed:"
                    guard error.raw.hasPrefix(prefix), let slot = Int(error.raw.dropFirst(prefix.count)),
                          slot >= 0, supplied.insert(slot).inserted, revision == journalRevision,
                          let envelope = try journal.loadChatPage(slot: slot) else { throw error }
                    _ = try await reader.call("chat_reader_supply", ["slot": .number(Double(slot)), "envelope": envelope], bytes: nil)
                }
            }
        } catch {
            // An interrupted filesystem read cannot complete this generation's projection.
            // Dropping the cached handle releases any envelopes it had already requested.
            if revision == journalRevision { localReader = nil }
            throw error
        }
        // The revision moved on or the account closed: unknown, never an empty page.
        throw CancellationError()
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
        wipeEpoch &+= 1
        localReader = nil
        journalRevision &+= 1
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

    public func draftMedia(handle: String, part: String) async throws -> Data {
        if poisoned { throw CoreError("journal_write_failed_reopen_required") }
        let bytes = try await bridge.draftMedia(handle: handle, part: part)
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
        // Rust restore opens an existing durable record without writing a journal. Avoid
        // asking the live transport queue again, after its account has become usable.
        storedMaster = master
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
            localReader = nil
            journalRevision &+= 1
        } catch {
            poisoned = true
            throw CoreError("journal_write_failed_reopen_required")
        }
    }
}
