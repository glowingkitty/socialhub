// Device-owned chat history (docs/specs/chat-history.md): messages live on the account's devices
// and the server only passes new ones on. This file holds the wording of Settings → Backups
// → Chat history, "Bring your chat history" and the chat list banner, the shapes of the core's
// `chat_backup_*` and `history_transfer_*` results, the live service over the shared core and the
// fixture demo's stand-in. Encryption, backup files, cloud upload, transfer sealing and restores
// all happen in the Rust core (`chat_backup.rs`, `chat_history.rs`); nothing here touches keys
// beyond showing a new one once.
//
// Web counterparts: frontend/src/lib/components/ChatHistorySettings.tsx (HISTORY_COPY,
// platformName, historyError), frontend/src/lib/components/HistorySetup.tsx (SETUP_COPY),
// frontend/src/lib/components/HistoryBanner.tsx, frontend/src/lib/history-prompt.ts,
// frontend/src/lib/backend/real.ts (history), frontend/src/lib/demo-history.ts,
// frontend/src/lib/backend/types.ts (HistoryBackend)
import Foundation

// MARK: - Wording

/// The wording of chat history settings, setup and banner (same as the web).
public enum HistoryCopy {
    public static var title: String { L10n.History.title }
    public static var note: String { L10n.History.note }
    /// Native counterpart of the web's browser note (an allowed difference: "this device").
    public static var deviceKept: String { L10n.History.deviceKept }
    public static var fileTitle: String { L10n.History.fileTitle }
    public static var recommended: String { L10n.History.recommended }
    public static var fileNote: String { L10n.History.fileNote }
    public static var fileNone: String { L10n.History.fileNone }
    public static var fileLast: String { L10n.History.fileLast }
    public static var fileMake: String { L10n.History.fileMake }
    public static var fileSavedQuestion: String { L10n.History.fileSavedQuestion }
    public static var fileSavedNote: String { L10n.History.fileSavedNote }
    public static var fileSavedYes: String { L10n.History.fileSavedYes }
    public static var notYet: String { L10n.History.notYet }
    public static var cloudTitle: String { L10n.History.cloudTitle }
    public static var cloudSwitch: String { L10n.History.cloudSwitch }
    public static var cloudNote: String { L10n.History.cloudNote }
    public static var cloudLast: String { L10n.History.cloudLast }
    public static var cloudNow: String { L10n.History.cloudNow }
    public static var cloudOffQuestion: String { L10n.History.cloudOffQuestion }
    public static var cloudOffNote: String { L10n.History.cloudOffNote }
    public static var cloudOff: String { L10n.History.cloudOff }
    public static var keyTitle: String { L10n.History.keyTitle }
    public static var keyNote: String { L10n.History.keyNote }
    public static var keyConfirm: String { L10n.History.keyConfirm }
    public static var keyDone: String { L10n.History.keyDone }
    public static var restoreTitle: String { L10n.History.restoreTitle }
    public static var restoreFile: String { L10n.History.restoreFile }
    public static var restoreCloud: String { L10n.History.restoreCloud }
    public static var restoreKey: String { L10n.History.restoreKey }
    public static var restoreRun: String { L10n.History.restoreRun }
    public static var restoring: String { L10n.History.restoring }
    public static var restoreNote: String { L10n.History.restoreNote }
    public static var restoreChoose: String { L10n.History.restoreChoose }
    public static var devicesTitle: String { L10n.History.devicesTitle }
    public static var devicesNote: String { L10n.History.devicesNote }
    public static var devicesNone: String { L10n.History.devicesNone }
    public static var devicesList: String { L10n.History.devicesList }
    public static var approve: String { L10n.History.approve }
    public static var decline: String { L10n.History.decline }
    /// Web: "Bring history to this browser" (allowed difference: "this device").
    public static var bringHere: String { L10n.History.bringHere }
    public static var lossNote: String { L10n.History.lossNote }
    public static var guestNote: String { L10n.History.guestNote }
    public static var working: String { L10n.History.working }
    public static var copied: String { L10n.History.copied }
    public static var cloudSaved: String { L10n.History.cloudSaved }
    // Photos and files in the cloud backup (web HISTORY_COPY.media*).
    public static var mediaSwitch: String { L10n.History.mediaSwitch }
    /// Web adds "A browser keeps only photo previews, so photos and files are added from the app
    /// on your phone or computer." (allowed difference: the app adds its own files).
    public static var mediaNote: String { L10n.History.mediaNote }
    public static func mediaLine(count: Int, bytes: Int) -> String { L10n.History.mediaLine(count: L10nFormat.number(count), size: ChatFilesLogic.format(bytes)) }
    /// The caps as the owner set them (decimal: 100 MB, 1 GB; web `capText`).
    public static func capText(_ bytes: Int) -> String {
        bytes >= 1_000_000_000 ? "\(Self.trimmed(Double(bytes) / 1e9)) GB" : "\(Int((Double(bytes) / 1e6).rounded())) MB"
    }
    private static func trimmed(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
    public static var declined: String { L10n.History.declined }
    public static func sent(to platform: String) -> String { L10n.History.sent(platform: HistoryCopy.platformName(platform)) }
    public static func restored(_ count: Int) -> String { L10n.History.restored(count: count) }
    public static func approveLabel(_ request: HistoryTransferRequest) -> String {
        L10n.History.approveLabel(platform: platformName(request.platform), code: request.code)
    }
    /// "Last backup file: today".
    public static func fileLine(_ status: HistoryBackupStatus?, now: Date = Date()) -> String {
        guard let at = status?.localAt else { return fileNone }
        return L10n.History.fileLine(when: SecurityCopy.day(at, now: now))
    }
    /// "Last cloud backup: today · 1.8 MB of 100 MB".
    public static func cloudLine(_ cloud: HistoryBackupStatus.Cloud, limit: Int, now: Date = Date()) -> String {
        L10n.History.cloudLine(when: SecurityCopy.day(cloud.at, now: now), used: ChatFilesLogic.format(cloud.bytes), total: capText(limit))
    }
    /// The backup file's name ("SocialHub chat backup 2026-12-11.shbackup").
    public static func fileName(_ date: Date = Date()) -> String {
        "SocialHub chat backup \(SharedFormatters.string(date, .format("yyyy-MM-dd"), locale: Locale(identifier: "en_US_POSIX"), timeZone: TimeZone(identifier: "UTC")!)).shbackup"
    }

    // "Bring your chat history" (web SETUP_COPY).
    public static var setupTitle: String { L10n.History.setupTitle }
    public static var setupNote: String { L10n.History.setupNote }
    public static var setupTransfer: String { L10n.History.setupTransfer }
    public static var setupTransferNote: String { L10n.History.setupTransferNote }
    public static var setupFile: String { L10n.History.setupFile }
    public static var setupCloud: String { L10n.History.setupCloud }
    public static var setupSkip: String { L10n.History.setupSkip }
    public static var setupSkipNote: String { L10n.History.setupSkipNote }
    public static var waitingTitle: String { L10n.History.waitingTitle }
    public static var waitingNote: String { L10n.History.waitingNote }
    public static var waitingOffline: String { L10n.History.waitingOffline }
    public static var waitingDeclined: String { L10n.History.waitingDeclined }
    public static var waitingExpired: String { L10n.History.waitingExpired }
    public static var askAgain: String { L10n.History.askAgain }
    public static var cancel: String { L10n.History.cancel }
    public static func moved(_ count: Int) -> String { L10n.History.moved(count: count) }

    // The chat list banner (web HISTORY_BANNER_TEXT).
    public static var bannerText: String { L10n.History.bannerText }
    public static var bannerChoose: String { L10n.History.bannerChoose }
    public static var bannerClose: String { L10n.History.bannerClose }

    /// The device a request comes from (web `platformName`).
    public static func platformName(_ platform: String) -> String {
        switch platform {
        case "iphone": "iPhone"
        case "ipad": "iPad"
        case "mac": "Mac"
        case "watch": "Apple Watch" // i18n-ignore: product name
        case "cli", "tui": "Terminal"
        default: platform.hasPrefix("web") ? "Browser" : L10n.History.newDevice
        }
    }

    /// A failed history action (web `historyError`).
    public static func error(_ error: Error) -> String {
        let text = (error as? CoreError)?.raw ?? String(describing: error)
        if text.contains("unlock_failed") || text.contains("invalid_backup_key") { return L10n.History.badKey }
        if text.contains("invalid_chat_backup") || text.contains("unsupported_chat_backup") { return L10n.History.badFile }
        if text.contains("history_quota_exceeded") { return L10n.History.cloudLimit }
        if text.contains("no_cloud_backup") { return L10n.History.noCloud }
        if text.contains("backup_too_large") || text.contains("history_too_large") { return L10n.History.tooLarge }
        if text.contains("transfer_closed") { return L10n.History.transferClosed }
        if text.contains("too_many_transfers") { return L10n.History.tooMany }
        return L10n.History.failed
    }

    /// The key is confirmed by typing its last 4 characters (case-sensitive, like the web).
    public static func keyConfirmed(_ key: String, typed: String) -> Bool {
        typed.trimmingCharacters(in: .whitespaces) == String(key.suffix(4))
    }

    /// Restore needs a key of plausible length (web: at least 20 characters).
    public static func keyLooksComplete(_ key: String) -> Bool { key.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20 }
}

// MARK: - Shapes

/// The account's backups (`chat_backup_status`).
public struct HistoryBackupStatus: Equatable, Sendable {
    public struct Cloud: Equatable, Sendable {
        public var at: Date
        /// Messages and media together.
        public var bytes: Int
        public var mediaCount: Int
        public var mediaBytes: Int
        public init(at: Date, bytes: Int, mediaCount: Int = 0, mediaBytes: Int = 0) {
            self.at = at; self.bytes = bytes; self.mediaCount = mediaCount; self.mediaBytes = mediaBytes
        }
    }
    /// The current cloud backup, or nil.
    public var cloud: Cloud?
    /// Cloud backup is switched on on this device.
    public var cloudOn: Bool
    /// When a backup file from this device was last saved.
    public var localAt: Date?
    /// This device has a backup key.
    public var hasKey: Bool
    /// The cloud cap on stored ciphertext (messages only).
    public var limit: Int
    /// The cloud backup includes photos and files (opt-in).
    public var withMedia: Bool
    /// The cap with photos and files (messages and media together).
    public var mediaLimit: Int

