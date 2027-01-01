// Chat media kept on this device (docs/specs/media-sync.md): every decrypted size of chat photos,
// videos, voice messages and files, in Application Support under
// `SocialHub/ChatMedia/<chat>/<message>/<index>-<part>` (data protection "complete until first
// user authentication", so the background pass can write after a reboot once unlocked; excluded
// from iCloud backup: the files come back from the user's other devices, never from a backup).
// A small index (`index.json`: size, kind, chat, message date, acknowledged) feeds the
// Settings → Storage & data screen and tells which items are complete. Sign-out and account
// deletion remove the folder with the rest of `SocialHub/` (DeviceWipe).
//
// The bytes themselves are what the core decrypted; nothing here decides what to download (the
// core's `media_policy`, AppModel+MediaSync.swift).
//
// Web counterparts: frontend/src/lib/media-store.ts (IndexedDB, photos only in the browser)
// Chat media kept on this device (docs/specs/media-sync.md; docs/legal/data-inventory.md section 1):
// every decrypted size of chat photos, videos, voice messages and files. Every blob and the index
// are sealed (SecureStore.swift `SealedFolder`, purpose `chat-media`, Keychain
// `dev.socialhub.chat-media[.<container>]`) under Application Support/SocialHub/chat-media/
// (Data Protection "until first user authentication", so the background pass can write after a
// reboot once unlocked; excluded from backups: the files come back from the user's other devices).
// Blob names are hashes of the item key, so not even chat or message ids show on disk. A system API
// that needs a file URL gets a temporary decrypted copy (`temporaryCopy`), removed after use.
// An older build's plaintext folder (SocialHub/ChatMedia/) is sealed in the background on first use
// and then shredded; until then reads fall back to it.
//
// The index (size, kind, chat, message date, acknowledged) feeds the Settings → Storage & data
// screen and tells which items are complete. Sign-out and account deletion call `removeAll()`.
// The bytes themselves are what the core decrypted; nothing here decides what to download (the
// core's `media_policy`, AppModel+MediaSync.swift).
//
// Web counterparts: frontend/src/lib/media-store.ts (IndexedDB, photos only in the browser)
import CryptoKit
import Foundation
import SocialHubKit

final class ChatMediaStore: @unchecked Sendable {
    struct Entry: Codable, Hashable, Sendable {
        var file: MediaSyncLogic.StoredFile
        /// When it was written here.
        var stored: Date
    }

    private struct Index: Codable {
        var version = 1
        var entries: [String: Entry] = [:]
        /// Item keys (`chat/message/index`) this device acknowledged to the server.
        var acked: Set<String> = []
        /// Item keys deleted on this device (Storage & data): never downloaded again by
        /// themselves; "Request from your other device" brings them back.
        var removed: Set<String>? = []
    }

    let folder: SealedFolder
    /// An older build's plaintext root (index.json and `<chat>/<message>/<index>-<part>`), migrated once.
    private let legacyRoot: URL?
    private let lock = NSLock()
    private var index = Index()
    private var loaded = false
    private var saveScheduled = false
    private var legacyIndex: Set<String> = []
    private let saveQueue = DispatchQueue(label: "dev.socialhub.chat-media-store", qos: .utility)

    init(folder: SealedFolder, legacyRoot: URL? = nil) {
        self.folder = folder
        self.legacyRoot = legacyRoot
    }

    /// Live devices: the sealed `chat-media` folder. The fixture demo and UI tests: a fresh
    /// temporary sealed folder.
    static func standard(live: Bool, container: String? = nil) -> ChatMediaStore {
        if live {
            let legacy = container == nil
                ? SecureStore.folder().appendingPathComponent("ChatMedia", isDirectory: true) : nil
            return ChatMediaStore(folder: SealedFolder(purpose: "chat-media", container: container), legacyRoot: legacy)
        }
        let id = UUID().uuidString
        return ChatMediaStore(folder: SealedFolder(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("SocialHubChatMedia-" + id, isDirectory: true),
            service: "dev.socialhub.chat-media-test", tag: "socialhub-chat-media-test"))
    }

