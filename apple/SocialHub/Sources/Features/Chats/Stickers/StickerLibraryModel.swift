// The private sticker library on this device (docs/specs/stickers.md): own and imported packs
// from the store (the shared core for live accounts, files on this device for the fixture demo),
// the recently used list (UserDefaults, up to 24) and decrypted artwork cached for this launch.
// Guests (no account) have only the built-in packs.
//
// Web counterparts: frontend/src/lib/sticker-library.ts (state, refreshStickerLibrary, edit
// helpers, rememberSticker, stickerUrl), frontend/src/lib/backend/stickers-real.ts
import Foundation
import Observation
import SocialHubKit

@MainActor
@Observable
final class StickerLibraryModel {
    private(set) var packs: [OwnPack] = []
    private(set) var loaded = false
    private(set) var error: String?
    private(set) var recent: [String]

    @ObservationIgnored let store: StickerStore
    /// Received own-pack stickers decrypt from their message through the live core.
    @ObservationIgnored private let live: LiveSession?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var memoryRecent: [String] = []
    @ObservationIgnored private var cache: [String: Data] = [:]

    init(store: StickerStore, defaults: UserDefaults?, live: LiveSession? = nil) {
        self.store = store
        self.live = live
        self.defaults = defaults
        self.recent = defaults.map(RecentStickers.load) ?? []
    }

    /// The store for this build: the core for a live session, files on this device otherwise.
    static func make(live: LiveSession?, guestActive: @escaping @MainActor () -> Bool,
                     arguments: [String] = ProcessInfo.processInfo.arguments) -> StickerLibraryModel {
        let testing = arguments.contains("-SHUITest")
        if let live { return StickerLibraryModel(store: LiveStickerStore(session: live), defaults: testing ? nil : .standard, live: live) }
        let base = testing ? FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubStickers-" + UUID().uuidString)
            : (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory).appendingPathComponent("SocialHubStickers", isDirectory: true)
        return StickerLibraryModel(store: LocalStickerStore(directory: base, canEdit: { !guestActive() }), defaults: testing ? nil : .standard)
    }

    var canEdit: Bool { store.canEdit }

    /// Loads (or reloads, for example after another device changed the library) the own packs.
    func refresh() async {
        do {
            packs = store.canEdit ? try await store.load() : []
            loaded = true
            error = nil
        } catch {
            loaded = true
            self.error = Stickers.errorText(error)
        }
    }

    func pack(_ id: String?) -> OwnPack? { packs.first { $0.id == id } }

    // MARK: Recently used (per device)

    func remember(_ picked: PickedSticker) {
        recent = RecentStickers.remember(picked, in: recent)
        if let defaults { RecentStickers.save(recent, to: defaults) }
    }

    func recentPicks(builtin: [StickerPack]) -> [PickedSticker] {
        RecentStickers.resolve(recent, builtin: builtin, own: packs)
    }

    // MARK: Artwork

    /// A part's bytes, decrypted once per launch.
    func data(_ id: String, part: StickerPart) async throws -> Data {
        let key = "\(id)\u{0}\(part.rawValue)" // i18n-ignore: cache key
        if let hit = cache[key] { return hit }
        let bytes = try await store.bytes(id, part: part)
        cache[key] = bytes
        return bytes
    }

    func source(_ sticker: OwnSticker) -> StickerSource {
        StickerSource(id: "own:\(sticker.id):\(sticker.hasStill):\(sticker.hasAnim)", format: sticker.format,
                      hasStill: sticker.hasStill, hasAnim: sticker.hasAnim) { [weak self] part in
            guard let self else { throw StickerError("sticker_part_missing") }
            return try await self.data(sticker.id, part: part)
        }
    }

    /// A sticker in a chat message (web `messageStickerSource`): demo messages draw from the
    /// library, received live ones decrypt the message's own attachments (`chat_sticker`).
    func messageSource(chatId: String, messageId: String, _ own: OwnMessageSticker) -> StickerSource {
        if let libraryId = own.libraryId {
            return source(OwnSticker(id: libraryId, packId: "", emoji: own.emoji, format: own.format,
                                     hasStill: own.still, hasAnim: own.anim))
        }
        return StickerSource(id: "msg:\(chatId):\(messageId)", format: own.format, hasStill: own.still, hasAnim: own.anim) { [weak self] part in
            guard let self else { throw StickerError("sticker_part_missing") }
            let key = "msg\u{0}\(chatId)\u{0}\(messageId)\u{0}\(part.rawValue)" // i18n-ignore: cache key
            if let hit = self.cache[key] { return hit }
            guard let live = self.live else { throw StickerError("sticker_part_missing") }
            let bytes = try await live.chatSticker(chatId, message: messageId, part: part)
            self.cache[key] = bytes
            return bytes
        }
    }

    // MARK: Editing

    private func edit<T>(_ body: (StickerStore) async throws -> T) async throws -> T {
        guard store.canEdit else { throw StickerError("account_required") }
        let result = try await body(store)
        await refresh()
        return result
    }

    func createPack(_ title: String) async throws -> OwnPack { try await edit { try await $0.createPack(title, source: nil) } }
    func rename(_ id: String, _ title: String) async throws { try await edit { try await $0.updatePack(id, title: title, order: nil, share: nil) } }
    func setShare(_ id: String, _ share: Bool) async throws { try await edit { try await $0.updatePack(id, title: nil, order: nil, share: share) } }
    func reorder(_ ids: [String]) async throws { try await edit { try await $0.reorder(ids) } }
    func deletePack(_ id: String) async throws { try await edit { try await $0.deletePack(id) } }
    func removeSticker(_ id: String) async throws { try await edit { try await $0.removeSticker(id) } }
    func setEmoji(_ id: String, _ emoji: String) async throws { try await edit { try await $0.updateSticker(id, emoji: emoji) } }

    /// Adds images from this device to an own pack, one at a time, listing failures per file.
    func addImages(_ packId: String, _ items: [(label: String, data: @MainActor () async throws -> Data)],
                   onProgress: @MainActor (StickerProgress) -> Void) async throws -> StickerProgress {
        guard let pack = pack(packId) else { throw StickerError("sticker_pack_not_found") }
        let prepared = items.map { item in
            (label: item.label, prepare: { @MainActor () async throws -> PreparedSticker in
                let bytes = try await item.data()
                return try await Task.detached(priority: .userInitiated) { try StickerImaging.prepareOwn(bytes) }.value
            })
        }
        let progress = try await StickerImport.addImages(to: pack, in: store, items: prepared, onProgress: onProgress)
        await refresh()
        return progress
    }

    /// A Telegram pack, ready to import (the server's Bot API helper).
    func lookUp(_ link: String) async throws -> TelegramSet {
        guard store.canEdit else { throw StickerError("account_required") }
        return try await store.telegramSet(link)
    }

    /// Imports a looked-up pack into a new own pack; failed items are listed, the rest kept.
    func importTelegram(_ set: TelegramSet, cancelled: @MainActor () -> Bool,
                        onProgress: @MainActor (StickerProgress) -> Void) async throws -> (pack: OwnPack, progress: StickerProgress) {
        let result = try await StickerImport.telegram(set, into: store, cancelled: cancelled,
                                                  checkTgs: { StickerImaging.lottieJSON(fromTgs: $0) != nil }, onProgress: onProgress)
        await refresh()
        return (pack(result.pack.id) ?? result.pack, result.progress)
    }
}