    public init(cloud: Cloud? = nil, cloudOn: Bool = false, localAt: Date? = nil, hasKey: Bool = false, limit: Int = HistoryLogic.cloudLimit,
                withMedia: Bool = false, mediaLimit: Int = HistoryLogic.mediaLimit) {
        self.cloud = cloud; self.cloudOn = cloudOn; self.localAt = localAt; self.hasKey = hasKey; self.limit = limit
        self.withMedia = withMedia; self.mediaLimit = mediaLimit
    }

    /// The cap that applies now.
    public var activeLimit: Int { withMedia ? mediaLimit : limit }

    /// The core's JSON (web real.ts `backupStatus`).
    public init(_ json: JSONValue) {
        if let size = json["backup"]["size"].int, let at = json["backup"]["published_at"].string.flatMap(SharedFormatters.parseISO) {
            cloud = Cloud(at: at, bytes: json["backup"]["total_bytes"].int ?? size,
                          mediaCount: json["backup"]["media"]["count"].int ?? 0, mediaBytes: json["backup"]["media"]["bytes"].int ?? 0)
        } else {
            cloud = nil
        }
        cloudOn = json["cloud_on"].bool == true || cloud != nil
        localAt = MediaSyncLogic.date(json["local_at"].double)
        hasKey = json["has_key"].bool == true
        limit = json["limits"]["messages"].int ?? HistoryLogic.cloudLimit
        withMedia = json["backup"]["with_media"].bool == true
        mediaLimit = json["limits"]["media"].int ?? HistoryLogic.mediaLimit
    }
}

/// A new device of this account asking for history (`history_transfer_requests`).
public struct HistoryTransferRequest: Equatable, Sendable, Identifiable {
    public var id: String
    public var platform: String
    public var code: String
    public var createdAt: Date?
    public init(id: String, platform: String, code: String, createdAt: Date? = nil) {
        self.id = id; self.platform = platform; self.code = code; self.createdAt = createdAt
    }
    public init?(_ json: JSONValue) {
        guard let id = json["id"].text, let code = json["code"].text else { return nil }
        self.init(id: id, platform: json["platform"].string ?? "", code: code,
                  createdAt: json["created_at"].string.flatMap(SharedFormatters.parseISO))
    }
}

/// This device's own request for history (web `OwnHistoryTransfer`).
public enum OwnHistoryTransfer: Equatable, Sendable {
    case none
    case expired
    case requested(code: String)
    case declined(code: String)
    case complete(messages: Int)

