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

    let root: URL
    private let lock = NSLock()
    private var index = Index()
    private var loaded = false
    private var saveScheduled = false
    private let saveQueue = DispatchQueue(label: "dev.socialhub.chat-media-store", qos: .utility)

    init(root: URL) { self.root = root }

    /// Live devices: Application Support/SocialHub/ChatMedia. The fixture demo and UI tests: a
    /// fresh temporary folder.
    static func standard(live: Bool) -> ChatMediaStore {
        if live, let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return ChatMediaStore(root: support.appendingPathComponent("SocialHub", isDirectory: true)
                .appendingPathComponent("ChatMedia", isDirectory: true))
        }
        return ChatMediaStore(root: FileManager.default.temporaryDirectory
            .appendingPathComponent("SocialHubChatMedia-" + UUID().uuidString, isDirectory: true))
    }

    // MARK: Paths

    private static func entryKey(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> String {
        "\(MediaSyncLogic.itemKey(chat: chat, message: message, index: index))/\(part.rawValue)"
    }

    private func folder(_ chat: String, _ message: String? = nil) -> URL {
        let chatFolder = root.appendingPathComponent(MediaSyncLogic.pathComponent(chat), isDirectory: true)
        guard let message else { return chatFolder }
        return chatFolder.appendingPathComponent(MediaSyncLogic.pathComponent(message), isDirectory: true)
    }

    func url(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> URL {
        folder(chat, message).appendingPathComponent(MediaSyncLogic.fileName(index: index, part: part))
    }

    private var indexURL: URL { root.appendingPathComponent("index.json") }

    // MARK: Index

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: indexURL), let saved = try? JSONDecoder().decode(Index.self, from: data) {
            index = saved
        }
    }

    /// Writes the index soon (one write for a burst of changes), off the caller's thread.
    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        saveQueue.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.saveNow() }
    }

    private func saveNow() {
        let snapshot: Index = lock.withLock {
            saveScheduled = false
            return index
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? prepareRoot()
        try? Self.write(data, to: indexURL)
    }

    /// The root folder once: data protection and no iCloud backup.
    private func prepareRoot() throws {
        let manager = FileManager.default
        if !manager.fileExists(atPath: root.path) {
            try manager.createDirectory(at: root, withIntermediateDirectories: true)
            #if os(iOS)
            try? manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: root.path)
            #endif
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try? folder.setResourceValues(values)
    }

    private static func write(_ data: Data, to url: URL) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    // MARK: Reading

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
            if let data = try? Data(contentsOf: url(chat, message, index, candidate)) { return data }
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
        try prepareRoot()
        let target = url(chat, message, index, part)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.write(data, to: target)
        record(chat, message, index, part, size: data.count, kind: kind, at: at)
    }

    /// Moves a file this device prepared (the sender's own sizes) into the store.
    func move(_ file: URL, chat: String, message: String, index: Int, part: ChatMediaLogic.Part,
              kind: ChatMedia.Kind, at: Date) throws {
        try prepareRoot()
        let target = url(chat, message, index, part)
        let manager = FileManager.default
        try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? manager.removeItem(at: target)
        do {
            try manager.moveItem(at: file, to: target)
        } catch {
            try manager.copyItem(at: file, to: target)
        }
        #if os(iOS)
        try? manager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
        #endif
        let size = (try? manager.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.intValue ?? 0
        record(chat, message, index, part, size: size, kind: kind, at: at)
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
        for part in removed { try? FileManager.default.removeItem(at: url(chat, message, index, part)) }
    }

    /// Every file of one chat.
    func removeChat(_ chat: String) {
        lock.withLock {
            loadIfNeeded()
            let prefix = chat + "/"
            if self.index.removed == nil { self.index.removed = [] }
            for key in self.index.entries.keys where self.index.entries[key]?.file.chat == chat || key.hasPrefix(prefix) {
                if let file = self.index.entries[key]?.file { self.index.removed?.insert(file.itemKey) }
                self.index.entries[key] = nil
            }
            scheduleSave()
        }
        try? FileManager.default.removeItem(at: folder(chat))
    }

    /// Everything (sign-out wipes the parent folder; this is for tests and the demo reset).
    func removeAll() {
        lock.withLock {
            index = Index()
            loaded = true
            scheduleSave()
        }
        try? FileManager.default.removeItem(at: root)
    }
}

// MARK: - Cloud backup media (docs/specs/chat-history.md "Backups")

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
