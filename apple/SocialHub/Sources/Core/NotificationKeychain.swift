// This device's notification key (docs/specs/push-notifications.md "Notification keys"): an X25519
// private key used only to open the previews other devices seal to this one. It never leaves the
// device: Keychain, after first unlock, this device only (no backups, no iCloud Keychain), in the
// access group `$(AppIdentifierPrefix)dev.socialhub.shared` that the app and its Notification
// Service Extension share (the Info.plist key SocialHubKeychainGroup names it). Made after
// sign-in, deleted on sign-out and account deletion. Used by the app (AlertPushes, CallKit) and
// by SocialHubNotifications/NotificationService.swift.
//
// The same access group carries the app's UI language (docs/i18n.md): the extension can't read the
// app's UserDefaults, so the app stores the language here at start and whenever it changes, and the
// extension words its fallback texts in it (`L10n.override`).
//
// Web counterpart: the non-extractable WebCrypto key in IndexedDB `socialhub-notify` (the service
// worker opens the previews with it)
import Foundation
import Security
import SocialHubKit

enum NotificationKeychain {
    static let service = "dev.socialhub.notification-key"
    static let account = "x25519"

    /// The shared access group, or nil in builds without a team (the item then stays app-only and
    /// the extension shows the generic texts).
    static var accessGroup: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SocialHubKeychainGroup") as? String,
              !group.isEmpty, !group.hasPrefix("$("), !group.hasPrefix(".") else { return nil }
        return group
    }

    private static func query(group: String?, service: String = NotificationKeychain.service, account: String = NotificationKeychain.account) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        #if os(macOS)
        // Access groups need the data protection keychain on the Mac.
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    /// The raw private key (32 bytes), if this device has one.
    static func load() -> Data? {
        var request = query(group: accessGroup)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data, bytes.count == 32 else {
            return nil
        }
        return bytes
    }

    @discardableResult
    static func save(_ raw: Data) -> Bool {
        var item = query(group: accessGroup)
        SecItemDelete(item as CFDictionary)
        item[kSecValueData as String] = raw
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        SecItemDelete(query(group: accessGroup) as CFDictionary)
        if accessGroup != nil { SecItemDelete(query(group: nil) as CFDictionary) }
    }

    // MARK: UI language (not secret; shared with the Notification Service Extension)

    static let languageService = "dev.socialhub.ui-language"

    /// The app: stores its UI language (`de`, `en`, …) for the extension, when it changed.
    static func saveLanguage(_ code: String) {
        guard loadLanguage() != code else { return }
        var item = query(group: accessGroup, service: languageService, account: "language")
        SecItemDelete(item as CFDictionary)
        item[kSecValueData as String] = Data(code.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        _ = SecItemAdd(item as CFDictionary, nil)
    }

    /// The extension: the app's UI language, nil before the app stored one (then the system's).
    static func loadLanguage() -> String? {
        var request = query(group: accessGroup, service: languageService, account: "language")
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data,
              let code = String(data: bytes, encoding: .utf8), !code.isEmpty, code.count <= 16 else { return nil }
        return code
    }

    // MARK: Lockdown (docs/specs/lockdown.md LD-11; shared with the Notification Service Extension)

    static let quietService = "dev.socialhub.notification-style"

    /// While on, every notification says only "New message". A neutral item, this device only.
    static func setQuiet(_ on: Bool) {
        let item = query(group: accessGroup, service: quietService, account: "generic")
        SecItemDelete(item as CFDictionary)
        guard on else { return }
        var add = item
        add[kSecValueData as String] = Data([1])
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        _ = SecItemAdd(add as CFDictionary, nil)
    }

    static func quiet() -> Bool {
        var request = query(group: accessGroup, service: quietService, account: "generic")
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        return SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess
    }

    /// This device's public key (b64url), making the key pair the first time.
    static func publicKey() -> String? {
        if let raw = load(), let key = NotificationSeal.publicKey(of: raw) { return WebAuthnJSON.base64URL(key) }
        let fresh = NotificationSeal.newKey()
        guard save(fresh.privateKey) else { return nil }
        return WebAuthnJSON.base64URL(fresh.publicKey)
    }

    /// Opens a sealed preview with this device's key (nil without a key or when it doesn't open).
    static func open(_ sealed: String) -> Data? {
        guard let raw = load() else { return nil }
        return try? NotificationSeal.open(sealed, privateKey: raw)
    }

    /// The text for a push: the opened preview's, else the generic one (nil: keep what came).
    static func text(for payload: NotificationPayload) -> NotificationText? {
        if quiet() { return QuietNotifications.generic }
        return NotificationTexts.resolve(payload, open: open)
    }
}
