// Where the live core keeps this device: the encrypted journal record in a protected file and
// the master key in the Keychain. The journal is already encrypted by the core under the master
// key; the key itself never leaves the Keychain (this device only, after first unlock), so a
// backup or another device cannot open the journal.
//
// Web counterparts: frontend/src/lib/backend/core.worker.ts (IndexedDB journal, master key
// wrapped by a non-extractable WebCrypto key)
import Foundation
import Security
import SocialHubKit

/// `Application Support/SocialHub/core-journal.json`: atomic writes, complete-until-first-auth
/// file protection on iOS, excluded from backups.
struct FileJournalStore: JournalStore {
    let url: URL

    init(directory: URL) {
        url = directory.appendingPathComponent("core-journal.json")
    }

    static func standard() -> FileJournalStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return FileJournalStore(directory: base.appendingPathComponent("SocialHub", isDirectory: true))
    }

    func load() throws -> JSONValue? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    func save(_ record: JSONValue) throws {
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try Data(record.jsonText.utf8).write(to: url, options: options)
        var file = url
        try? file.setResourceValues(values)
    }

    func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}

/// The base64 master key as a generic password: service "dev.socialhub.core", this device only,
/// readable after the first unlock (background polls), the data protection keychain on macOS.
struct KeychainMasterKeyStore: MasterKeyStore {
    static let service = "dev.socialhub.core"
    static let account = "master"

    private func query(dataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
        ]
        #if os(macOS)
        if dataProtection { query[kSecUseDataProtectionKeychain as String] = true }
        #endif
        return query
    }

    /// macOS builds without a signing team cannot use the data protection keychain
    /// (errSecMissingEntitlement); they fall back to the login keychain.
    private var variants: [Bool] {
        #if os(macOS)
        [true, false]
        #else
        [true]
        #endif
    }

    func load() -> String? {
        for dataProtection in variants {
            var request = query(dataProtection: dataProtection)
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            if SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
               let data = item as? Data, let master = String(data: data, encoding: .utf8) {
                return master
            }
        }
        return nil
    }

    func save(_ master: String) throws {
        var last: OSStatus = errSecSuccess
        for dataProtection in variants {
            let base = query(dataProtection: dataProtection)
            SecItemDelete(base as CFDictionary)
            var item = base
            item[kSecValueData as String] = Data(master.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            last = SecItemAdd(item as CFDictionary, nil)
            if last == errSecSuccess { return }
            if last != errSecMissingEntitlement { break }
        }
        throw CoreError("keychain_write_failed: \(last)")
    }

    func clear() throws {
        for dataProtection in variants { SecItemDelete(query(dataProtection: dataProtection) as CFDictionary) }
    }
}