    /// The core's status (web real.ts `ownTransfer`): "approved" still waits for the import.
    public init(_ json: JSONValue) {
        let code = json["code"].text ?? ""
        switch json["status"].string {
        case "requested", "approved": self = .requested(code: code)
        case "declined": self = .declined(code: code)
        case "complete", "imported": self = .complete(messages: json["messages"].int ?? 0)
        case "expired": self = .expired
        default: self = .none
        }
    }

    public var code: String? {
        switch self {
        case .requested(let code), .declined(let code): code
        default: nil
        }
    }
}

public struct HistoryBackupKey: Equatable, Sendable {
    public var key: String
    /// Made just now: shown once before anything uses it.
    public var created: Bool
    public init(key: String, created: Bool) { self.key = key; self.created = created }
}

public enum HistoryLogic {
    /// The cloud cap for messages (server `HistoryLimits.backup_bytes`).
    public static let cloudLimit = 100_000_000
    /// The cloud cap with photos and files (server `HistoryLimits.backup_media_bytes`).
    public static let mediaLimit = 1_000_000_000
    /// Largest photo or file in a cloud backup (core `MAX_BACKUP_MEDIA_ITEM`).
    public static let mediaItemLimit = 100 * 1024 * 1024
    /// Sealing adds a little per item (16 bytes a MiB, a prefix and a header).
    static let mediaOverhead = 8 * 1024

