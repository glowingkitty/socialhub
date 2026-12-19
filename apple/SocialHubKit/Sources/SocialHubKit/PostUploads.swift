// Composer attachments: the processed files on this device and their background upload through
// the core (signed in only).
//
// As soon as an attachment is prepared, its files are handed to the core one attachment at a
// time: `media_begin` (the full photo or the video) → `{handle, chunks}`, `media_preview` (thumb),
// `media_feed` (feed size), `media_poster` (a video's full poster) and `media_keyframe` (video
// stills, at most 8), then `media_upload_part {handle, first, count}` → `{done, total, complete}`
// until the encrypted object is complete. Each call resumes where the server left off, so a
// failed upload continues from its last chunk when the post is sent. Removing an attachment or
// abandoning the draft discards its handle (`media_discard`).
//
// AI check (docs/specs/posting.md "AI labels"): only once Post is pressed with Everyone as the
// audience (`ready(publicDraft: true)`; owner, 19 Dec 2026), never while drafting, so a draft
// switched to Met or close friends before posting has sent nothing (`media_ai_check {handle}` →
// `{ai: true|false}`, or `{ai: null}` when it could not run). One check per item, cached; a Met or
// close-friends draft drops an earlier result; removing the item drops it too; a failure or a
// check slower than 30 s shows nothing (the server checks again). Chat media are never checked.
//
// Web counterparts: frontend/src/lib/backend/post-uploads.ts, frontend/src/lib/demo-post-media.ts
// (PreparedPostMedia)
import Foundation
import Observation

/// One attachment as prepared on this device. Its files live in a `PostDraftFiles` folder
/// (Codable, so an unfinished draft can be restored after the app was closed).
public struct PostDocument: Codable, Hashable, Sendable {
    public var filename: String
    public var size: Int
    public var mime: String
    public var pages: Int?

    public init(filename: String, size: Int, mime: String, pages: Int? = nil) {
        self.filename = filename
        self.size = size
        self.mime = mime
        self.pages = pages
    }

    public static var publicError: String { L10n.Composer.publicDocumentTypes }

    public var allowsPublic: Bool {
        ["pdf", "docx", "xlsx", "pptx", "csv", "tsv", "txt", "md", "markdown"].contains((filename as NSString).pathExtension.lowercased())
    }
}

public enum AiProvenance: String, Codable, Hashable, Sendable {
    case c2pa, iptc
}

public struct PreparedPostMedia: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case image, video, audio }

    public var id: String
    public var kind: Kind
    /// Photos: the full variant (2560 px, JPEG). Videos: the processed MP4.
    public var fileExtension: String
    /// Size of the full photo, or the video's display size.
    public var width: Int
    public var height: Int
    public var duration: Double?
    public var audioTranscript: PostAudioTranscript?
    public var drawing: DrawingVectors?
    public var fromCamera: Bool?
    public var aiProvenance: AiProvenance?
    public var document: PostDocument? = nil
    /// Videos: the poster frame at full size.
    public var hasPoster: Bool
    /// Videos: still frames (JPEG) for the public check.
    public var keyframes: Int
    /// Bytes of the full file (the chunk estimate before `media_begin` answers).
    public var fileBytes: Int

    public init(id: String = UUID().uuidString, kind: Kind, fileExtension: String, width: Int, height: Int,
                duration: Double? = nil, hasPoster: Bool = false, keyframes: Int = 0, fileBytes: Int = 0) {
        self.id = id; self.kind = kind; self.fileExtension = fileExtension; self.width = width; self.height = height
        self.duration = duration; self.hasPoster = hasPoster; self.keyframes = keyframes; self.fileBytes = fileBytes
    }

    public var isVideo: Bool { kind == .video }
    public var isAudio: Bool { kind == .audio }
    /// Chunks before the core counted them.
    public var estimatedChunks: Int { max(1, Int((Double(fileBytes) / Double(PostMediaLimits.chunkBytes)).rounded(.up))) }
}

/// One file of a prepared attachment.
public enum PreparedPart: Hashable, Sendable {
    case full, thumb, feed, poster, document
    case keyframe(Int)
}

/// The folder of prepared attachments: `<directory>/<id>/full.<ext>`, `thumb.jpg`, `feed.jpg`,
/// `poster.jpg`, `key-<n>.jpg`. Outside the temporary folder each file is sealed
/// (`<file>.sealed`, purpose `post-draft-media`; PrivateWorkingFiles.swift): views, players and
/// exports get a protected working copy in the temporary folder, removed with the attachment.
public struct PostDraftFiles: Sendable, Equatable {
    public static let purpose = "post-draft-media"
    public let directory: URL
    let store: PrivateWorkingFiles

