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
// Web counterparts: frontend/src/lib/backend/post-uploads.ts, frontend/src/lib/demo-post-media.ts
// (PreparedPostMedia)
import Foundation
import Observation

/// One attachment as prepared on this device. Its files live in a `PostDraftFiles` folder
/// (Codable, so an unfinished draft can be restored after the app was closed).
public struct PreparedPostMedia: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case image, video }

    public var id: String
    public var kind: Kind
    /// Photos: the full variant (2560 px, JPEG). Videos: the processed MP4.
    public var fileExtension: String
    /// Size of the full photo, or the video's display size.
    public var width: Int
    public var height: Int
    public var duration: Double?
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
    /// Chunks before the core counted them.
    public var estimatedChunks: Int { max(1, Int((Double(fileBytes) / Double(PostMediaLimits.chunkBytes)).rounded(.up))) }
}

/// One file of a prepared attachment.
public enum PreparedPart: Hashable, Sendable {
    case full, thumb, feed, poster
    case keyframe(Int)
}

/// The folder of prepared attachments: `<directory>/<id>/full.<ext>`, `thumb.jpg`, `feed.jpg`,
/// `poster.jpg`, `key-<n>.jpg`.
public struct PostDraftFiles: Sendable, Equatable {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    public func folder(_ id: String) -> URL { directory.appendingPathComponent(id, isDirectory: true) }

    public func url(_ media: PreparedPostMedia, _ part: PreparedPart) -> URL {
        let folder = folder(media.id)
        switch part {
        case .full: return folder.appendingPathComponent("full." + media.fileExtension)
        case .thumb: return folder.appendingPathComponent("thumb.jpg")
        case .feed: return folder.appendingPathComponent("feed.jpg")
        case .poster: return folder.appendingPathComponent("poster.jpg")
        case .keyframe(let index): return folder.appendingPathComponent("key-\(index).jpg")
        }
    }

    /// Creates the attachment's folder (excluded from backups, readable after the first unlock
    /// so a background upload can continue while the device is locked).
    @discardableResult
    public func prepareFolder(_ id: String) throws -> URL {
        let folder = folder(id)
        try PostDraftStore.makeDirectory(directory)
        try PostDraftStore.makeDirectory(folder)
        return folder
    }

    public func write(_ data: Data, _ media: PreparedPostMedia, _ part: PreparedPart) throws {
        try prepareFolder(media.id)
        try data.write(to: url(media, part), options: PostDraftStore.writeOptions)
    }

    public func data(_ media: PreparedPostMedia, _ part: PreparedPart) throws -> Data {
        try Data(contentsOf: url(media, part))
    }

    public func exists(_ media: PreparedPostMedia, _ part: PreparedPart) -> Bool {
        FileManager.default.fileExists(atPath: url(media, part).path)
    }

    /// Every file `media` needs is on disk (a restored draft drops attachments that lost files).
    public func complete(_ media: PreparedPostMedia) -> Bool {
        var parts: [PreparedPart] = [.full, .thumb, .feed]
        if media.hasPoster { parts.append(.poster) }
        parts += (0..<media.keyframes).map(PreparedPart.keyframe)
        return parts.allSatisfy { exists(media, $0) }
    }

    public func remove(_ id: String) {
        try? FileManager.default.removeItem(at: folder(id))
    }

    /// Removes attachment folders that aren't in `ids` (abandoned preparations).
    public func prune(keeping ids: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where !ids.contains(name) { remove(name) }
    }
}

/// The core as the upload queue uses it (LiveSession passes `CoreClient.call`).
public typealias PostCoreCall = @Sendable (_ op: String, _ args: JSONValue, _ bytes: Data?) async throws -> JSONValue

/// Background uploads of composer attachments, one attachment at a time.
@MainActor
@Observable
public final class PostUploadQueue {
    /// Chunks sent per `media_upload_part` call (1 MiB each): small enough for smooth progress.
    public static let chunksPerCall = 2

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

    @MainActor
    private final class Entry {
        let item: PreparedPostMedia
        var state: MediaUploadState
        var handle: String?
        /// Variants already attached to `handle`.
        var attached = false
        var cancelled = false
        var run: Task<Void, Never>?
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
        for listener in listeners.values { listener() }
    }

    private func drop(_ entry: Entry) {
        guard let handle = entry.handle else { return }
        entry.handle = nil
        let core = self.core
        Task { _ = try? await core("media_discard", ["handle": .string(handle)], nil) }
    }

    private func read(_ item: PreparedPostMedia, _ part: PreparedPart) async throws -> Data {
        let url = files.url(item, part)
        return try await Task.detached { try Data(contentsOf: url) }.value
    }

    private func upload(_ entry: Entry) async {
        if entry.cancelled { return }
        let item = entry.item
        set(entry, MediaUploadState(phase: .uploading, done: entry.state.done, total: entry.state.total))
        do {
            if entry.handle == nil {
                let begun = try await core("media_begin", chat.map { ["chat": .string($0)] } ?? [:], try await read(item, .full))
                guard let handle = begun["handle"].text else { throw CoreError("invalid_media_handle") }
                entry.handle = handle
                entry.attached = false
                let chunks = begun["chunks"].int ?? 0
                set(entry, MediaUploadState(phase: .uploading, done: 0, total: chunks > 0 ? chunks : item.estimatedChunks))
            }
            if entry.cancelled { return drop(entry) }
            if !entry.attached, let handle = entry.handle {
                let args: JSONValue = ["handle": .string(handle)]
                _ = try await core("media_preview", args, try await read(item, .thumb))
                if files.exists(item, .feed) { _ = try await core("media_feed", args, try await read(item, .feed)) }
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

    /// Cancel and delete one upload.
    public func discard(_ id: String) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        entry.cancelled = true
        if entry.state.phase != .uploading { drop(entry) }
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
    public func ready(_ items: [PreparedPostMedia], progress: (@MainActor (PostingStage) -> Void)? = nil) async throws -> [String] {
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
            guard entry.state.phase == .uploaded, let handle = entry.handle else {
                throw CoreError(entry.state.error ?? "upload_failed")
            }
            handles.append(handle)
        }
        if let progress, !items.isEmpty { progress(self.progress(items)) }
        return handles
    }
}