    /// The photos and files to add to the cloud backup: newest first, one per item, each within
    /// the item limit, until the cap (messages already counted in `used`).
    public static func backupMedia(_ candidates: [BackupMediaCandidate], cap: Int, used: Int) -> [BackupMediaCandidate] {
        var seen = Set<String>()
        var total = used
        var picked: [BackupMediaCandidate] = []
        for item in candidates.sorted(by: { $0.at > $1.at }) where item.size <= mediaItemLimit {
            guard seen.insert(item.key).inserted else { continue }
            let cost = item.size + item.size / (1024 * 1024) * 16 + mediaOverhead
            guard total + cost <= cap else { continue }
            total += cost
            picked.append(item)
        }
        return picked
    }
    /// How often a waiting new device looks for the approval (web `pollEvery`).
    public static let setupPoll: Duration = .seconds(3)
    /// How often Settings looks for new devices asking (web: 5 s).
    public static let requestsPoll: Duration = .seconds(5)
    /// Core ops that sign an existing account in on this device (web `NEW_DEVICE_OPS`): after one,
    /// the chat list offers to bring the history.
    public static let newDeviceOps: Set<String> = [
        "login", "passkey_login_finish", "pairing_finish", "password_login", "password_login_code", "recover", "authenticator_login",
    ]
    /// The banner stays due across launches until the person chooses or closes it (web
    /// localStorage `socialhub-history-setup`).
    public static let promptKey = "socialhub-history-setup"