    /// `sealed: nil`: sealed unless `directory` is in the temporary folder.
    public init(directory: URL, container: String? = nil, sealed: Bool? = nil) {
        self.directory = directory
        store = PrivateWorkingFiles(directory: directory, purpose: Self.purpose, container: container, sealed: sealed)
    }

    public var sealed: Bool { store.sealed }

    public func folder(_ id: String) -> URL { store.workDirectory.appendingPathComponent(id, isDirectory: true) }

    static func relative(_ media: PreparedPostMedia, _ part: PreparedPart) -> String {
        let name: String = switch part {
        case .full: "full." + media.fileExtension
        case .thumb: "thumb.jpg"
        case .feed: "feed.jpg"
        case .poster: "poster.jpg"
        case .document: "document"
        case .keyframe(let index): "key-" + String(index) + ".jpg"
        }
        return media.id + "/" + name
    }

    /// A file URL for the part (a protected working copy, decrypted when needed).
    public func url(_ media: PreparedPostMedia, _ part: PreparedPart) -> URL {
        store.url(Self.relative(media, part))
    }

    /// Where an export writes the part itself; `commit` seals it when the file is complete.
    public func writableURL(_ media: PreparedPostMedia, _ part: PreparedPart) throws -> URL {
        try store.writableURL(Self.relative(media, part))
    }

    public func commit(_ media: PreparedPostMedia, _ part: PreparedPart) throws {
        try store.commit(Self.relative(media, part))
    }

    /// Creates the attachment's folders (excluded from backups, readable after the first unlock
    /// so a background upload can continue while the device is locked).
    @discardableResult
    public func prepareFolder(_ id: String) throws -> URL {
        try PostDraftStore.makeDirectory(directory)
        if store.sealed { try PostDraftStore.makeDirectory(directory.appendingPathComponent(id, isDirectory: true)) }
        let folder = folder(id)
        try PostDraftStore.makeDirectory(store.workDirectory)
        try PostDraftStore.makeDirectory(folder)
        return folder
    }

    public func write(_ data: Data, _ media: PreparedPostMedia, _ part: PreparedPart) throws {
        try prepareFolder(media.id)
        try store.write(data, Self.relative(media, part))
    }

    public func data(_ media: PreparedPostMedia, _ part: PreparedPart) throws -> Data {
        try store.data(Self.relative(media, part))
    }

    public func exists(_ media: PreparedPostMedia, _ part: PreparedPart) -> Bool {
        store.exists(Self.relative(media, part))
    }

    /// Every file `media` needs is on disk (a restored draft drops attachments that lost files).
    public func complete(_ media: PreparedPostMedia) -> Bool {
        var parts: [PreparedPart] = media.isAudio ? [.full] : [.full, .thumb, .feed]
        if media.hasPoster { parts.append(.poster) }
        if media.document != nil { parts.append(.document) }
        parts += (0..<media.keyframes).map(PreparedPart.keyframe)
        return parts.allSatisfy { exists(media, $0) }
    }

    public func remove(_ id: String) {
        store.remove(id)
    }

    /// Removes attachment folders that aren't in `ids` (abandoned preparations).
    public func prune(keeping ids: Set<String>) {
        for name in store.names() where !ids.contains(name) { remove(name) }
    }

    /// Everything, with the key (signed out).
    public func clear() { store.clear() }

    /// Seals attachments an older build kept in plaintext (launch).
    public func migrate() { store.migrateAll() }
}

/// The upload-time AI check of one item (web `MediaAiCheck`); a failure shows nothing.
public enum MediaAiCheck: Equatable, Sendable {
    case checking
    case done(ai: Bool)
    case failed

    /// The tile shows the AI label.
    public var labelled: Bool { self == .done(ai: true) }
}

/// The core as the upload queue uses it (LiveSession passes `CoreClient.call`).
public typealias PostCoreCall = @Sendable (_ op: String, _ args: JSONValue, _ bytes: Data?) async throws -> JSONValue

/// Background uploads of composer attachments, one attachment at a time.
@MainActor
@Observable
public final class PostUploadQueue {
    /// Chunks sent per `media_upload_part` call (1 MiB each): small enough for smooth progress.
    public static let chunksPerCall = 2
    /// An upload-time AI check that takes longer shows nothing (posting checks again).
    public static let aiCheckTimeout: TimeInterval = 30

