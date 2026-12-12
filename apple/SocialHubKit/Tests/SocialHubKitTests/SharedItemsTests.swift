// Shared posts, events, spaces and projects in chats (docs/specs/chat-shared-items.md; web
// frontend/src/lib/shared-items.ts, tests/unit/shared-items.spec.ts; core shared_items.rs).
import XCTest
@testable import SocialHubKit

final class SharedItemsTests: XCTestCase {
    private func post(_ id: String = "p-1", audience: String = "public", text: String = "Sunset at the lake",
                      author: String = "ana") -> Post {
        var post = Post(id: id, authorId: author, text: text, time: "", audience: audience, liked: false, likes: 0, comments: [])
        post.createdAt = Date(timeIntervalSince1970: 1_797_000_000)
        post.location = PostLocation(precision: "city", label: "Lisbon", latitude: 38.7, longitude: -9.1)
        post.image = "/images/art.jpg"
        post.video = "/media/clip.mp4"
        post.ai = true
        return post
    }

    private func person(_ id: String, connected: Bool, close: Bool? = nil) -> Person {
        Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
               connected: connected, following: false, mutual: 0, interests: [], closeFriend: close)
    }

    func testAPublicPostSnapshotCarriesItsExcerpt() {
        let item = SharedItems.postSnapshot(post(text: String(repeating: "x", count: 400)), author: "Ana")
        XCTAssertEqual(item.kind, .post)
        XCTAssertEqual(item.audience, "public")
        XCTAssertEqual(item.author, "Ana")
        XCTAssertEqual(item.authorId, "ana")
        XCTAssertEqual(item.text?.count, SharedItems.maxExcerpt)
        XCTAssertEqual(item.location, "Lisbon")
        XCTAssertEqual(item.mediaCount, 1)
        XCTAssertEqual(item.mediaKind, .video)
        XCTAssertEqual(item.ai, true)
        XCTAssertNotNil(item.createdAt)
        let wire = item.wire
        XCTAssertEqual(wire["media_count"].int, 1)
        XCTAssertEqual(wire["media_kind"].text, "video")
        XCTAssertEqual(wire["author_id"].text, "ana")
        XCTAssertEqual(SharedItem(wire: wire), item)
    }

    func testMetAndCloseFriendsPostsCarryNoContent() {
        for audience in ["met", "close"] {
            let item = SharedItems.postSnapshot(post(audience: audience), author: "Ana")
            XCTAssertEqual(item.audience, audience)
            XCTAssertEqual(item.author, "Ana")
            XCTAssertNil(item.text); XCTAssertNil(item.location); XCTAssertNil(item.mediaCount); XCTAssertNil(item.ai)
            for key in ["text", "location", "media_count", "media_kind", "ai"] {
                XCTAssertTrue(item.wire[key].isNull, "\(key) must not travel")
            }
            // A sender that put content in anyway: dropped on read.
            let read = SharedItem(wire: ["kind": "post", "id": "p-1", "audience": .string(audience), "author": "Ana",
                                         "text": "secret", "location": "Home", "media_count": 2, "ai": true])
            XCTAssertNil(read?.text); XCTAssertNil(read?.location); XCTAssertNil(read?.mediaCount); XCTAssertNil(read?.ai)
        }
    }

    func testMalformedReferencesAreDropped() {
        XCTAssertNil(SharedItem(wire: .null))
        XCTAssertNil(SharedItem(wire: ["kind": "person", "id": "p", "name": "x"]))
        XCTAssertNil(SharedItem(wire: ["kind": "post", "id": "bad id/..", "audience": "public"]))
        XCTAssertNil(SharedItem(wire: ["kind": "post", "id": "p", "audience": "everyone"]))
        let many = SharedItem(wire: ["kind": "post", "id": "p", "audience": "public", "media_count": 900])
        XCTAssertEqual(many?.mediaCount, SharedItems.maxMedia)
        XCTAssertEqual(many?.mediaKind, .image)
        let space = SharedItem(wire: ["kind": "space", "id": "sp-1", "name": "Garden", "starts_at": "2026-12-01", "area": "Mitte"])
        XCTAssertNil(space?.startsAt)
        XCTAssertEqual(space?.mention, ChatMention(kind: .space, id: "sp-1", name: "Garden", area: "Mitte"))
    }

    func testMessageDetailsReadTheSharedReference() {
        let details = ChatMessageDetails(wire: ["shared": ["kind": "event", "id": "ev-1", "name": "Night Market",
                                                           "starts_at": "2026-12-11T18:00:00Z"]], personId: { $0 })
        XCTAssertEqual(details.shared?.kind, .event)
        XCTAssertEqual(details.shared?.mention?.name, "Night Market")
        XCTAssertNil(ChatMessageDetails(wire: [:], personId: { $0 }).shared)
    }

    func testGatheringSnapshotsFollowTheMention() {
        let event = SharedItems.gatheringSnapshot(ChatMention(kind: .event, id: "ev-1", name: "Night Market",
                                                              startsAt: "2026-12-11T18:00:00Z", area: "Mitte"))
        XCTAssertEqual(event.wire, ["kind": "event", "id": "ev-1", "name": "Night Market",
                                    "starts_at": "2026-12-11T18:00:00Z", "area": "Mitte"])
        XCTAssertTrue(event.hasSnapshot)
        let space = SharedItems.gatheringSnapshot(ChatMention(kind: .space, id: "sp-1", name: "Garden", startsAt: "2026"))
        XCTAssertTrue(space.wire["starts_at"].isNull)
    }

    func testABareLinkOfThisAppBecomesAReference() {
        let origin = ShareLinks.demoOrigin
        XCTAssertEqual(SharedItems.fromLink("\(origin)/p/repair-cafe-update"),
                       SharedItem(kind: .post, id: "repair-cafe-update", audience: "public"))
        XCTAssertEqual(SharedItems.fromLink(" \(ShareLinks.liveOrigin)/?panel=event:ev-1#events\n")?.kind, .event)
        XCTAssertEqual(SharedItems.fromLink("\(origin)/?panel=project:pr-1")?.id, "pr-1")
        XCTAssertEqual(SharedItems.fromLink("\(origin)/?panel=space:sp-1#spaces")?.kind, .space)
        XCTAssertFalse(SharedItems.fromLink("\(origin)/p/x")!.hasSnapshot)
        XCTAssertNil(SharedItems.fromLink("https://example.org/p/x"))
        XCTAssertNil(SharedItems.fromLink("look \(origin)/p/x"))
        XCTAssertNil(SharedItems.fromLink("\(origin)/p/x#k=secret"))
        XCTAssertNil(SharedItems.fromLink("\(origin)/?panel=event:ev-1#spaces"))
        XCTAssertNil(SharedItems.fromLink("\(origin)/?panel=person:me"))
        XCTAssertNil(SharedItems.fromLink("\(origin)/s/demo_repair_cafe_update"))
    }

    func testABubbleShowsTheReferenceElseTheLink() {
        var message = Message(id: "m", authorId: "christopher", text: "\(ShareLinks.demoOrigin)/p/drawing", time: "")
        XCTAssertEqual(SharedItems.messageShared(message)?.id, "drawing")
        var details = ChatMessageDetails()
        details.shared = SharedItem(kind: .post, id: "garden", audience: "public", author: "Amina")
        message.details = details
        XCTAssertEqual(SharedItems.messageShared(message)?.id, "garden")
        message.details?.deleted = true
        XCTAssertNil(SharedItems.messageShared(message))
        message.details?.deleted = nil
        message.attachment = "file.pdf"
        XCTAssertNil(SharedItems.messageShared(message))
    }

    func testDemoStatesUseTheFeedsAudienceRule() {
        let item = SharedItem(kind: .post, id: "p-1", audience: "close", author: "ana")
        let close = post(audience: "close")
        XCTAssertEqual(SharedItems.demoState(item, post: close, author: person("ana", connected: true, close: true), own: false),
                       .available(close))
        XCTAssertEqual(SharedItems.demoState(item, post: close, author: person("ana", connected: true, close: false), own: false),
                       .unavailable)
        XCTAssertEqual(SharedItems.demoState(item, post: close, author: nil, own: false), .unavailable)
        XCTAssertEqual(SharedItems.demoState(item, post: nil, author: nil, own: false), .deleted)
        XCTAssertEqual(SharedItems.demoState(SharedItem(kind: .post, id: "p-1", audience: "public"), post: nil, author: nil, own: false),
                       .unavailable)
    }

    func testCoreAnswersBecomeCardStates() {
        let mapped = post()
        XCTAssertEqual(SharedItems.state(["state": "available", "post": ["id": "p-1"]]) { _ in mapped }, .available(mapped))
        XCTAssertEqual(SharedItems.state(["state": "available", "post": ["id": "p-1"]]) { _ in nil }, .unavailable)
        XCTAssertEqual(SharedItems.state(["state": "deleted"]) { _ in mapped }, .deleted)
        XCTAssertEqual(SharedItems.state(["state": "unavailable"]) { _ in mapped }, .unavailable)
    }

    func testCardContentFromSnapshotAndPost() {
        let snapshot = SharedPostCardContent(snapshot: SharedItem(kind: .post, id: "p", audience: "public", author: "Ana",
                                                                   createdAt: "2026-12-12T10:00:00Z", text: "Hi",
                                                                   mediaCount: 3, mediaKind: .video))
        XCTAssertEqual(snapshot.author, "Ana")
        XCTAssertNotNil(snapshot.created)
        XCTAssertEqual(snapshot.extraMedia, 2)
        XCTAssertTrue(snapshot.video)
        let live = SharedPostCardContent(post: post(), authorName: "Ana", avatar: nil)
        XCTAssertEqual(live.location, "Lisbon")
        XCTAssertEqual(live.mediaCount, 1)
        XCTAssertTrue(live.ai)
        XCTAssertEqual(live.extraMedia, 0)
    }

    func testShowMoreAfterFourLines() {
        XCTAssertFalse(SharedItems.needsShowMore("Short text"))
        XCTAssertFalse(SharedItems.needsShowMore("a\nb\nc\nd"))
        XCTAssertTrue(SharedItems.needsShowMore("a\nb\nc\nd\ne"))
        XCTAssertTrue(SharedItems.needsShowMore(String(repeating: "word ", count: 40)))
    }
}