    public static func promptDue(_ defaults: UserDefaults = .standard) -> Bool { defaults.string(forKey: promptKey) == "due" }
    public static func setPromptDue(_ due: Bool, _ defaults: UserDefaults = .standard) {
        if due { defaults.set("due", forKey: promptKey) } else { defaults.removeObject(forKey: promptKey) }
    }
}

// MARK: - Media in the cloud backup

/// A full-size photo or file stored on this device that a cloud backup could carry.
public struct BackupMediaCandidate: Equatable, Sendable {
    public var chat: String
    public var message: String
    public var index: Int
    public var size: Int
    public var kind: ChatMedia.Kind
    /// When the message was sent (newest go first).
    public var at: Date
    public init(chat: String, message: String, index: Int, size: Int, kind: ChatMedia.Kind, at: Date) {
        self.chat = chat; self.message = message; self.index = index; self.size = size; self.kind = kind; self.at = at
    }
    public var key: String { MediaSyncLogic.itemKey(chat: chat, message: message, index: index) }
}

/// The app's media storage as the cloud backup sees it (the app's `ChatMediaStore`).
public protocol HistoryMediaSource: AnyObject, Sendable {
    /// Full-size items stored here.
    func backupCandidates() -> [BackupMediaCandidate]
    /// The item's full-size bytes, or nil when it went. Reads a file: off the main thread.
    func readFull(_ item: BackupMediaCandidate) -> Data?
    /// Keeps a restored item (full size) on this device.
    func storeRestored(chat: String, message: String, index: Int, kind: ChatMedia.Kind, data: Data)
}

// MARK: - Service

/// Chat history backups and transfers (web `HistoryBackend`). Live: the shared core; the fixture
/// demo: `DemoHistory`.
@MainActor
public protocol HistoryService: AnyObject {
    func status() async throws -> HistoryBackupStatus
    /// The backup key; `create` makes one when this device has none. It never leaves the device.
    func backupKey(create: Bool) async throws -> HistoryBackupKey
    /// An encrypted backup file of this device's messages (works offline).
    func backupFile() async throws -> Data
    /// The person saved the last backup file.
    func backupSaved() async throws -> HistoryBackupStatus
    /// A fresh cloud backup; it replaces the old one only once complete. `withMedia` (nil: as
    /// now) includes the photos and files kept on this device, newest first, up to the cap.
    func cloudUpload(withMedia: Bool?) async throws -> HistoryBackupStatus
    /// Cloud backup off; the server deletes it.
    func cloudOff() async throws -> HistoryBackupStatus
    /// Restores with the backup key; the number of messages added.
    func restoreFile(_ file: Data, key: String) async throws -> Int
    func restoreCloud(key: String) async throws -> Int
    /// New devices asking for this device's history.
    func transferRequests() async throws -> [HistoryTransferRequest]
    func approveTransfer(_ id: String) async throws
    func declineTransfer(_ id: String) async throws
    /// On the new device: ask, then look with `transferStatus` (it imports once approved).
    func requestTransfer() async throws -> OwnHistoryTransfer
    func transferStatus() async throws -> OwnHistoryTransfer
    func cancelTransfer() async throws
}

/// The shared core behind `HistoryService` (web real.ts `history`). Acknowledgements and the
/// transfer's completion run in `CoreClient` only after the journal holding the import committed.
@MainActor
public final class LiveHistory: HistoryService {
    public let session: LiveSession
    /// Where photos and files come from and go to (the app's media store).
    public let media: HistoryMediaSource?
    public init(session: LiveSession, media: HistoryMediaSource? = nil) { self.session = session; self.media = media }

    public func status() async throws -> HistoryBackupStatus { HistoryBackupStatus(try await session.call("chat_backup_status")) }

    public func backupKey(create: Bool) async throws -> HistoryBackupKey {
        let result = try await session.call("chat_backup_key", ["create": .bool(create)])
        guard let key = result["key"].text else { throw CoreError("no_backup_key") }
        return HistoryBackupKey(key: key, created: result["created"].bool == true)
    }

    public func backupFile() async throws -> Data { try await session.client.chatBackupFile() }

    public func backupSaved() async throws -> HistoryBackupStatus {
        try await session.call("chat_backup_saved")
        return try await status()
    }