    private static func entryKey(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> String {
        "\(MediaSyncLogic.itemKey(chat: chat, message: message, index: index))/\(part.rawValue)"
    }

    private static let indexName = "index"

    /// The sealed blob's name: a hash of the entry key (ids never show on disk).
    private static func blobName(_ entryKey: String) -> String {
        SHA256.hash(data: Data(entryKey.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static func blobName(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> String {
        blobName(entryKey(chat, message, index, part))
    }

    private func legacyURL(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> URL? {
        legacyRoot?.appendingPathComponent(MediaSyncLogic.pathComponent(chat), isDirectory: true)
            .appendingPathComponent(MediaSyncLogic.pathComponent(message), isDirectory: true)
            .appendingPathComponent(MediaSyncLogic.fileName(index: index, part: part))
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = folder.read(Self.indexName), let saved = try? JSONDecoder().decode(Index.self, from: data) {
            index = saved
        }
        guard let legacyRoot, FileManager.default.fileExists(atPath: legacyRoot.path) else { return }
        let legacyIndexURL = legacyRoot.appendingPathComponent("index.json")
        if let data = try? Data(contentsOf: legacyIndexURL), let old = try? JSONDecoder().decode(Index.self, from: data) {
            for (key, entry) in old.entries where index.entries[key] == nil {
                index.entries[key] = entry
                legacyIndex.insert(key)
            }
            index.acked.formUnion(old.acked)
            if let removed = old.removed { index.removed = (index.removed ?? []).union(removed) }
        }
        scheduleSave()
        let pending = legacyIndex.compactMap { key in index.entries[key].map { (key, $0.file) } }
        saveQueue.async { [weak self] in self?.migrateLegacy(pending) }
    }

    /// Seals every plaintext file of an older build, then shreds the old folder.
    private func migrateLegacy(_ pending: [(String, MediaSyncLogic.StoredFile)]) {
        for (key, file) in pending {
            // Removed meanwhile (removeAll, removeChat): nothing to seal.
            guard lock.withLock({ legacyIndex.contains(key) && index.entries[key] != nil }) else { continue }
            guard let part = ChatMediaLogic.Part(rawValue: file.part),
                  let url = legacyURL(file.chat, file.message, file.index, part) else { continue }
            if !folder.exists(Self.blobName(key)), let data = try? Data(contentsOf: url) {
                try? folder.write(data, name: Self.blobName(key))
            }
            SecureStore.shred(url)
            _ = lock.withLock { legacyIndex.remove(key) }
        }
        if let legacyRoot { SecureStore.shred(legacyRoot) }
    }

    /// Writes the index soon (one write for a burst of changes), off the caller's thread.
    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        saveQueue.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.saveNow() }
    }

    @discardableResult
    private func saveNow() -> Bool {
        let snapshot: Index = lock.withLock {
            saveScheduled = false
            return index
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        return (try? folder.write(data, name: Self.indexName)) != nil
    }

    /// Writes the index now. An item is confirmed to the server only after this: the server may
    /// delete its copy on the confirmation, so a crash must not lose the record of the file.
    func saveDurably() async -> Bool {
        await withCheckedContinuation { done in
            saveQueue.async { [self] in done.resume(returning: saveNow()) }
        }
    }

    /// One part's bytes exactly (sealed, or an older build's plaintext file not yet migrated).
    func data(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> Data? {
        let name = Self.blobName(chat, message, index, part)
        if let data = folder.read(name) { return data }
        if let url = legacyURL(chat, message, index, part), let data = try? Data(contentsOf: url) { return data }
        // The background migration may have just moved it.
        return folder.read(name)
    }

    /// A decrypted temporary copy for an API that needs a file URL (removed by the caller, and by
    /// `SealedFolder.purgeTemporary()` at launch and sign-out).
    func temporaryCopy(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part, fileExtension: String) throws -> URL {
        let name = Self.blobName(chat, message, index, part)
        if folder.exists(name) { return try folder.temporaryCopy(name, fileExtension: fileExtension) }
        guard let data = self.data(chat, message, index, part) else { throw CoreError("secure_store_missing") }
        try SecureStore.prepare(SealedFolder.temporaryFolder)
        let out = SealedFolder.temporaryFolder.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
        try PrivateTemporaryFiles.write(data, to: out)
        return out
    }

    func has(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> Bool {
        lock.withLock {
            loadIfNeeded()
            return self.index.entries[Self.entryKey(chat, message, index, part)] != nil
        }
    }

    /// The stored sizes of one item.
    func parts(_ chat: String, _ message: String, _ index: Int) -> Set<ChatMediaLogic.Part> {
        lock.withLock {
            loadIfNeeded()
            let prefix = MediaSyncLogic.itemKey(chat: chat, message: message, index: index) + "/"
            return Set(self.index.entries.keys.filter { $0.hasPrefix(prefix) }
                .compactMap { ChatMediaLogic.Part(rawValue: String($0.dropFirst(prefix.count))) })
        }
    }

    /// One size from this device (with the fallbacks of `MediaSyncLogic.readOrder`); nil when it
    /// isn't stored. Reads the file: call it off the main thread.
    func read(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part, kind: ChatMedia.Kind) -> Data? {
        let stored = parts(chat, message, index)
        for candidate in MediaSyncLogic.readOrder(kind, part) where stored.contains(candidate) {
            if let data = self.data(chat, message, index, candidate) { return data }
            // The file went (deleted outside the app): forget it.
            forget(chat, message, index, candidate)
        }
        return nil
    }

    /// Every size this item needs before it is acknowledged is here.
    func isComplete(_ chat: String, _ message: String, _ index: Int, kind: ChatMedia.Kind, thumbnail: Bool = false) -> Bool {
        let stored = parts(chat, message, index)
        return MediaSyncLogic.neededParts(kind, thumbnail: thumbnail).allSatisfy(stored.contains)
    }

    func isAcked(_ key: String) -> Bool { lock.withLock { loadIfNeeded(); return index.acked.contains(key) } }

    func markAcked(_ key: String) {
        lock.withLock {
            loadIfNeeded()
            index.acked.insert(key)
            scheduleSave()
        }
    }

    func isRemoved(_ key: String) -> Bool { lock.withLock { loadIfNeeded(); return index.removed?.contains(key) == true } }

    func unremove(_ key: String) {
        lock.withLock {
            loadIfNeeded()
            guard index.removed?.contains(key) == true else { return }
            index.removed?.remove(key)
            scheduleSave()
        }
    }

    /// Item keys with every needed size stored (the transfer's `have`).
    func completeKeys() -> Set<String> {
        let files = allFiles()
        var parts: [String: (kind: ChatMedia.Kind, parts: Set<String>)] = [:]
        for file in files {
            parts[file.itemKey, default: (file.kind, [])].parts.insert(file.part)
        }
        return Set(parts.filter { _, value in
            MediaSyncLogic.neededParts(value.kind).allSatisfy { value.parts.contains($0.rawValue) }
        }.keys)
    }

    /// Every stored size with when it was written here (the media cap, MediaCacheCap).
    func allEntries() -> [(file: MediaSyncLogic.StoredFile, stored: Date)] {
        lock.withLock {
            loadIfNeeded()
            return index.entries.values.map { ($0.file, $0.stored) }
        }
    }

    func allFiles() -> [MediaSyncLogic.StoredFile] {
        lock.withLock {
            loadIfNeeded()
            return index.entries.values.map(\.file)
        }
    }

    // MARK: Writing

    /// Stores one size (atomically) and records it in the index. Writes a file: call it off the
    /// main thread.
    func write(_ data: Data, chat: String, message: String, index: Int, part: ChatMediaLogic.Part,
               kind: ChatMedia.Kind, at: Date) throws {
        try folder.write(data, name: Self.blobName(chat, message, index, part))
        record(chat, message, index, part, size: data.count, kind: kind, at: at)
    }

    /// Seals a prepared file and removes the plaintext source.
    func move(_ file: URL, chat: String, message: String, index: Int, part: ChatMediaLogic.Part,
              kind: ChatMedia.Kind, at: Date) throws {
        let data = try Data(contentsOf: file)
        try write(data, chat: chat, message: message, index: index, part: part, kind: kind, at: at)
        try? FileManager.default.removeItem(at: file)
    }

    private func record(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part,
                        size: Int, kind: ChatMedia.Kind, at: Date) {
        lock.withLock {
            loadIfNeeded()
            let file = MediaSyncLogic.StoredFile(chat: chat, message: message, index: index, part: part.rawValue,
                                                 size: size, kind: kind, at: at)
            self.index.entries[Self.entryKey(chat, message, index, part)] = Entry(file: file, stored: Date())
            scheduleSave()
        }
    }

    private func forget(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) {
        lock.withLock {
            loadIfNeeded()
            self.index.entries[Self.entryKey(chat, message, index, part)] = nil
            self.index.acked.remove(MediaSyncLogic.itemKey(chat: chat, message: message, index: index))
            scheduleSave()
        }
    }

    // MARK: Deleting (this device only)

    /// One file (every size of the item). The message stays; it shows "Not available on this
    /// device" with the request button.
    func remove(_ chat: String, _ message: String, _ index: Int) {
        let key = MediaSyncLogic.itemKey(chat: chat, message: message, index: index)
        let removed: [ChatMediaLogic.Part] = lock.withLock {
            loadIfNeeded()
            let prefix = key + "/"
            let keys = self.index.entries.keys.filter { $0.hasPrefix(prefix) }
            for entry in keys { self.index.entries[entry] = nil }
            if self.index.removed == nil { self.index.removed = [] }
            self.index.removed?.insert(key)
            // Acknowledged stays: the server may already have deleted its copy; nothing to redo.
            scheduleSave()
            return keys.compactMap { ChatMediaLogic.Part(rawValue: String($0.dropFirst(prefix.count))) }
        }
        for part in removed { folder.remove(Self.blobName(chat, message, index, part)) }
    }

    /// Every file of one chat.
    func removeChat(_ chat: String) {
        let gone: [String] = lock.withLock {
            loadIfNeeded()
            let prefix = chat + "/"
            if self.index.removed == nil { self.index.removed = [] }
            var gone: [String] = []
            for key in self.index.entries.keys where self.index.entries[key]?.file.chat == chat || key.hasPrefix(prefix) {
                if let file = self.index.entries[key]?.file { self.index.removed?.insert(file.itemKey) }
                self.index.entries[key] = nil
                gone.append(key)
            }
            scheduleSave()
            return gone
        }
        for key in gone { folder.remove(Self.blobName(key)) }
        if let legacyRoot { SecureStore.shred(legacyRoot.appendingPathComponent(MediaSyncLogic.pathComponent(chat), isDirectory: true)) }
    }

    /// Everything (sign-out, account deletion): the sealed folder, its key and any old plaintext.
    func removeAll() {
        lock.withLock {
            index = Index()
            loaded = true
            legacyIndex = []
        }
        folder.clear()
        if let legacyRoot { SecureStore.shred(legacyRoot) }
    }
}

extension ChatMediaStore: HistoryMediaSource {
    /// Full-size items kept here; the cloud backup adds them newest first.
    func backupCandidates() -> [BackupMediaCandidate] {
        allFiles().filter { $0.part == ChatMediaLogic.Part.full.rawValue }.map {
            BackupMediaCandidate(chat: $0.chat, message: $0.message, index: $0.index, size: $0.size, kind: $0.kind, at: $0.at)
        }
    }

    func readFull(_ item: BackupMediaCandidate) -> Data? {
        read(item.chat, item.message, item.index, .full, kind: item.kind)
    }

    /// A restored photo or file: kept as its full size; the previews follow from it when shown.
    func storeRestored(chat: String, message: String, index: Int, kind: ChatMedia.Kind, data: Data) {
        try? write(data, chat: chat, message: message, index: index, part: .full, kind: kind, at: Date())
    }
}
