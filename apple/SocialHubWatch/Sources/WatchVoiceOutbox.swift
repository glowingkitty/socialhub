// The Watch's voice-message outbox (WatchVoiceOutboxLogic in the kit). A recorded message is kept
// here, sealed with a key that never leaves this watch (AES-GCM, Keychain, this device only), until
// it was sent; the audio is also handed to the paired iPhone for transcription (Apple's recognition
// or Voz there; watchOS has no speech API). Nothing is sent anywhere but the chat itself.
import CryptoKit
import Foundation
import Security
import SocialHubKit
import WatchConnectivity

@MainActor
final class WatchVoiceOutboxStore {
    private struct Stored: Codable {
        var entry: WatchVoiceEntry
        var audio: Data
        var filename: String
        var mime: String
    }

    private(set) var entries: [WatchVoiceEntry] = []

    private static var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("WatchVoiceOutbox", isDirectory: true) }
    private static func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".sealed") }
    private static let keyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.socialhub.app.watch",
        kSecAttrAccount as String: "voice-outbox",
    ]

    init() { load() }

    private static func key(create: Bool) -> SymmetricKey? {
        var query = keyQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let bytes = item as? Data { return SymmetricKey(data: bytes) }
        guard create, status == errSecItemNotFound else { return nil }
        let key = SymmetricKey(size: .bits256)
        var record = keyQuery
        record[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        record[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        return SecItemAdd(record as CFDictionary, nil) == errSecSuccess ? key : nil
    }

    private func read(_ url: URL) -> Stored? {
        guard let data = try? Data(contentsOf: url), let box = try? AES.GCM.SealedBox(combined: data),
              let key = Self.key(create: false), let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: plain)
    }

    private func write(_ stored: Stored) {
        guard let key = Self.key(create: true), let plain = try? JSONEncoder().encode(stored),
              let sealed = try? AES.GCM.seal(plain, using: key).combined else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? sealed.write(to: Self.file(stored.entry.id), options: [.atomic, .completeFileProtectionUnlessOpen])
        DeviceFiles.excludeFromBackup(Self.folder)
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        entries = files.filter { $0.pathExtension == "sealed" }.compactMap { read($0)?.entry }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Keeps the message and, when the iPhone can take it, queues the audio for transcription.
    @discardableResult
    func enqueue(_ upload: ChatFileUpload, chatId: String, now: Date = Date()) -> WatchVoiceEntry {
        var entry = WatchVoiceEntry(id: UUID().uuidString, chatId: chatId, createdAt: now,
                                    duration: upload.duration, waveform: upload.waveform, transcript: upload.transcript)
        entry.handedToPhone = upload.transcript == nil && handOff(upload, id: entry.id)
        write(Stored(entry: entry, audio: upload.data, filename: upload.filename, mime: upload.mime))
        let before = Set(entries.map(\.id))
        entries = WatchVoiceOutboxLogic.adding(entry, to: entries, now: now)
        for id in before.subtracting(entries.map(\.id)) { try? FileManager.default.removeItem(at: Self.file(id)) }
        return entry
    }

    /// The audio goes to the iPhone through the system's queued file transfer (delivered when the
    /// two are in range, even later); the iPhone answers with the text only.
    private func handOff(_ upload: ChatFileUpload, id: String) -> Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        guard session.activationState == .activated, session.isCompanionAppInstalled else { return false }
        let url = URL.temporaryDirectory.appendingPathComponent("voice-handoff-\(id).m4a")
        guard (try? upload.data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])) != nil else { return false }
        session.transferFile(url, metadata: WatchVoiceHandoff.request(id: id))
        return true
    }

    func answer(id: String, text: String?, language: String?) {
        entries = WatchVoiceOutboxLogic.applyingAnswer(to: entries, id: id, text: text, language: language)
        guard let entry = entries.first(where: { $0.id == id }), var stored = read(Self.file(id)) else { return }
        stored.entry = entry
        write(stored)
    }

    func next(now: Date = Date()) -> WatchVoiceEntry? {
        let expired = entries.filter { WatchVoiceOutboxLogic.isExpired($0, now: now) }.map(\.id)
        expired.forEach(remove)
        return WatchVoiceOutboxLogic.next(entries, now: now)
    }

    func nextWake(now: Date = Date()) -> TimeInterval? { WatchVoiceOutboxLogic.nextWake(entries, now: now) }

    func upload(for entry: WatchVoiceEntry) -> ChatFileUpload? {
        guard let stored = read(Self.file(entry.id)) else { return nil }
        return ChatFileUpload(kind: .audio, data: stored.audio, filename: stored.filename, mime: stored.mime,
                              duration: entry.duration, waveform: entry.waveform, transcript: entry.transcript)
    }

    func markAttempt(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].attempts += 1
    }

    func remove(_ id: String) {
        entries.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.file(id))
    }
}
