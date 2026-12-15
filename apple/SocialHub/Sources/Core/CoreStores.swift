// i18n-ignore-file: storage formats, SQL statements and internal error codes.
// Where the live core keeps this device: the encrypted journal record in a protected file and
// the master key in the Keychain. The journal is already encrypted by the core under the master
// key; the key itself never leaves the Keychain (this device only, after first unlock), so a
// backup or another device cannot open the journal.
//
// Web counterparts: frontend/src/lib/backend/core.worker.ts (IndexedDB journal, master key
// wrapped by a non-extractable WebCrypto key)
import Foundation
import Darwin
import Security
import SQLite3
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

    // The existing journal path remains the atomic commit point. Older JSON journals are
    // read in place. On the first v3 commit the file becomes a SQLite database containing
    // only ciphertext. Each fetch opens the current immutable generation read-only.
    private func indexed() throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try file.read(upToCount: 16) == Data("SQLite format 3\0".utf8)
    }

    private func read(_ sql: String, slot: Int = 0) throws -> [JSONValue] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            throw CoreError("journal_read_failed")
        }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw CoreError("journal_read_failed") }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_bind_parameter_count(stmt) > 0 {
            guard sqlite3_bind_int64(stmt, 1, Int64(slot)) == SQLITE_OK else { throw CoreError("journal_read_failed") }
        }
        var rows: [JSONValue] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW:
                guard let blob = sqlite3_column_blob(stmt, 0) else { throw CoreError("journal_read_failed") }
                rows.append(try JSONDecoder().decode(JSONValue.self, from: Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 0)))))
            default: throw CoreError("journal_read_failed")
            }
        }
    }

    func loadChatHeader() throws -> JSONValue? {
        guard try indexed() else { return try loadJSON() }
        guard let header = try read("SELECT payload FROM journal WHERE slot = -1").first else {
            throw CoreError("missing_journal_header")
        }
        return header
    }

    func loadChatPage(slot: Int) throws -> JSONValue? {
        guard slot >= 0 else { throw CoreError("invalid_journal_slot") }
        return try read("SELECT payload FROM journal WHERE slot = ?", slot: slot).first
    }

    private func loadJSON() throws -> JSONValue? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
    }

    func load() throws -> JSONValue? {
        guard try indexed() else { return try loadJSON() }
        // One SELECT pins the header and all slots to the same SQLite snapshot, even if a
        // later commit atomically replaces the file during a full writer restore.
        var rows = try read("SELECT payload FROM journal ORDER BY slot")
        guard !rows.isEmpty, var header = rows.removeFirst().object else { throw CoreError("missing_journal_header") }
        header.removeValue(forKey: "detached_pages")
        header["pages"] = .array(rows)
        return .object(header)
    }

    private func writeDatabase(_ file: URL, header: JSONValue, pages: [JSONValue]) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(db)
            throw CoreError("journal_write_failed")
        }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, "BEGIN IMMEDIATE; CREATE TABLE journal(slot INTEGER PRIMARY KEY, payload BLOB NOT NULL)", nil, nil, nil) == SQLITE_OK else {
            throw CoreError("journal_write_failed")
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO journal VALUES (?, ?)", -1, &stmt, nil) == SQLITE_OK else {
            throw CoreError("journal_write_failed")
        }
        defer { sqlite3_finalize(stmt) }
        func insert(_ slot: Int, _ value: JSONValue) throws {
            let bytes = try JSONEncoder().encode(value)
            let written = bytes.withUnsafeBytes { buffer in
                guard sqlite3_bind_int64(stmt, 1, Int64(slot)) == SQLITE_OK,
                      sqlite3_bind_blob64(stmt, 2, buffer.baseAddress, UInt64(buffer.count), nil) == SQLITE_OK else { return false }
                let done = sqlite3_step(stmt) == SQLITE_DONE
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                return done
            }
            guard written else { throw CoreError("journal_write_failed") }
        }
        try insert(-1, header)
        for (slot, page) in pages.enumerated() { try insert(slot, page) }
        guard sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else { throw CoreError("journal_write_failed") }
    }

    func save(_ record: JSONValue) throws {
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        if record["v"].int == 3, var header = record.object, let pages = header.removeValue(forKey: "pages")?.array {
            let temporary = directory.appendingPathComponent("journal-\(UUID().uuidString).tmp")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try Data().write(to: temporary, options: options)
            header["detached_pages"] = true
            try writeDatabase(temporary, header: .object(header), pages: pages)
            // POSIX rename atomically replaces both the legacy format and previous databases.
            guard rename(temporary.path, url.path) == 0 else { throw CoreError("journal_replace_failed") }
        } else {
            try Data(record.jsonText.utf8).write(to: url, options: options)
        }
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