    @ObservationIgnored public var files: PostDraftFiles
    @ObservationIgnored private let core: PostCoreCall
    /// A chat's media (docs/specs/chat-media.md): members only, expiring with chat media, no keyframes.
    @ObservationIgnored public let chat: String?
    /// Uploads start only while this is true (signed in).
    @ObservationIgnored public var canUpload: @MainActor () -> Bool
    @ObservationIgnored private var entries: [String: Entry] = [:]
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var listeners: [UUID: @MainActor () -> Void] = [:]
    /// Per attachment id (observed by the composer's tiles).
    public private(set) var states: [String: MediaUploadState] = [:]
    /// Upload-time AI checks per attachment id (public drafts only).
    public private(set) var aiChecks: [String: MediaAiCheck] = [:]
    /// Seconds before a running AI check counts as failed (tests shorten it).
    @ObservationIgnored public var aiTimeout: TimeInterval = PostUploadQueue.aiCheckTimeout

    @MainActor
    private final class Entry {
        let item: PreparedPostMedia
        var state: MediaUploadState
        var handle: String?
        /// Variants already attached to `handle`.
        var attached = false
        var marked = false
        var wantsMarker = false
        var cancelled = false
        var run: Task<Void, Never>?
        /// Upload-time AI check; `aiRun` invalidates a check that was cleared meanwhile.
        var ai: MediaAiCheck?
        var aiRun = 0
        var aiTimer: Task<Void, Never>?
        init(item: PreparedPostMedia, state: MediaUploadState) { self.item = item; self.state = state }
    }

    public init(files: PostDraftFiles, core: @escaping PostCoreCall, canUpload: @escaping @MainActor () -> Bool = { true },
                chat: String? = nil) {
        self.files = files
        self.core = core
        self.chat = chat
        self.canUpload = canUpload
    }

    public func state(_ id: String) -> MediaUploadState? { states[id] }

    /// An upload is waiting or running (the app keeps a background task while this is true).
    public var busy: Bool { states.values.contains { $0.sending } }

    /// Called after every state change (`ready` reports progress through it).
    public func subscribe(_ listener: @escaping @MainActor () -> Void) -> UUID {
        let id = UUID()
        listeners[id] = listener
        return id
    }

    public func unsubscribe(_ id: UUID) { listeners[id] = nil }

    private func set(_ entry: Entry, _ state: MediaUploadState) {
        entry.state = state
        if entries[entry.item.id] === entry { states[entry.item.id] = state }
        for listener in listeners.values { listener() }
    }

    private func emit() {
        states = entries.mapValues(\.state)
        aiChecks = entries.compactMapValues(\.ai)
        for listener in listeners.values { listener() }
    }

    private func drop(_ entry: Entry, localOnly: Bool = false) {
        guard let handle = entry.handle else { return }
        entry.handle = nil
        let core = self.core
        Task { _ = try? await core(localOnly ? "media_forget" : "media_discard", ["handle": .string(handle)], nil) }
    }

    private func read(_ item: PreparedPostMedia, _ part: PreparedPart) async throws -> Data {
        let files = files
        return try await Task.detached { try files.data(item, part) }.value
    }

    private func upload(_ entry: Entry) async {
        if entry.cancelled { return }
        let item = entry.item
        set(entry, MediaUploadState(phase: .uploading, done: entry.state.done, total: entry.state.total))
        do {
            if entry.handle == nil {
                var options: JSONValue = [:]
                if let chat { options["chat"] = .string(chat) }
                else {
                    if entry.wantsMarker { options["ai"] = .bool(true) }
                    if let source = item.aiProvenance { options["ai_provenance"] = .string(source.rawValue) }
                }
                let begun = try await core(item.isAudio ? "post_audio_begin" : "media_begin", options, try await read(item, .full))
                entry.marked = entry.wantsMarker
                guard let handle = begun["handle"].text else { throw CoreError("invalid_media_handle") }
                entry.handle = handle
                entry.attached = false
                let chunks = begun["chunks"].int ?? 0
                let total = chunks > 0 ? chunks : item.estimatedChunks
                // The same file is in one of this account's drafts already (docs/specs/posting.md
                // "Drafts"): its stored object and variants are used again, nothing is uploaded.
                if begun["reused"].bool == true {
                    entry.attached = true
                    set(entry, MediaUploadState(phase: .uploaded, done: total, total: total))
                    return
                }
                set(entry, MediaUploadState(phase: .uploading, done: 0, total: total))
            }
            if entry.cancelled { return drop(entry) }
            if !item.isAudio, !entry.attached, let handle = entry.handle {
                let args: JSONValue = ["handle": .string(handle)]
                _ = try await core("media_preview", args, try await read(item, .thumb))
                if files.exists(item, .feed) { _ = try await core("media_feed", args, try await read(item, .feed)) }
                if let document = item.document {
                    _ = try await core("media_document", ["handle": .string(handle), "filename": .string(document.filename),
                                                         "pages": document.pages.map { .number(Double($0)) } ?? .null],
                                       try await read(item, .document))
                }
                if item.hasPoster { _ = try await core("media_poster", args, try await read(item, .poster)) }
                for index in 0..<(chat == nil ? min(item.keyframes, PostMediaLimits.maxKeyframes) : 0) {
                    _ = try await core("media_keyframe", args, try await read(item, .keyframe(index)))
                }
                entry.attached = true
            }
            var done = entry.state.done
            while true {
                if entry.cancelled { return drop(entry) }
                guard let handle = entry.handle else { throw CoreError("unknown_media") }
                let part = try await core("media_upload_part", ["handle": .string(handle), "first": .number(Double(done)),
                                                                 "count": .number(Double(Self.chunksPerCall))], nil)
                done = part["done"].int ?? done
                let complete = part["complete"].bool ?? false
                set(entry, MediaUploadState(phase: complete ? .uploaded : .uploading, done: done, total: part["total"].int ?? entry.state.total))
                if complete { break }
            }
        } catch {
            if entry.cancelled { return drop(entry) }
            let message = (error as? CoreError)?.raw ?? String(describing: error)
            if message.contains("unknown_media") { entry.handle = nil }
            set(entry, MediaUploadState(phase: .failed, done: entry.state.done, total: entry.state.total, error: message))
        }
    }

