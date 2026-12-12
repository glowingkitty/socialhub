// Several drafts (docs/specs/posting.md "Drafts"): the record shape shared with the web
// (frontend/src/lib/post-drafts.ts, backend/post-drafts-real.ts), media reuse in the upload queue,
// opening a synced draft through a scripted core, and the demo's drafts on this device.
import XCTest
@testable import SocialHubKit

/// A scripted core for synced drafts: `post_draft_*` ops and `draft_media` parts.
final class FakeDraftCore: @unchecked Sendable {
    let lock = NSLock()
    var calls: [(op: String, args: JSONValue)] = []
    var stored: [String: (revision: Int, draft: JSONValue)] = [:]
    var parts: [String: Data] = [:]
    var droppedHandles: [String] = []

    func ops() -> [String] { lock.withLock { calls.map(\.op) } }

    func call(_ op: String, _ args: JSONValue) async throws -> JSONValue {
        try lock.withLock {
            calls.append((op, args))
            switch op {
            case "post_drafts":
                return .array(stored.map { ["id": .string($0.key), "revision": .number(Double($0.value.revision)), "draft": $0.value.draft] })
            case "post_draft_open":
                guard let id = args["id"].text, let entry = stored[id] else { throw CoreError("404: draft_not_found") }
                return ["id": .string(id), "revision": .number(Double(entry.revision)), "draft": entry.draft]
            case "post_draft_save":
                let id = args["id"].text ?? "d\(stored.count + 1)"
                let current = stored[id]?.revision ?? 0
                let forked = current != (args["revision"].int ?? 0)
                let saved = forked ? "d\(stored.count + 1)" : id
                stored[saved] = (forked ? 1 : current + 1, args["draft"])
                return ["id": .string(saved), "revision": .number(Double(stored[saved]!.revision)), "forked": .bool(forked),
                        "dropped": .number(Double(droppedHandles.count)), "dropped_handles": .array(droppedHandles.map(JSONValue.string))]
            case "post_draft_delete":
                stored[args["id"].text ?? ""] = nil
                return [:]
            default: return [:]
            }
        }
    }

    func part(_ handle: String, _ part: String) async throws -> Data {
        try lock.withLock {
            guard let data = parts["\(handle)/\(part)"] else { throw CoreError("404: media_part_missing") }
            return data
        }
    }
}

@MainActor
final class PostDraftsTests: XCTestCase {
    func uploads(_ core: FakeUploadCore) -> PostUploadQueue {
        PostUploadQueue(files: PostDraftStore.temporary().files, core: { op, args, bytes in try await core.call(op, args, bytes) })
    }

