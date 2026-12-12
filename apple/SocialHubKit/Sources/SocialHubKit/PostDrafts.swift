// Several unfinished posts (docs/specs/posting.md "Drafts").
//
// An account's drafts are end-to-end encrypted owner records synced between its devices by the
// shared core (`post_drafts`, `post_draft_open`, `post_draft_save`, `post_draft_delete`,
// `sh_core_draft_media`); the demo keeps its drafts on this device (`LocalPostDrafts`). Both use
// the web's record shape, so a draft started in the browser opens on the iPhone and the reverse:
// the draft's text and audience, the composer's other fields as one opaque `ui` JSON string, and
// per media item its own `ui` string. Synced items carry a `handle` the core resolves to the
// encrypted media it stores (never a key).
//
// Web counterparts: frontend/src/lib/post-drafts.ts, frontend/src/lib/backend/post-drafts-real.ts
import Foundation

/// One row of the drafts list.
public struct PostDraftSummary: Identifiable, Hashable, Sendable {
    public var id: String
    public var revision: Int
    public var text: String
    public var audience: String
    public var media: Int
    public var audio: Bool
    public var poll: Bool
    /// Milliseconds since 1970 (as the core stores it).
    public var updatedAt: Double

    public init(id: String, revision: Int, text: String, audience: String, media: Int = 0, audio: Bool = false,
                poll: Bool = false, updatedAt: Double = 0) {
        self.id = id; self.revision = revision; self.text = text; self.audience = audience
        self.media = media; self.audio = audio; self.poll = poll; self.updatedAt = updatedAt
    }

    public var updated: Date { Date(timeIntervalSince1970: updatedAt / 1000) }

    /// The first line of the draft (a poll's first question when there is no text).
    public func excerpt(poll question: String? = nil) -> String {
        let line = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return line ?? question ?? ""
    }
}

/// What a draft holds, apart from its id and revision.
public struct PostDraftContent: Sendable, Equatable {
    public var text: String
    public var audience: String
    public var location: PostLocation?
    public var place: MeetingPlace?
    public var poll: PostPollDefinition?
    public var includeAudio: Bool?
    public var flagged: [FlaggedMedia]?
    /// Photos, videos and documents, then the audio clip (if any).
    public var media: [PreparedPostMedia]

    public init(text: String, audience: String, location: PostLocation? = nil, place: MeetingPlace? = nil,
                poll: PostPollDefinition? = nil, includeAudio: Bool? = nil, flagged: [FlaggedMedia]? = nil,
                media: [PreparedPostMedia] = []) {
        self.text = text; self.audience = audience; self.location = location; self.place = place; self.poll = poll
        self.includeAudio = includeAudio; self.flagged = flagged; self.media = media
    }

    public init(_ stored: StoredPostDraft) {
        self.init(text: stored.text, audience: stored.audience, location: stored.location, place: stored.place,
                  poll: stored.poll, includeAudio: stored.includeAudio, flagged: stored.flagged, media: stored.media)
    }

    public var stored: StoredPostDraft {
        StoredPostDraft(text: text, audience: audience, location: location, place: place, media: media, flagged: flagged,
                        includeAudio: includeAudio, poll: poll)
    }

    public var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && media.isEmpty && poll == nil }
}

public struct PostDraftOpened: Sendable {
    public var id: String
    public var revision: Int
    public var draft: PostDraftContent
    public init(id: String, revision: Int, draft: PostDraftContent) { self.id = id; self.revision = revision; self.draft = draft }
}

public struct PostDraftSaved: Sendable, Equatable {
    public var id: String
    public var revision: Int
    /// Another device changed or deleted the draft meanwhile: this version was kept as a new one.
    public var forked: Bool
    /// Media whose stored copies are gone (left out of the draft).
    public var dropped: Int
    public var droppedIds: [String]
    public init(id: String, revision: Int, forked: Bool = false, dropped: Int = 0, droppedIds: [String] = []) {
        self.id = id; self.revision = revision; self.forked = forked; self.dropped = dropped; self.droppedIds = droppedIds
    }
}

/// Several drafts: an account's synced ones or the demo's on this device.
@MainActor
public protocol PostDraftsStore: AnyObject {
    var synced: Bool { get }
    func list() async throws -> [PostDraftSummary]
    func open(_ id: String) async throws -> PostDraftOpened
    /// Store the draft on top of `revision` (0: new).
    func save(_ id: String?, revision: Int, _ draft: PostDraftContent) async throws -> PostDraftSaved
    func remove(_ id: String) async throws
}