    private func enqueue(_ entry: Entry) {
        set(entry, MediaUploadState(phase: .waiting, done: entry.state.done, total: entry.state.total))
        let previous = tail
        let run = Task { @MainActor [weak self] in
            await previous?.value
            await self?.upload(entry)
        }
        entry.run = run
        tail = run
    }

    /// Start uploading (no-op if this item is already known or nobody is signed in).
    public func add(_ item: PreparedPostMedia) {
        guard entries[item.id] == nil, canUpload() else { return }
        let entry = Entry(item: item, state: MediaUploadState(phase: .waiting, done: 0, total: item.estimatedChunks))
        entries[item.id] = entry
        enqueue(entry)
    }

    // MARK: Synced drafts (docs/specs/posting.md "Drafts")

    /// The handle of an uploaded item (a synced draft names its media by these).
    public func handle(_ id: String) -> String? {
        guard let entry = entries[id], entry.state.phase == .uploaded else { return nil }
        return entry.handle
    }

    /// Whether the item was uploaded with the AI marker.
    public func marked(_ id: String) -> Bool { entries[id]?.marked ?? false }

    /// An item of an opened synced draft: already stored under `handle`.
    public func adopt(_ item: PreparedPostMedia, handle: String, marked: Bool = false) {
        if entries[item.id]?.handle == handle { return }
        let total = item.estimatedChunks
        let entry = Entry(item: item, state: MediaUploadState(phase: .uploaded, done: total, total: total))
        entry.handle = handle
        entry.attached = true
        entry.marked = marked
        entry.wantsMarker = marked
        entries[item.id] = entry
        emit()
    }