    public func cloudUpload(withMedia: Bool?) async throws -> HistoryBackupStatus {
        let before = try await status()
        if withMedia ?? before.withMedia, let media {
            // Sealed and uploaded one by one by the core; the backup lists them when it publishes.
            let used = before.cloud.map { $0.bytes - $0.mediaBytes } ?? 0
            let picks = HistoryLogic.backupMedia(media.backupCandidates(), cap: before.mediaLimit, used: used)
            for item in picks {
                guard let data = await Task.detached(priority: .utility, operation: { media.readFull(item) }).value else { continue }
                do {
                    try await session.call("chat_backup_media_put", ["chat": .string(item.chat), "message": .string(item.message),
                                                                     "index": .number(Double(item.index))], bytes: data)
                } catch {
                    let text = (error as? CoreError)?.raw ?? String(describing: error)
                    if text.contains("history_quota_exceeded") { break }
                    // Not a kept, untimed message here, or too large: it stays on the devices only.
                }
            }
        }
        if let withMedia {
            try await session.call("chat_backup_upload", ["with_media": .bool(withMedia)])
        } else {
            try await session.call("chat_backup_upload")
        }
        return try await status()
    }

    public func cloudOff() async throws -> HistoryBackupStatus {
        try await session.call("chat_backup_cloud_off")
        return try await status()
    }

    public func restoreFile(_ file: Data, key: String) async throws -> Int {
        let result = try await session.call("chat_backup_restore", ["key": .string(key.trimmingCharacters(in: .whitespacesAndNewlines))], bytes: file)
        if result["restored"].int ?? 0 > 0 { _ = try? await session.refreshChats() }
        return result["restored"].int ?? 0
    }

    public func restoreCloud(key: String) async throws -> Int {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = try await session.call("chat_backup_restore_cloud", ["key": .string(key)])
        if let media {
            // Then the photos and files, each opened with the same key and kept on this device.
            for blob in (try? await session.call("chat_backup_media_list").array) ?? [] {
                guard let item = try? await session.call("chat_backup_media_get", ["blob": blob, "key": .string(key)]),
                      let chat = item["chat"].string, let message = item["message"].string, let index = item["index"].int,
                      let encoded = item["data"].string, let data = Data(base64Encoded: encoded) else { continue }
                let kind = item["kind"].string.flatMap(ChatMedia.Kind.init(rawValue:)) ?? .file
                await Task.detached(priority: .utility) {
                    media.storeRestored(chat: chat, message: message, index: index, kind: kind, data: data)
                }.value
            }
        }
        if result["restored"].int ?? 0 > 0 { _ = try? await session.refreshChats() }
        return result["restored"].int ?? 0
    }

    public func transferRequests() async throws -> [HistoryTransferRequest] {
        (try await session.call("history_transfer_requests").array ?? []).compactMap(HistoryTransferRequest.init)
    }

    public func approveTransfer(_ id: String) async throws { try await session.call("history_transfer_approve", ["id": .string(id)]) }
    public func declineTransfer(_ id: String) async throws { try await session.call("history_transfer_decline", ["id": .string(id)]) }
    public func requestTransfer() async throws -> OwnHistoryTransfer { OwnHistoryTransfer(try await session.call("history_transfer_request")) }

    /// Imports once approved; `CoreClient` commits the import, then completes the transfer.
    public func transferStatus() async throws -> OwnHistoryTransfer {
        let status = OwnHistoryTransfer(try await session.call("history_transfer_import"))
        if case .complete(let count) = status, count > 0 { _ = try? await session.refreshChats() }
        return status
    }

    public func cancelTransfer() async throws { try await session.call("history_transfer_cancel") }
}

// MARK: - Demo

/// Chat history in the fixture demo (web demo-history.ts): backups, restores and transfers that only
/// change this object. The demo "backup file" is a small JSON stand-in naming a checksum of its
/// key (not encryption: nothing real is kept or sent here).
@MainActor
public final class DemoHistory: HistoryService {
    public static let messages = 128
    public static let cloudBytes = 1_840_000
    public static let requestId = "demo-transfer-ipad"
    public static let requestCode = "482 913"
    public static let ownCode = "305 771"

    private var key: String?
    private var exportAt: Date?
    private var localAt: Date?
    private var cloud: HistoryBackupStatus.Cloud?
    private var cloudOn = false
    private var withMedia = false
    private var requests: [HistoryTransferRequest]?
    private var own: OwnHistoryTransfer = .none
    private var polls = 0
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) { self.now = now }