// MARK: Record shape (shared with the web)

/// A media item's `ui` string: display metadata and the types of its files (web `DraftMediaUi`).
struct DraftMediaUi: Codable, Equatable {
    struct Types: Codable, Equatable {
        var file: String
        var thumbnail: String
        var feed: String?
        var poster: String?
    }
    struct Document: Codable, Equatable {
        var filename: String
        var pages: Int?
        var type: String
    }
    var id: String
    var kind: String
    var width: Int
    var height: Int
    var duration: Double?
    var drawing: DrawingVectors?
    var fromCamera: Bool?
    var aiProvenance: AiProvenance?
    var marked: Bool?
    var types: Types
    var document: Document?
}

/// The audio clip's `ui` string (web `DraftAudioUi`).
struct DraftAudioUi: Codable, Equatable {
    var id: String
    var duration: Double
    var transcript: PostAudioTranscript?
}

/// The draft's own `ui` string (web `DraftUi`); each field decodes on its own, so one this
/// version doesn't understand never loses the others.
struct DraftUi: Encodable {
    var location: PostLocation?
    var place: MeetingPlace?
    var poll: PostPollDefinition?
    var includeAudio: Bool?
    var flagged: [FlaggedMedia]?

    init(location: PostLocation? = nil, place: MeetingPlace? = nil, poll: PostPollDefinition? = nil,
         includeAudio: Bool? = nil, flagged: [FlaggedMedia]? = nil) {
        self.location = location; self.place = place; self.poll = poll; self.includeAudio = includeAudio; self.flagged = flagged
    }

    init(_ text: String?) {
        guard let data = text?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        func field<T: Decodable>(_ key: String) -> T? {
            guard let value = object[key], !(value is NSNull),
                  let raw = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) else { return nil }
            return try? JSONDecoder().decode(T.self, from: raw)
        }
        location = field("location")
        place = field("place")
        poll = field("poll")
        includeAudio = field("includeAudio")
        flagged = field("flagged")
    }
}

enum DraftMime {
    static func type(_ fileExtension: String, kind: PreparedPostMedia.Kind) -> String {
        switch fileExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "heic": return "image/heic"
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "webm": return "video/webm"
        case "wav": return "audio/wav"
        default: return kind == .video ? "video/mp4" : kind == .audio ? "audio/wav" : "image/jpeg"
        }
    }

    static func fileExtension(_ type: String, kind: PreparedPostMedia.Kind) -> String {
        switch type.lowercased().split(separator: ";").first.map(String.init) ?? "" {
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/png": return "png"
        case "image/webp": return "webp"
        case "image/gif": return "gif"
        case "image/heic": return "heic"
        case "video/mp4": return "mp4"
        case "video/quicktime": return "mov"
        case "video/webm": return "webm"
        case "audio/wav", "audio/x-wav", "audio/wave": return "wav"
        default: return kind == .video ? "mp4" : kind == .audio ? "wav" : "jpg"
        }
    }
}

extension DraftMediaUi {
    init(_ item: PreparedPostMedia, marked: Bool) {
        let kind: PreparedPostMedia.Kind = item.isVideo ? .video : .image
        self.init(id: item.id, kind: kind.rawValue, width: item.width, height: item.height, duration: item.duration,
                  drawing: item.drawing, fromCamera: item.fromCamera, aiProvenance: item.aiProvenance,
                  marked: marked ? true : nil,
                  types: Types(file: DraftMime.type(item.fileExtension, kind: kind), thumbnail: "image/jpeg",
                               feed: "image/jpeg", poster: item.hasPoster ? "image/jpeg" : nil),
                  document: item.document.map { Document(filename: $0.filename, pages: $0.pages, type: $0.mime) })
    }
}

private func jsonString<T: Encodable>(_ value: T) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
}

private func decode<T: Decodable>(_ text: String?) -> T? {
    guard let data = text?.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
}

