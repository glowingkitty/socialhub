// The one way the Apple apps keep private data at rest (AGENTS.md "Private data at rest";
// docs/legal/data-inventory.md section 1; web twin frontend/src/lib/secure-store.ts).
//
// Everything private that the app keeps outside the core's sealed device journal goes through
// here: one sealed file (`SealedFile`) or a folder of sealed blobs (`SealedFolder`). Each is
// AES-GCM (CryptoKit) under a random 256-bit key that only this device's Keychain holds
// (`AfterFirstUnlockThisDeviceOnly`, never synchronized: not in backups or iCloud Keychain; the
// data protection keychain on macOS). Files have Data Protection on iOS/watchOS, their folders
// are excluded from backups, and on macOS (no per-file Data Protection) the sealing itself is the
// protection, so nothing private is ever written in the clear. `scripts/check-private-storage.mjs`
// fails on new direct file or UserDefaults writes outside this file and the listed exceptions.
//
// Containers (multi-account): `container == nil` keeps today's single-account paths and Keychain
// services, so existing installs are container #1. Another container is a random local id
// (never the account id): files under `SocialHub/containers/<id>/`, Keychain service
// `dev.socialhub.<purpose>.<id>`. `SecureStore.clear(container:)` removes both.
import CryptoKit
import Foundation
import Security
import SocialHubKit

enum SecureStore {
    /// Application Support/SocialHub (legacy container) or …/SocialHub/containers/<id>.
    static func folder(container: String? = nil) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let root = base.appendingPathComponent("SocialHub", isDirectory: true)
        guard let container, !container.isEmpty else { return root }
        precondition(container.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }, "secure_store_container")
        return root.appendingPathComponent("containers", isDirectory: true).appendingPathComponent(container, isDirectory: true)
    }

    static func service(_ purpose: String, container: String?) -> String {
        guard let container, !container.isEmpty else { return "dev.socialhub.\(purpose)" }
        return "dev.socialhub.\(purpose).\(container)"
    }

    /// Write options for a sealed file: Data Protection where the platform has it.
    static var writeOptions: Data.WritingOptions {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        return options
    }

    /// Creates the folder, excluded from backups.
    static func prepare(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        DeviceFiles.excludeFromBackup(directory)
    }

    /// Removes a container's folder and every Keychain key of its stores (an account removed from
    /// this device). The legacy container is cleared by sign-out (`AppModel.wipeLocalData`).
    static func clear(container: String) {
        guard !container.isEmpty else { return }
        try? FileManager.default.removeItem(at: folder(container: container))
        let suffix = ".\(container)"
        for dataProtection in KeychainKey.variants {
            var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecReturnAttributes as String: true,
                                        kSecMatchLimit as String: kSecMatchLimitAll]
            KeychainKey.apply(dataProtection, to: &query)
            var items: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
                  let rows = items as? [[String: Any]] else { continue }
            for row in rows {
                guard let service = row[kSecAttrService as String] as? String,
                      service.hasPrefix("dev.socialhub."), service.hasSuffix(suffix) else { continue }
                var delete: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
                KeychainKey.apply(dataProtection, to: &delete)
                SecItemDelete(delete as CFDictionary)
            }
        }
    }

    /// Securely removes a plaintext file left by an older build: overwrites its bytes with random
    /// data first (best effort; flash storage may keep old blocks, which Data Protection or the
    /// FileVault volume key covers), then deletes it.
    static func shred(_ url: URL) {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        if isDirectory.boolValue {
            for child in (try? manager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] { shred(child) }
        } else if let handle = try? FileHandle(forWritingTo: url) {
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toOffset: 0)
            var left = size
            while left > 0 {
                let chunk = Int(min(left, 1 << 20))
                handle.write(Data((0..<chunk).map { _ in UInt8.random(in: 0...255) }))
                left -= UInt64(chunk)
            }
            try? handle.synchronize()
            try? handle.close()
        }
        try? manager.removeItem(at: url)
    }
}

/// One random 256-bit key in this device's Keychain (after first unlock, this device only).
struct KeychainKey {
    static let account = "key"
    let service: String

    static var variants: [Bool] {
        #if os(macOS)
        [true, false]
        #else
        [true]
        #endif
    }
    static func apply(_ dataProtection: Bool, to query: inout [String: Any]) {
        #if os(macOS)
        if dataProtection { query[kSecUseDataProtectionKeychain as String] = true }
        #endif
    }
    private func query(dataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account,
        ]
        Self.apply(dataProtection, to: &query)
        return query
    }

    func get(create: Bool) -> SymmetricKey? {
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
            item[kSecAttrSynchronizable as String] = false
            let status = SecItemAdd(item as CFDictionary, nil)
            if status == errSecSuccess { return key }
            if status != errSecMissingEntitlement { break }
        }
        return nil
    }

    func delete() {
        for dataProtection in Self.variants { SecItemDelete(query(dataProtection: dataProtection) as CFDictionary) }
    }
}