    private var current: HistoryBackupStatus {
        HistoryBackupStatus(cloud: cloud, cloudOn: cloudOn, localAt: localAt, hasKey: key != nil, limit: HistoryLogic.cloudLimit,
                            withMedia: withMedia, mediaLimit: HistoryLogic.mediaLimit)
    }

    private func sample() -> [HistoryTransferRequest] {
        [HistoryTransferRequest(id: Self.requestId, platform: "ipad", code: Self.requestCode, createdAt: now().addingTimeInterval(-120))]
    }

    /// A fresh 256-bit key in the core's shape (43 characters, base64url).
    public static func newKey() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// The demo file's key check (FNV-1a; a stand-in, the real file is sealed by the core).
    static func check(_ key: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }

    public func status() async throws -> HistoryBackupStatus { current }

    public func backupKey(create: Bool) async throws -> HistoryBackupKey {
        if let key { return HistoryBackupKey(key: key, created: false) }
        guard create else { throw CoreError("no_backup_key") }
        let made = Self.newKey()
        key = made
        return HistoryBackupKey(key: made, created: true)
    }

    public func backupFile() async throws -> Data {
        guard let key else { throw CoreError("no_backup_key") }
        let at = now()
        exportAt = at
        let file: JSONValue = ["socialhub_demo_backup": 1, "key": .string(Self.check(key)),
                               "messages": .number(Double(Self.messages)), "created_at": .number((at.timeIntervalSince1970 * 1000).rounded())]
        return Data(file.jsonText.utf8)
    }

    public func backupSaved() async throws -> HistoryBackupStatus {
        guard let exportAt else { throw CoreError("no_backup_file") }
        localAt = exportAt
        return current
    }

    /// The demo's phone has 12 photos and files in the backup (web demo-history.ts).
    public static let mediaCount = 12
    public static let mediaBytes = 184_000_000

    public func cloudUpload(withMedia: Bool?) async throws -> HistoryBackupStatus {
        guard key != nil else { throw CoreError("no_backup_key") }
        self.withMedia = withMedia ?? self.withMedia
        let media = self.withMedia ? Self.mediaBytes : 0
        cloud = HistoryBackupStatus.Cloud(at: now(), bytes: Self.cloudBytes + media,
                                          mediaCount: self.withMedia ? Self.mediaCount : 0, mediaBytes: media)
        cloudOn = true
        return current
    }

    public func cloudOff() async throws -> HistoryBackupStatus {
        cloud = nil
        cloudOn = false
        withMedia = false
        return current
    }

    public func restoreFile(_ file: Data, key typed: String) async throws -> Int {
        guard let text = String(data: file, encoding: .utf8), let json = try? JSONValue.parse(text),
              json["socialhub_demo_backup"].int == 1 else { throw CoreError("invalid_chat_backup") }
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard json["key"].string == Self.check(typed) else { throw CoreError("chat_backup_unlock_failed") }
        if key == nil { key = typed }
        return json["messages"].int ?? 0
    }

    public func restoreCloud(key typed: String) async throws -> Int {
        guard cloud != nil else { throw CoreError("no_cloud_backup") }
        guard typed.trimmingCharacters(in: .whitespacesAndNewlines) == key else { throw CoreError("chat_backup_unlock_failed") }
        return Self.messages
    }

    public func transferRequests() async throws -> [HistoryTransferRequest] {
        if requests == nil { requests = sample() }
        return requests ?? []
    }

    public func approveTransfer(_ id: String) async throws { requests = (requests ?? sample()).filter { $0.id != id } }
    public func declineTransfer(_ id: String) async throws { requests = (requests ?? sample()).filter { $0.id != id } }

    public func requestTransfer() async throws -> OwnHistoryTransfer {
        switch own {
        case .none, .expired, .declined:
            own = .requested(code: Self.ownCode)
            polls = 0
        default: break
        }
        return own
    }

    /// The demo's other device approves on the second look.
    public func transferStatus() async throws -> OwnHistoryTransfer {
        if case .requested = own {
            polls += 1
            if polls >= 2 { own = .complete(messages: Self.messages) }
        }
        return own
    }

    public func cancelTransfer() async throws { own = .none }
}
