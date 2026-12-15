// The share key and the hand-over folder shared by the app and its Share Extension
// (docs/specs/share-extension.md "Apple: hand-over and encryption"). The key is 32 random bytes in
// the shared Keychain group `dev.socialhub.shared` (after first unlock, this device only), made
// while signed in and deleted on sign-out; it seals the extension's manifests and the chat list it
// shows (`ShareInbox`). The folder is `ShareInbox/` in the App Group named by the Info.plist key
// SocialHubShareAppGroup (iOS: the registered notifications group; macOS: team-prefixed).
// Builds without a group (simulator UI tests) fall back to the app's own Application Support.
//
// Web counterpart: the `socialhub-share` cache of the service worker (frontend/static/reminder-sw.js).
import Foundation
import Security
import SocialHubKit
#if os(iOS)
import BackgroundTasks
#endif

enum ShareKeychain {
    static let service = "dev.socialhub.share-key"
    static let account = "share-inbox"

    private static func query() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group = NotificationKeychain.accessGroup { query[kSecAttrAccessGroup as String] = group }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    static func load() -> Data? {
        var request = query()
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let bytes = item as? Data, bytes.count == 32 else { return nil }
        return bytes
    }

    /// The app, while signed in: the key, made the first time.
    static func ensure() -> Data? {
        if let key = load() { return key }
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard status == errSecSuccess else { return nil }
        var item = query()
        SecItemDelete(item as CFDictionary)
        item[kSecValueData as String] = bytes
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? bytes : nil
    }

    static func delete() {
        SecItemDelete(query() as CFDictionary)
    }
}

enum ShareContainer {
    static let deliveryIdentifier = "dev.socialhub.app.share-delivery"

    /// The system may launch the app in the background. The sealed request also survives
    /// until the next regular launch or an explicit retry.
    static func requestDelivery() {
        #if os(iOS)
        let request = BGProcessingTaskRequest(identifier: deliveryIdentifier)
        request.requiresNetworkConnectivity = true
        try? BGTaskScheduler.shared.submit(request)
        #elseif os(macOS)
        DistributedNotificationCenter.default().post(name: Notification.Name(deliveryIdentifier), object: nil)
        #endif
    }

    /// The App Group, or nil when the build has none.
    static var appGroup: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SocialHubShareAppGroup") as? String,
              !group.isEmpty, !group.hasPrefix("$("), !group.hasPrefix(".") else { return nil }
        return group
    }

    static var directory: URL? {
        if let group = appGroup,
           let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return container.appendingPathComponent("ShareInbox", isDirectory: true)
        }
        // No group (unsigned simulator builds): only the app's own in-app sheet uses it.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return URL.applicationSupportDirectory.appendingPathComponent("ShareInbox", isDirectory: true)
    }

    /// The inbox with this device's share key; nil without a key or a folder.
    static func inbox(creatingKey: Bool = false) -> ShareInbox? {
        guard let directory, let key = creatingKey ? ShareKeychain.ensure() : ShareKeychain.load() else { return nil }
        return ShareInbox(directory: directory, shareKey: key)
    }
}