/// One sealed file (the chat list, the offline feed, the own profile photo, the app state).
struct SealedFile {
    let file: URL
    let key: KeychainKey
    /// Bound to every sealed record (a file from anything else never opens).
    let context: Data

    init(file: URL, service: String, context: Data) {
        self.file = file
        key = KeychainKey(service: service)
        self.context = context
    }

    /// `<folder(container)>/<name>`, Keychain service `dev.socialhub.<purpose>[.<container>]`.
    init(purpose: String, name: String, container: String? = nil) {
        self.init(file: SecureStore.folder(container: container).appendingPathComponent(name),
                  service: SecureStore.service(purpose, container: container),
                  context: Data("socialhub-\(purpose):1".utf8))
    }

    func load() -> Data? {
        guard let sealed = try? Data(contentsOf: file) else { return nil }
        guard let key = key.get(create: false), let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: context) else {
            // Tampered, or the key is gone (a restored backup): never shown, and removed.
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return plain
    }

    func save(_ plain: Data) throws {
        guard let key = key.get(create: true) else { throw CoreError("keychain_write_failed") }
        let sealed = try AES.GCM.seal(plain, using: key, authenticating: context)
        guard let combined = sealed.combined else { throw CoreError("secure_store_seal_failed") }
        try SecureStore.prepare(file.deletingLastPathComponent())
        try combined.write(to: file, options: SecureStore.writeOptions)
    }

    func clear() {
        try? FileManager.default.removeItem(at: file)
        key.delete()
    }
}

/// A folder of sealed blobs under one Keychain key: post media, decrypted feed media, voice
/// drafts, contact photos. Names are ids the caller chooses (never personal data).
struct SealedFolder {
    let directory: URL
    let key: KeychainKey
    /// Bound into every blob's authenticated data.
    let tag: String

    init(directory: URL, service: String, tag: String) {
        self.directory = directory
        key = KeychainKey(service: service)
        self.tag = tag
    }

    /// `<folder(container)>/<purpose>/`, Keychain service `dev.socialhub.<purpose>[.<container>]`.
    init(purpose: String, container: String? = nil) {
        self.init(directory: SecureStore.folder(container: container).appendingPathComponent(purpose, isDirectory: true),
                  service: SecureStore.service(purpose, container: container), tag: "socialhub-\(purpose)")
    }

    private func context(_ name: String) -> Data { Data("\(tag):\(name)".utf8) }
    func url(_ name: String) -> URL { directory.appendingPathComponent(name + ".sealed") }

    func write(_ plain: Data, name: String) throws {
        guard let key = key.get(create: true) else { throw CoreError("keychain_write_failed") }
        guard let combined = try AES.GCM.seal(plain, using: key, authenticating: context(name)).combined else {
            throw CoreError("secure_store_seal_failed")
        }
        try SecureStore.prepare(directory)
        try combined.write(to: url(name), options: SecureStore.writeOptions)
    }

    func read(_ name: String) -> Data? {
        guard let sealed = try? Data(contentsOf: url(name)) else { return nil }
        guard let key = key.get(create: false), let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key, authenticating: context(name)) else {
            try? FileManager.default.removeItem(at: url(name))
            return nil
        }
        return plain
    }

    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }

    func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".sealed") }.map { String($0.dropLast(".sealed".count)) }
    }

    func remove(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }

    func clear() {
        try? FileManager.default.removeItem(at: directory)
        key.delete()
    }

    /// Decrypts a blob to a temporary file only for the system APIs that need a file URL
    /// (AVPlayer, Quick Look, the share sheet). The file has complete file protection, is excluded
    /// from backups and is removed by `purgeTemporary()` at launch, on sign-out and when done.
    func temporaryCopy(_ name: String, fileExtension: String) throws -> URL {
        guard let plain = read(name) else { throw CoreError("secure_store_missing") }
        let folder = Self.temporaryFolder
        try SecureStore.prepare(folder)
        let out = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtection)
        #endif
        try plain.write(to: out, options: options)
        return out
    }

    static var temporaryFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("socialhub-open", isDirectory: true)
    }

    /// Removes every temporary decrypted copy (launch, sign-out, background).
    static func purgeTemporary() {
        try? FileManager.default.removeItem(at: temporaryFolder)
    }
}
