// The unfinished post on this device (live accounts): text, audience, location (and the picked place) and the
// processed media (all variants and keyframes), kept in the app's Application Support folder
// (excluded from backups) so closing the app mid-draft or mid-post loses nothing. The composer
// restores it with "Your post wasn’t finished. It’s still here." and "Discard draft".
//
// Web counterparts: frontend/src/lib/post-draft-store.ts (IndexedDB "socialhub-post-draft")
import Foundation

public struct StoredPostDraft: Codable, Equatable, Sendable {
    public var text: String
    public var audience: String
    /// The post location as it will be sent (nil: none). Drafts saved before the shared place
    /// picker have none and carry `locationChoice` instead.
    public var location: PostLocation?
    /// The place picked in the shared place picker, so editing reopens at it.
    public var place: MeetingPlace?
    /// Older drafts only: the `PostLocationChoice` raw value and the device spot (named again on
    /// restore). Nil in drafts saved since the place picker.
    public var locationChoice: String?
    public var exactSpot: GeoPoint?
    public var media: [PreparedPostMedia]
    public var includeAudio: Bool?
    public var poll: PostPollDefinition?
    /// Items the check flagged in this draft (content hashes only): never sent again.
    public var flagged: [FlaggedMedia]?
    public var savedAt: Date
    /// The stored draft this copy belongs to (docs/specs/posting.md "Drafts") and its revision.
    public var draftId: String?
    public var revision: Int?

    public init(text: String, audience: String, location: PostLocation? = nil, place: MeetingPlace? = nil,
                locationChoice: String? = nil, exactSpot: GeoPoint? = nil, media: [PreparedPostMedia] = [],
                flagged: [FlaggedMedia]? = nil, includeAudio: Bool? = nil, poll: PostPollDefinition? = nil, savedAt: Date = Date()) {
        self.text = text; self.audience = audience; self.location = location; self.place = place
        self.locationChoice = locationChoice; self.exactSpot = exactSpot; self.media = media
        self.flagged = flagged?.isEmpty == true ? nil : flagged; self.includeAudio = includeAudio; self.poll = poll; self.savedAt = savedAt
    }

    /// The location a restored draft carries (web PostComposer restore): a new draft's as saved;
    /// an older draft's from its choice (`needsName`: an exact spot to name again on this device).
    public func restoredLocation(me: Person, grouper: ListGrouper) -> (location: PostLocation?, place: MeetingPlace?, needsName: Bool) {
        guard let choice = locationChoice else { return (location, place, false) }
        let restored = PostLocations.location(PostLocationChoice(rawValue: choice) ?? .none, me: me, exact: exactSpot, grouper: grouper)
        return (restored, nil, restored?.precision == "exact")
    }

    public var isEmpty: Bool { text.isEmpty && media.isEmpty && poll == nil }
}

/// The open draft and the demo's drafts. Outside the temporary folder everything is sealed
/// (AGENTS.md "Private data at rest"; docs/legal/data-inventory.md): `draft.json.sealed` and
/// `drafts.json.sealed` (purpose `post-draft`), media through `PostDraftFiles` (`post-draft-media`).
/// Plaintext files of older builds are sealed and shredded on first read.
public struct PostDraftStore: Sendable, Equatable {
    public static let purpose = "post-draft"
    public let directory: URL
    public let container: String?
    /// Whether the files are sealed (false in the temporary folder: tests, UI tests).
    public let sealed: Bool
    public let files: PostDraftFiles

    /// `sealed: nil`: sealed unless `directory` is in the temporary folder.
    public init(directory: URL, container: String? = nil, sealed: Bool? = nil) {
        self.directory = directory
        self.container = container
        files = PostDraftFiles(directory: directory.appendingPathComponent("media", isDirectory: true), container: container, sealed: sealed)
        self.sealed = files.sealed
    }

    /// Application Support/SocialHub/PostDraft (or the container's folder).
    public static func standard(container: String? = nil) -> PostDraftStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var root = base.appendingPathComponent("SocialHub", isDirectory: true)
        if let container, !container.isEmpty {
            root = root.appendingPathComponent("containers", isDirectory: true).appendingPathComponent(container, isDirectory: true)
        }
        return PostDraftStore(directory: root.appendingPathComponent("PostDraft", isDirectory: true), container: container)
    }

    /// A fresh folder for tests, UI test launches and the fixture demo (never restored).
    public static func temporary() -> PostDraftStore {
        PostDraftStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("SocialHubPostDraft-" + UUID().uuidString, isDirectory: true))
    }

    var manifest: URL { directory.appendingPathComponent("draft.json") }
    /// The demo's several drafts (`LocalPostDrafts`).
    var draftsFile: URL { directory.appendingPathComponent("drafts.json") }

    static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        // Readable after the first unlock: a post can finish uploading while the phone is locked.
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return [.atomic]
        #endif
    }

    /// Reads a draft file (sealed, or once a plaintext one of an older build).
    func readFile(_ url: URL) -> Data? {
        sealed ? PrivateFiles.read(url, purpose: Self.purpose, container: container) : try? Data(contentsOf: url)
    }

    func writeFile(_ data: Data, to url: URL) throws {
        try Self.makeDirectory(directory)
        if sealed {
            try PrivateFiles.write(data, to: url, purpose: Self.purpose, container: container)
        } else {
            try data.write(to: url, options: Self.writeOptions)
        }
    }

    func removeFile(_ url: URL) {
        if sealed { PrivateFiles.remove(url) } else { try? FileManager.default.removeItem(at: url) }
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
        guard let data = readFile(manifest) else { return nil }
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
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try writeFile(encoder.encode(draft), to: manifest)
    }

    /// Removes the saved copy (the media stay).
    public func forget() {
        removeFile(manifest)
    }

    /// Removes these attachments' files (removed, posted or discarded).
    public func remove(_ ids: [String]) {
        for id in ids { files.remove(id) }
    }

    /// At launch: removes media folders that no saved draft refers to (and seals what an older
    /// build kept in plaintext).
    public func pruneOrphans() {
        files.migrate()
        let stored = LocalPostDrafts.entries(self).flatMap { $0.draft.media.map(\.id) }
        files.prune(keeping: Set((load()?.media ?? []).map(\.id) + stored))
    }

    /// Forgets the draft and every prepared file (signed out).
    public func clear() {
        forget()
        removeFile(draftsFile)
        files.clear()
        if sealed { PrivateFiles.sealer.forget(purpose: Self.purpose, container: container) }
    }
}
