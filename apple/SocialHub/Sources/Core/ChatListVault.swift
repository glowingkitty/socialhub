// The sealed chat list on this device (docs/specs/chat-list.md; kit ChatListCache.swift; web
// frontend/src/lib/backend/chat-list-cache.ts). One file, AES-GCM (CryptoKit) under a random 256-bit
// key that only this device's Keychain holds (after first unlock, this device only: never in
// backups or iCloud Keychain). The file itself has Data Protection "complete until first user
// authentication" and is excluded from backups. Nothing new leaves the device: the list holds only
// what the app already decrypted here. Sign-out, account deletion and another account clear it.
import CryptoKit
import Foundation
import Security
import SocialHubKit

struct SealedChatListVault: ChatListVault {
    static let account = "key"

    let file: URL
    /// The Keychain item of this record's key (one key per record).
    var service = "dev.socialhub.chatlist"
    /// Bound to every sealed record (a file from anything else never opens).
    var context = Data("socialhub-chat-list:1".utf8)

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SocialHub", isDirectory: true)
    }

    static func standard() -> SealedChatListVault {
        SealedChatListVault(file: folder.appendingPathComponent("chat-list.sealed"))
    }

    /// The offline feed (newest posts, events and spaces; kit FeedCache.swift, docs/specs/offline.md):
    /// the same sealing under its own key.
    static func feed() -> SealedChatListVault {
        SealedChatListVault(file: folder.appendingPathComponent("feed.sealed"), service: "dev.socialhub.feed",
                            context: Data("socialhub-feed:1".utf8))
    }

    /// What People has shown this device (impressions, visit count, the one-time filter tip;
    /// kit PeopleDiscovery.swift): the same sealing under its own key. Never leaves the device.
    static func discovery() -> SealedChatListVault {
        SealedChatListVault(file: folder.appendingPathComponent("people-discovery.sealed"),
                            service: "dev.socialhub.people-discovery",
                            context: Data("socialhub-discovery:1".utf8))
    }

    static func ownProfilePhoto() -> SealedChatListVault {
        SealedChatListVault(file: folder.appendingPathComponent("own-profile-photo.sealed"),
                            service: "dev.socialhub.own-profile-photo",
                            context: Data("socialhub-own-profile-photo:1".utf8))
    }

    private func query(dataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account,
        ]
        #if os(macOS)
        if dataProtection { query[kSecUseDataProtectionKeychain as String] = true }
        #endif
        return query
    }
    private static var variants: [Bool] {
        #if os(macOS)
        [true, false]
        #else
        [true]
        #endif
    }

    private func key(create: Bool) -> SymmetricKey? {
        for dataProtection in Self.variants {
            var request = query(dataProtection: dataProtection)
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            if SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data, bytes.count == 32 {
                return SymmetricKey(data: bytes)
            }
        }
        guard create else { return nil }
        let key = SymmetricKey(size: .bits256)
        for dataProtection in Self.variants {
            var item = query(dataProtection: dataProtection)
            SecItemDelete(item as CFDictionary)
            item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(item as CFDictionary, nil)
            if status == errSecSuccess { return key }
            if status != errSecMissingEntitlement { break }
        }
        return nil
    }

    func load() -> Data? {
        guard let sealed = try? Data(contentsOf: file) else { return nil }
        guard let key = key(create: false), let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: context) else {
            // Tampered, or the key is gone (a restored backup): never shown, and removed.
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return plain
    }

    func save(_ plain: Data) throws {
        guard let key = key(create: true) else { throw CoreError("keychain_write_failed") }
        let sealed = try AES.GCM.seal(plain, using: key, authenticating: context)
        guard let combined = sealed.combined else { throw CoreError("chat_list_seal_failed") }
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try combined.write(to: file, options: options)
        DeviceFiles.excludeFromBackup(directory)
    }

    func clear() {
        try? FileManager.default.removeItem(at: file)
        for dataProtection in Self.variants { SecItemDelete(query(dataProtection: dataProtection) as CFDictionary) }
    }
}
