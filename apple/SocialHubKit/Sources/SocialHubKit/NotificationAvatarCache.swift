#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// One bounded, authenticated thumbnail per sender. The app writes already-opened thumbnails;
/// the notification extension reads them without opening the account database or using the network.
public struct NotificationAvatarCache {
    public static let maxImageBytes = 64 * 1024
    private static let overhead = 12 + 16 // GCM nonce and tag

    private let directory: URL
    private let key: SymmetricKey

    public init(directory: URL, notificationKey: Data) {
        self.directory = directory
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: notificationKey),
                                    info: Data("socialhub-notification-avatar-v1".utf8),
                                    outputByteCount: 32)
    }

    #if os(iOS)
    public static var sharedDirectory: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SocialHubNotificationAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return container.appendingPathComponent("NotificationAvatars", isDirectory: true)
    }
    #endif

    private func entry(_ sender: UUID) -> (URL, Data) {
        let identity = Data(sender.uuidString.utf8)
        let filename = HMAC<SHA256>.authenticationCode(for: identity, using: key)
            .map { String(format: "%02x", $0) }.joined()
        return (directory.appendingPathComponent(filename), identity)
    }

    public func write(_ image: Data?, sender: UUID) throws {
        let (file, identity) = entry(sender)
        guard let image, !image.isEmpty, image.count <= Self.maxImageBytes else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        let sealed = try AES.GCM.seal(image, using: key, authenticating: identity)
        guard let bytes = sealed.combined else { return }
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try folder.setResourceValues(resources)
        #if os(iOS)
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try bytes.write(to: file, options: .atomic)
        #endif
    }

    public func read(sender: UUID) -> Data? {
        let (file, identity) = entry(sender)
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        // A fixed-size read also bounds work if a file is malformed or replaced.
        let limit = Self.maxImageBytes + Self.overhead
        guard let bytes = try? handle.read(upToCount: limit + 1), bytes.count <= limit,
              let box = try? AES.GCM.SealedBox(combined: bytes) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: identity)
    }
}
#endif
