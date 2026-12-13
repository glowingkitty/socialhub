#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// A notification preview is only a temporary display aid. The authenticated chat history
/// remains the source of messages, read receipts, and message actions.
public struct NotificationPreviewCache {
    private static let limit = 512
    private static let lifetime: TimeInterval = 30 * 60
    private static let capacity = 64
    private let directory: URL
    private let key: SymmetricKey

    public init(directory: URL, notificationKey: Data) {
        self.directory = directory
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: notificationKey),
                                    info: Data("socialhub-notification-preview-cache-v1".utf8),
                                    outputByteCount: 32)
    }

    #if os(iOS)
    public static var sharedDirectory: URL? {
        NotificationAvatarCache.sharedDirectory?.deletingLastPathComponent()
            .appendingPathComponent("NotificationPreviews", isDirectory: true)
    }
    #endif

    private func entry(_ destination: NotificationChatDestination) -> (URL, Data)? {
        guard let messageId = destination.messageId else { return nil }
        let identity = Data("\(destination.chat)/\(messageId)".utf8)
        let filename = HMAC<SHA256>.authenticationCode(for: identity, using: key)
            .map { String(format: "%02x", $0) }.joined()
        return (directory.appendingPathComponent(filename), identity)
    }

    public func write(_ preview: Data, for destination: NotificationChatDestination, now: Date = Date()) throws {
        guard preview.count <= Self.limit, let (file, identity) = entry(destination),
              let data = try AES.GCM.seal(preview, using: key, authenticating: identity).combined else { return }
        var folder = directory
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try folder.setResourceValues(resources)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif

        let entries = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            .compactMap { url -> (URL, Date)? in
                guard url != file, let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
                return (url, date)
            }.sorted { $0.1 > $1.1 }
        for (index, entry) in entries.enumerated() where index >= Self.capacity - 1 || now.timeIntervalSince(entry.1) > Self.lifetime {
            try? files.removeItem(at: entry.0)
        }
    }

    public func read(_ destination: NotificationChatDestination, now: Date = Date()) -> NotificationPreview? {
        guard let (file, identity) = entry(destination),
              let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              now.timeIntervalSince(modified) <= Self.lifetime,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let limit = Self.limit + 28 // AES-GCM nonce and tag
        guard let bytes = try? handle.read(upToCount: limit + 1), bytes.count <= limit,
              let box = try? AES.GCM.SealedBox(combined: bytes),
              let plain = try? AES.GCM.open(box, using: key, authenticating: identity) else { return nil }
        return NotificationPreview(data: plain)
    }

    public func remove(_ destination: NotificationChatDestination) {
        if let (file, _) = entry(destination) { try? FileManager.default.removeItem(at: file) }
    }
}
#endif