/// The arguments of `post_draft_save` (web `createSyncedDrafts().save`). Only finished uploads:
/// an item still uploading joins the draft on the next save.
public enum PostDraftRecord {
    @MainActor
    public static func body(_ draft: PostDraftContent, uploads: PostUploadQueue) -> JSONValue {
        var media: [JSONValue] = []
        var audio: JSONValue?
        for item in draft.media {
            guard let handle = uploads.handle(item.id) else { continue }
            if item.isAudio {
                guard audio == nil else { continue }
                audio = ["handle": .string(handle),
                         "ui": .string(jsonString(DraftAudioUi(id: item.id, duration: item.duration ?? 0, transcript: item.audioTranscript)))]
            } else {
                media.append(["handle": .string(handle), "ui": .string(jsonString(DraftMediaUi(item, marked: uploads.marked(item.id))))])
            }
        }
        let ui = DraftUi(location: draft.location, place: draft.place, poll: draft.poll, includeAudio: draft.includeAudio,
                         flagged: draft.flagged?.isEmpty == true ? nil : draft.flagged)
        var body: JSONValue = ["text": .string(draft.text), "audience": .string(draft.audience), "ui": .string(jsonString(ui)),
                               "media": .array(media)]
        if let audio { body["audio"] = audio }
        return body
    }

    static func summary(_ entry: JSONValue) -> PostDraftSummary? {
        guard let id = entry["id"].text else { return nil }
        let draft = entry["draft"]
        return PostDraftSummary(id: id, revision: entry["revision"].int ?? 1, text: draft["text"].text ?? "",
                                audience: draft["audience"].text ?? "met", media: draft["media"].array?.count ?? 0,
                                audio: draft["audio"]["handle"].text != nil || draft["audio"]["ui"].text != nil,
                                poll: DraftUi(draft["ui"].text).poll != nil, updatedAt: draft["updated_at"].double ?? 0)
    }
}

// MARK: Synced (accounts)

/// An account's drafts through the core.
@MainActor
public final class SyncedPostDrafts: PostDraftsStore {
    public typealias Call = @Sendable (_ op: String, _ args: JSONValue) async throws -> JSONValue
    public typealias Part = @Sendable (_ handle: String, _ part: String) async throws -> Data

    private let call: Call
    private let part: Part
    private let uploads: PostUploadQueue

    public init(call: @escaping Call, part: @escaping Part, uploads: PostUploadQueue) {
        self.call = call
        self.part = part
        self.uploads = uploads
    }

    public var synced: Bool { true }

    public func list() async throws -> [PostDraftSummary] {
        (try await call("post_drafts", [:]).array ?? []).compactMap(PostDraftRecord.summary)
    }

    public func open(_ id: String) async throws -> PostDraftOpened {
        let entry = try await call("post_draft_open", ["id": .string(id)])
        let stored = entry["draft"]
        let ui = DraftUi(stored["ui"].text)
        let files = uploads.files
        var media: [PreparedPostMedia] = []
        for value in stored["media"].array ?? [] {
            guard let handle = value["handle"].text, let meta: DraftMediaUi = decode(value["ui"].text) else { continue }
            let kind: PreparedPostMedia.Kind = meta.kind == "video" ? .video : .image
            let full = try await part(handle, "file")
            var item = PreparedPostMedia(id: meta.id, kind: kind, fileExtension: DraftMime.fileExtension(meta.types.file, kind: kind),
                                         width: meta.width, height: meta.height, duration: meta.duration,
                                         hasPoster: meta.types.poster != nil, keyframes: 0, fileBytes: full.count)
            item.drawing = meta.drawing
            item.fromCamera = meta.fromCamera
            item.aiProvenance = meta.aiProvenance
            try files.write(full, item, .full)
            let thumb = (try? await part(handle, "preview")) ?? full
            try files.write(thumb, item, .thumb)
            try files.write((try? await part(handle, "feed")) ?? thumb, item, .feed)
            if item.hasPoster {
                if let poster = try? await part(handle, "poster") { try files.write(poster, item, .poster) } else { item.hasPoster = false }
            }
            if let document = meta.document {
                let bytes = try await part(handle, "document")
                try files.write(bytes, item, .document)
                item.document = PostDocument(filename: document.filename, size: bytes.count, mime: document.type, pages: document.pages)
            }
            uploads.adopt(item, handle: handle, marked: meta.marked == true)
            media.append(item)
        }
        if let handle = stored["audio"]["handle"].text, let meta: DraftAudioUi = decode(stored["audio"]["ui"].text) {
            let bytes = try await part(handle, "file")
            var clip = PreparedPostMedia(id: meta.id, kind: .audio, fileExtension: "wav", width: 0, height: 0,
                                         duration: meta.duration, fileBytes: bytes.count)
            clip.audioTranscript = meta.transcript
            try files.write(bytes, clip, .full)
            uploads.adopt(clip, handle: handle)
            media.append(clip)
        }
        let draft = PostDraftContent(text: stored["text"].text ?? "", audience: stored["audience"].text ?? "met",
                                     location: ui.location, place: ui.place, poll: ui.poll, includeAudio: ui.includeAudio,
                                     flagged: ui.flagged, media: media)
        return PostDraftOpened(id: entry["id"].text ?? id, revision: entry["revision"].int ?? 1, draft: draft)
    }