    func testTheSavedRecordCarriesHandlesAndWebShapedUiStrings() async throws {
        let core = FakeUploadCore()
        let queue = uploads(core)
        let photo = try PostComposerTests.prepared(queue.files, kind: .image)
        let pending = try PostComposerTests.prepared(queue.files, kind: .image)
        _ = try await queue.ready([photo])
        let draft = PostDraftContent(text: "Picnic on Sunday", audience: "close",
                                     location: PostLocation(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.4),
                                     includeAudio: true, media: [photo, pending])
        let body = PostDraftRecord.body(draft, uploads: queue)
        XCTAssertEqual(body["text"].text, "Picnic on Sunday")
        XCTAssertEqual(body["audience"].text, "close")
        // Only finished uploads: the item still uploading joins on the next save.
        XCTAssertEqual(body["media"].array?.count, 1)
        XCTAssertEqual(body["media"].array?.first?["handle"].text, "h1")
        let ui = try XCTUnwrap(body["media"].array?.first?["ui"].text?.data(using: .utf8))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: ui) as? [String: Any])
        XCTAssertEqual(object["id"] as? String, photo.id)
        XCTAssertEqual(object["kind"] as? String, "image")
        XCTAssertEqual((object["types"] as? [String: Any])?["file"] as? String, "image/jpeg")
        XCTAssertNil(object["marked"])
        let restored = DraftUi(body["ui"].text)
        XCTAssertEqual(restored.location?.label, "Berlin")
        XCTAssertEqual(restored.includeAudio, true)
    }

    func testADraftUiFieldThisVersionDoesNotKnowNeverLosesTheOthers() {
        let ui = DraftUi(#"{"location":{"precision":"country","label":"Germany","latitude":51,"longitude":10},"poll":{"unknown":1},"flagged":"bad"}"#)
        XCTAssertEqual(ui.location?.label, "Germany")
        XCTAssertNil(ui.poll)
        XCTAssertNil(ui.flagged)
    }

    func testTheSameBytesInAnotherDraftAreUsedAgainWithoutUploading() async throws {
        final class Reusing: @unchecked Sendable {
            var ops: [String] = []
            let lock = NSLock()
            func call(_ op: String, _ args: JSONValue, _ bytes: Data?) async throws -> JSONValue {
                lock.withLock { ops.append(op) }
                return op == "media_begin" ? ["handle": "h9", "chunks": 3, "reused": true] : [:]
            }
        }
        let core = Reusing()
        let queue = PostUploadQueue(files: PostDraftStore.temporary().files, core: { try await core.call($0, $1, $2) })
        let item = try PostComposerTests.prepared(queue.files, kind: .image)
        let handles = try await queue.ready([item])
        XCTAssertEqual(handles, ["h9"])
        XCTAssertEqual(queue.state(item.id)?.phase, .uploaded)
        XCTAssertEqual(core.lock.withLock { core.ops }, ["media_begin"])
    }

    func testOpeningASyncedDraftWritesItsFilesAndAdoptsTheStoredUploads() async throws {
        let core = FakeDraftCore()
        let queue = uploads(FakeUploadCore())
        let ui = #"{"id":"m1","kind":"video","width":1280,"height":720,"duration":8,"marked":true,"types":{"file":"video/mp4","thumbnail":"image/jpeg","feed":"image/jpeg","poster":"image/jpeg"}}"#
        let audio = #"{"id":"a1","duration":4.5,"transcript":{"text":"Hello"}}"#
        core.stored["d1"] = (3, ["text": "From the browser", "audience": "met", "ui": #"{"includeAudio":false}"#,
                                 "media": [["handle": "hm", "ui": .string(ui)]], "audio": ["handle": "ha", "ui": .string(audio)]])
        core.parts = ["hm/file": Data("video".utf8), "hm/preview": Data("thumb".utf8), "hm/feed": Data("feed".utf8),
                      "hm/poster": Data("poster".utf8), "ha/file": Data("wav".utf8)]
        let drafts = SyncedPostDrafts(call: { try await core.call($0, $1) }, part: { try await core.part($0, $1) }, uploads: queue)

        let listed = try await drafts.list()
        XCTAssertEqual(listed.map(\.media), [1])
        XCTAssertEqual(listed.first?.audio, true)
        XCTAssertEqual(listed.first?.excerpt(), "From the browser")

        let opened = try await drafts.open("d1")
        XCTAssertEqual(opened.revision, 3)
        XCTAssertEqual(opened.draft.includeAudio, false)
        let video = try XCTUnwrap(opened.draft.media.first { $0.id == "m1" })
        XCTAssertEqual(video.fileExtension, "mp4")
        XCTAssertTrue(video.hasPoster)
        XCTAssertTrue(queue.files.complete(video))
        XCTAssertEqual(try queue.files.data(video, .poster), Data("poster".utf8))
        XCTAssertEqual(queue.handle("m1"), "hm")
        XCTAssertTrue(queue.marked("m1"))
        let clip = try XCTUnwrap(opened.draft.media.first(where: \.isAudio))
        XCTAssertEqual(clip.audioTranscript?.text, "Hello")
        XCTAssertEqual(queue.handle("a1"), "ha")

        // Saved again: the same handles; forgetting keeps the stored media (no discard).
        let saved = try await drafts.save("d1", revision: 3, opened.draft)
        XCTAssertEqual(saved.revision, 4)
        XCTAssertFalse(saved.forked)
        let body = try XCTUnwrap(core.calls.last { $0.op == "post_draft_save" }?.args["draft"])
        XCTAssertEqual(body["media"].array?.first?["handle"].text, "hm")
        XCTAssertEqual(body["audio"]["handle"].text, "ha")
        queue.forget("m1")
        XCTAssertNil(queue.handle("m1"))
    }

    func testAStaleRevisionForksAndGoneMediaAreNamed() async throws {
        let core = FakeDraftCore()
        let uploadCore = FakeUploadCore()
        let queue = uploads(uploadCore)
        let item = try PostComposerTests.prepared(queue.files, kind: .image)
        _ = try await queue.ready([item])
        core.stored["d1"] = (5, [:])
        core.droppedHandles = ["h1"]
        let drafts = SyncedPostDrafts(call: { try await core.call($0, $1) }, part: { try await core.part($0, $1) }, uploads: queue)
        let saved = try await drafts.save("d1", revision: 2, PostDraftContent(text: "Mine", audience: "met", media: [item]))
        XCTAssertTrue(saved.forked)
        XCTAssertNotEqual(saved.id, "d1")
        XCTAssertEqual(saved.droppedIds, [item.id])
    }

    func testTheDemoKeepsSeveralDraftsOnThisDeviceAndTheirFiles() async throws {
        let store = PostDraftStore.temporary()
        let drafts = LocalPostDrafts(store: store)
        let photo = try PostComposerTests.prepared(store.files, kind: .image)
        let first = try await drafts.save(nil, revision: 0, PostDraftContent(text: "First idea", audience: "met", media: [photo]))
        let second = try await drafts.save(nil, revision: 0, PostDraftContent(text: "Second idea", audience: "public"))
        XCTAssertNotEqual(first.id, second.id)
        let again = try await drafts.save(first.id, revision: first.revision, PostDraftContent(text: "First idea, longer", audience: "met", media: [photo]))
        XCTAssertEqual(again.revision, 2)

        let listed = try await drafts.list()
        XCTAssertEqual(Set(listed.map(\.text)), ["First idea, longer", "Second idea"])
        XCTAssertFalse(drafts.synced)

        // A launch keeps every stored draft's files.
        store.pruneOrphans()
        XCTAssertTrue(store.files.complete(photo))
        let opened = try await drafts.open(first.id)
        XCTAssertEqual(opened.draft.media.map(\.id), [photo.id])

        try await drafts.remove(first.id)
        XCTAssertFalse(store.files.exists(photo, .full))
        let left = try await drafts.list()
        XCTAssertEqual(left.map(\.id), [second.id])
    }
}
