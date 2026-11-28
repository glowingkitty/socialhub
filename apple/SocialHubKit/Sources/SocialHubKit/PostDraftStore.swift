// The unfinished post on this device (live accounts): text, audience, location choice and the
// processed media (all variants and keyframes), kept in the app's Application Support folder
// (excluded from backups) so closing the app mid-draft or mid-post loses nothing. The composer
// restores it with "Your post wasn’t finished. It’s still here." and "Discard draft".
//
// Web counterparts: frontend/src/lib/post-draft-store.ts (IndexedDB "socialhub-post-draft")
import Foundation

public struct StoredPostDraft: Codable, Equatable, Sendable {
    public var text: String
    public var audience: String
    /// `PostLocationChoice` raw value.
    public var locationChoice: String
    public var exactSpot: GeoPoint?
    public var media: [PreparedPostMedia]
    public var savedAt: Date

    public init(text: String, audience: String, locationChoice: String = PostLocationChoice.none.rawValue,
                exactSpot: GeoPoint? = nil, media: [PreparedPostMedia] = [], savedAt: Date = Date()) {
        self.text = text; self.audience = audience; self.locationChoice = locationChoice
        self.exactSpot = exactSpot; self.media = media; self.savedAt = savedAt
    }

    public var isEmpty: Bool { text.isEmpty && media.isEmpty }
}

public struct PostDraftStore: Sendable, Equatable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    /// Application Support/SocialHub/PostDraft.
    public static func standard() -> PostDraftStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return PostDraftStore(directory: base.appendingPathComponent("SocialHub", isDirectory: true)
            .appendingPathComponent("PostDraft", isDirectory: true))
    }

    /// A fresh folder for tests, UI test launches and the fixture demo (never restored).
    public static func temporary() -> PostDraftStore {
        PostDraftStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("SocialHubPostDraft-" + UUID().uuidString, isDirectory: true))
    }

    public var files: PostDraftFiles { PostDraftFiles(directory: directory.appendingPathComponent("media", isDirectory: true)) }
    var manifest: URL { directory.appendingPathComponent("draft.json") }

    static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        // Readable after the first unlock: a post can finish uploading while the phone is locked.
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return [.atomic]
        #endif
    }

    static func makeDirectory(_ url: URL) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var copy = url
        try? copy.setResourceValues(values)
        #endif
    }

    /// The saved draft, without attachments whose files are gone; nil when there is none.
    public func load() -> StoredPostDraft? {
        guard let data = try? Data(contentsOf: manifest) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var draft = try? decoder.decode(StoredPostDraft.self, from: data) else { return nil }
        let files = self.files
        draft.media = draft.media.filter { files.complete($0) }
        return draft.isEmpty ? nil : draft
    }

    /// Saves the draft; an empty one only removes the saved copy. Media files are never removed
    /// here: two composers (Posts and the own profile) share this folder, so each one removes
    /// only its own attachments (`remove`).
    public func save(_ draft: StoredPostDraft) throws {
        if draft.isEmpty {
            forget()
            return
        }
        try Self.makeDirectory(directory)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(draft).write(to: manifest, options: Self.writeOptions)
    }

    /// Removes the saved copy (the media stay).
    public func forget() {
        try? FileManager.default.removeItem(at: manifest)
    }

    /// Removes these attachments' files (removed, posted or discarded).
    public func remove(_ ids: [String]) {
        for id in ids { files.remove(id) }
    }

    /// At launch: removes media folders that no saved draft refers to.
    public func pruneOrphans() {
        files.prune(keeping: Set((load()?.media ?? []).map(\.id)))
    }

    /// Forgets the draft and every prepared file (signed out).
    public func clear() {
        forget()
        try? FileManager.default.removeItem(at: files.directory)
    }
}