    public func save(_ id: String?, revision: Int, _ draft: PostDraftContent) async throws -> PostDraftSaved {
        var args: JSONValue = ["revision": .number(Double(revision)), "draft": PostDraftRecord.body(draft, uploads: uploads)]
        if let id { args["id"] = .string(id) }
        let saved = try await call("post_draft_save", args)
        let gone = Set((saved["dropped_handles"].array ?? []).compactMap(\.text))
        let droppedIds = draft.media.filter { uploads.handle($0.id).map(gone.contains) ?? false }.map(\.id)
        return PostDraftSaved(id: saved["id"].text ?? id ?? "", revision: saved["revision"].int ?? revision + 1,
                              forked: saved["forked"].bool ?? false, dropped: saved["dropped"].int ?? 0, droppedIds: droppedIds)
    }

    public func remove(_ id: String) async throws {
        _ = try await call("post_draft_delete", ["id": .string(id)])
    }
}

// MARK: Demo (this device)

/// The demo's drafts: one JSON file beside the open draft's copy (web `localPostDrafts`). Their
/// media stay in the store's prepared-files folder (`PostDraftStore.pruneOrphans` keeps them).
@MainActor
public final class LocalPostDrafts: PostDraftsStore {
    struct Entry: Codable {
        var id: String
        var revision: Int
        var draft: StoredPostDraft
    }

    public let store: PostDraftStore
    public init(store: PostDraftStore) { self.store = store }

    public var synced: Bool { false }

    nonisolated static func entries(_ store: PostDraftStore) -> [Entry] {
        guard let data = try? Data(contentsOf: store.draftsFile) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = store.files
        return ((try? decoder.decode([Entry].self, from: data)) ?? []).map { entry in
            var entry = entry
            entry.draft.media = entry.draft.media.filter { files.complete($0) }
            return entry
        }
    }

    func entries() -> [Entry] { Self.entries(store) }

    private func write(_ entries: [Entry]) throws {
        try PostDraftStore.makeDirectory(store.directory)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(entries).write(to: store.draftsFile, options: PostDraftStore.writeOptions)
    }

    public func list() async throws -> [PostDraftSummary] {
        entries().sorted { $0.draft.savedAt > $1.draft.savedAt }.map {
            PostDraftSummary(id: $0.id, revision: $0.revision, text: $0.draft.text, audience: $0.draft.audience,
                             media: $0.draft.media.filter { !$0.isAudio }.count, audio: $0.draft.media.contains(where: \.isAudio),
                             poll: $0.draft.poll != nil, updatedAt: $0.draft.savedAt.timeIntervalSince1970 * 1000)
        }
    }

    public func open(_ id: String) async throws -> PostDraftOpened {
        guard let entry = entries().first(where: { $0.id == id }) else { throw CoreError("404: draft_not_found") }
        return PostDraftOpened(id: id, revision: entry.revision, draft: PostDraftContent(entry.draft))
    }

    public func save(_ id: String?, revision: Int, _ draft: PostDraftContent) async throws -> PostDraftSaved {
        var all = entries()
        let id = id ?? UUID().uuidString.lowercased()
        let next = (all.first { $0.id == id }?.revision ?? 0) + 1
        all.removeAll { $0.id == id }
        all.append(Entry(id: id, revision: next, draft: draft.stored))
        try write(all)
        return PostDraftSaved(id: id, revision: next)
    }

    /// Removes the draft and its prepared files (unless the open draft uses them too).
    public func remove(_ id: String) async throws {
        var all = entries()
        let removed = all.first { $0.id == id }
        all.removeAll { $0.id == id }
        try write(all)
        let kept = Set(all.flatMap { $0.draft.media.map(\.id) } + (store.load()?.media.map(\.id) ?? []))
        store.remove((removed?.draft.media.map(\.id) ?? []).filter { !kept.contains($0) })
    }
}
