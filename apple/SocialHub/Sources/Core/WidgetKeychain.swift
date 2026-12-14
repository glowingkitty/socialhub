// The widgets' record (docs/specs/widgets.md "Storage"): the widget key (32 random bytes) in the
// shared Keychain group `$(AppIdentifierPrefix)dev.socialhub.shared`, after first unlock, this device
// only (no backups, no iCloud Keychain), and the sealed record in the App Group container that the
// app, the widget extension and (iOS) the Notification Service Extension share (Info.plist key
// SocialHubWidgetAppGroup). Made by the app at its first widget refresh; deleted with the record at
// sign-out, account deletion and "Remove this device's data".
//
// Web counterpart: none (widgets are native-only).
import Foundation
import Security
import SocialHubKit

enum WidgetKeychain {
    static let service = "dev.socialhub.widget-key"
    static let account = "widgets"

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

    /// The app only: the key, made the first time.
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

enum WidgetContainer {
    static var appGroup: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SocialHubWidgetAppGroup") as? String,
              !group.isEmpty, !group.hasPrefix("$("), !group.hasPrefix(".") else { return nil }
        return group
    }

    static var directory: URL? {
        guard let group = appGroup,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return container.appendingPathComponent("Widgets", isDirectory: true)
    }

    /// The store, nil without an App Group or a key (`creatingKey`: the app makes one).
    static func store(creatingKey: Bool = false) -> WidgetStore? {
        guard let directory, let key = creatingKey ? WidgetKeychain.ensure() : WidgetKeychain.load() else { return nil }
        return WidgetStore(directory: directory, widgetKey: key)
    }
}