    /// Stop tracking an item without deleting anything on the server (its synced draft keeps it).
    public func forget(_ id: String) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        entry.cancelled = true
        entry.aiTimer?.cancel()
        drop(entry, localOnly: true)
        emit()
    }

    // MARK: Upload-time AI check (public drafts only)

    public func ai(_ id: String) -> MediaAiCheck? { aiChecks[id] }

    private func setAi(_ entry: Entry, _ value: MediaAiCheck?) {
        entry.ai = value
        if entries[entry.item.id] === entry { aiChecks[entry.item.id] = value }
        for listener in listeners.values { listener() }
    }

    /// Start the item's AI check if its upload is complete and it has none yet (or the last one
    /// failed). Runs in the background; chat media are never checked.
    public func checkAi(_ id: String) {
        guard chat == nil, let entry = entries[id], !entry.item.isAudio, !entry.cancelled, entry.state.phase == .uploaded,
              let handle = entry.handle else { return }
        if entry.ai == .checking { return }
        if case .done = entry.ai { return }
        if entry.item.aiProvenance != nil {
            setAi(entry, .done(ai: true))
            return
        }
        entry.aiRun += 1
        let run = entry.aiRun
        setAi(entry, .checking)
        let core = self.core
        let timeout = aiTimeout
        entry.aiTimer?.cancel()
        entry.aiTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.finishAi(entry, run: run, nil)
        }
        Task { @MainActor [weak self] in
            let result = try? await core("media_ai_check", ["handle": .string(handle)], nil)
            self?.finishAi(entry, run: run, result?["ai"].bool)
        }
    }

    private func finishAi(_ entry: Entry, run: Int, _ ai: Bool?) {
        // Removed, timed out, or the draft left the public audience meanwhile: the result is dropped.
        guard !entry.cancelled, entry.aiRun == run, entry.ai == .checking else { return }
        entry.aiTimer?.cancel()
        entry.aiTimer = nil
        setAi(entry, ai.map { .done(ai: $0) } ?? .failed)
    }

    /// Forget the item's check result (the draft became Met or close friends).
    public func clearAi(_ id: String) {
        guard let entry = entries[id], entry.ai != nil else { return }
        entry.aiRun += 1
        entry.aiTimer?.cancel()
        entry.aiTimer = nil
        setAi(entry, nil)
    }

    /// The composer's rule while drafting (web PostComposer.tsx effect; owner, 19 Dec 2026):
    /// nothing is checked before Post is pressed with Everyone; any other audience forgets an
    /// earlier result.
    public func draftAudienceChanged(_ ids: [String], publicDraft: Bool) {
        guard !publicDraft else { return }
        for id in ids { clearAi(id) }
    }

    /// Check (public) or forget (any other audience) each uploaded item's result now. Only the
    /// posting path and tests use it; the composer never checks while drafting.
    public func syncAi(_ ids: [String], publicDraft: Bool) {
        for id in ids {
            if publicDraft { checkAi(id) } else { clearAi(id) }
        }
    }

    /// Cancel and delete one upload.
    public func discard(_ id: String, localOnly: Bool = false) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        entry.cancelled = true
        entry.aiTimer?.cancel()
        if entry.state.phase != .uploading { drop(entry, localOnly: localOnly) }
        emit()
    }

    /// Cancel and delete every upload of the draft.
    public func discardAll() {
        for id in Array(entries.keys) { discard(id) }
    }

    /// `post` used these handles: forget them without deleting anything on the server.
    public func consumed(_ ids: [String]) {
        for id in ids { entries[id] = nil }
        emit()
    }

    /// The progress over `items` as the posting bar shows it.
    func progress(_ items: [PreparedPostMedia]) -> PostingStage {
        var done = 0, total = 0, file = items.count
        for (index, item) in items.enumerated() {
            let state = entries[item.id]?.state
            let size = (state?.total ?? 0) > 0 ? state!.total : item.estimatedChunks
            total += size
            done += state?.phase == .uploaded ? size : min(size, state?.done ?? 0)
            if state?.phase != .uploaded && file == items.count { file = index }
        }
        return .uploading(done: done, total: total, file: min(file + 1, items.count), files: items.count)
    }

    /// Wait for these items (starting or resuming them) and return their handles in order.
    public func ready(_ items: [PreparedPostMedia], publicDraft: Bool = false,
                      progress: (@MainActor (PostingStage) -> Void)? = nil) async throws -> [String] {
        var token: UUID?
        if let progress, !items.isEmpty {
            token = subscribe { [weak self] in
                guard let self else { return }
                progress(self.progress(items))
            }
        }
        defer { if let token { unsubscribe(token) } }
        for item in items {
            if let entry = entries[item.id] {
                if entry.state.phase == .failed { enqueue(entry) }
            } else {
                let entry = Entry(item: item, state: MediaUploadState(phase: .waiting, done: 0, total: item.estimatedChunks))
                entries[item.id] = entry
                enqueue(entry)
            }
        }
        if let progress, !items.isEmpty { progress(self.progress(items)) }
        var handles: [String] = []
        for item in items {
            guard let entry = entries[item.id] else { throw CoreError("upload_discarded") }
            await entry.run?.value
            if publicDraft && chat == nil {
                checkAi(item.id)
                await entry.aiTimer?.value
            }
            let needsMarker = publicDraft && chat == nil && item.aiProvenance == nil && entry.ai?.labelled == true
            if entry.state.phase == .uploaded, !entry.cancelled, entry.marked != needsMarker {
                drop(entry)
                entry.wantsMarker = needsMarker
                set(entry, MediaUploadState(phase: .waiting, done: 0, total: item.estimatedChunks))
                enqueue(entry)
                await entry.run?.value
            }
            guard !entry.cancelled, entry.state.phase == .uploaded, let handle = entry.handle else {
                throw CoreError(entry.state.error ?? "upload_failed")
            }
            handles.append(handle)
        }
        if let progress, !items.isEmpty { progress(self.progress(items)) }
        return handles
    }
}
