// Profile picture likes, replies and history (docs/specs/profile-picture-history.md): parsing the
// core's list, likes and reply references, the exact copy, the full-screen carousel model, and the
// live ops against the fake core (list, bytes by `picture:<id>`, like, likes, visibility, delete,
// a chat reply and a message request carrying `picture_reply`, Reposition's `same_picture`).
//
// Web counterparts: frontend/src/lib/components/ProfilePictureCarousel.tsx, PictureLikes.tsx,
// frontend/tests/components/profile-picture-history.spec.ts
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class ProfilePicturesTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    static let list: JSONValue = ["pictures": [
        ["id": "pv1", "kind": "private", "current": true, "encrypted": true, "sizes": 3, "ai": false,
         "set_at": 1_780_000_000_000, "retired_at": .null, "likes": 2, "liked": false],
        ["id": "pb1", "kind": "public", "current": true, "encrypted": false, "sizes": 3, "ai": true,
         "set_at": 1_779_000_000_000, "retired_at": .null, "likes": 0, "liked": true],
        ["id": "old1", "kind": "public", "current": false, "encrypted": false, "sizes": 1, "ai": false,
         "set_at": 1_772_323_200_000, "retired_at": 1_779_000_000_000, "likes": 5, "liked": false, "visibility": "everyone"],
        ["id": "old2", "kind": "private", "current": false, "encrypted": true, "sizes": 1, "ai": false,
         "set_at": 1_767_225_600_000, "retired_at": 1_772_323_200_000, "likes": 0, "liked": false, "visibility": "owner"],
        ["id": "", "kind": "public"],
        ["id": "x", "kind": "banner"],
    ]]

    // MARK: Parsing

    func testTheListKeepsTheCoreOrderAndDropsBrokenEntries() throws {
        let pictures = ProfilePicture.list(Self.list)
        XCTAssertEqual(pictures.map(\.id), ["pv1", "pb1", "old1", "old2"])
        let first = pictures[0]
        XCTAssertEqual(first.kind, .private)
        XCTAssertTrue(first.current)
        XCTAssertTrue(first.encrypted)
        XCTAssertEqual(first.likes, 2)
        XCTAssertNil(first.visibility, "visibility only for the owner")
        XCTAssertEqual(first.imageKind, "picture:pv1")
        XCTAssertTrue(pictures[1].ai)
        XCTAssertTrue(pictures[1].liked)
        let past = pictures[2]
        XCTAssertTrue(past.past)
        XCTAssertEqual(past.visibility, .everyone)
        XCTAssertEqual(past.retiredAt, Date(timeIntervalSince1970: 1_779_000_000))
        XCTAssertEqual(past.setAt, Date(timeIntervalSince1970: 1_772_323_200))
        XCTAssertEqual(pictures[3].visibility, .owner)
        XCTAssertEqual(ProfilePicture.list(["pictures": .null]), [])
    }

    func testLikesParseNewestFirstAsTheCoreSendsThem() {
        let likes = ProfilePictureLike.list(["likes": [
            ["account_id": "a2", "username": "mika_42", "at": 1_780_000_000_000],
            ["account_id": "a1", "username": "noa", "at": 1_779_000_000_000],
            ["username": "nobody"],
        ]])
        XCTAssertEqual(likes.map(\.username), ["mika_42", "noa"])
        XCTAssertEqual(likes[0].id, "a2")
        XCTAssertEqual(likes[0].at, Date(timeIntervalSince1970: 1_780_000_000))
    }

    func testAReplyReferenceFollowsTheCoreRule() {
        XCTAssertEqual(PictureReply(wire: ["owner": "acc-1", "picture": "pic_2"]), PictureReply(owner: "acc-1", picture: "pic_2"))
        XCTAssertNil(PictureReply(wire: ["owner": "acc 1", "picture": "p"]), "no spaces")
        XCTAssertNil(PictureReply(wire: ["owner": "a", "picture": .string(String(repeating: "p", count: 65))]), "at most 64")
        XCTAssertNil(PictureReply(wire: ["owner": "", "picture": "p"]))
        XCTAssertNil(PictureReply(wire: .null))
        XCTAssertEqual(PictureReply(owner: "a", picture: "p").wire, ["owner": "a", "picture": "p"])
    }

    func testAChatMessageCarriesItsPictureReply() {
        let flat = ChatMessageDetails(wire: ["picture_reply": ["owner": "p2", "picture": "old1"]], personId: { $0 })
        XCTAssertEqual(flat.pictureReply, PictureReply(owner: "p2", picture: "old1"))
        let nested = ChatMessageDetails(wire: ["body": ["picture_reply": ["owner": "p2", "picture": "old1"]]], personId: { $0 })
        XCTAssertEqual(nested.pictureReply?.picture, "old1")
        XCTAssertNil(ChatMessageDetails(wire: ["text": "Hi"], personId: { $0 }).pictureReply)
    }

    func testAMessageRequestCarriesItsPictureReply() throws {
        let request = try XCTUnwrap(MessageRequest(["id": "r1", "text": "Nice photo", "picture_reply": ["owner": "a1", "picture": "pb1"],
                                                    "person": ["id": "a1", "username": "mika_42"]]))
        XCTAssertEqual(request.pictureReply, PictureReply(owner: "a1", picture: "pb1"))
    }

    // MARK: Copy

    func testTheCopyMatchesTheSpec() {
        XCTAssertEqual(ProfilePictureVisibility.allCases.map(\.label), ["Only me", "People I’ve met", "Everyone"])
        XCTAssertEqual(ProfilePictureVisibility.allCases.map(\.rawValue), ["owner", "met", "everyone"])
        XCTAssertEqual(ProfilePictureCopy.position(1, of: 5), "2 of 5")
        XCTAssertEqual(ProfilePictureCopy.position(0, of: 1), "")
        XCTAssertEqual(ProfilePictureCopy.from(Date(timeIntervalSince1970: 1_772_323_200), timeZone: TimeZone(identifier: "UTC")!),
                       "From March 2026")
        XCTAssertEqual(ProfilePictureCopy.pastTab(3), "Past (3)")
        XCTAssertEqual(ProfilePictureCopy.replying(to: "Ana"), "Replying to Ana’s profile picture")
        XCTAssertEqual(ProfilePictureCopy.repliedToYours, "Replied to your profile picture")
        XCTAssertEqual(ProfilePictureCopy.unavailable, "Profile picture no longer available")
        XCTAssertEqual(ProfilePictureCopy.revealing, "Making it public…")
        XCTAssertEqual(ProfilePictureCopy.likes(1), "1 like")
        XCTAssertEqual(ProfilePictureCopy.likes(4), "4 likes")
        XCTAssertEqual([ProfilePictureCopy.like, ProfilePictureCopy.unlike, ProfilePictureCopy.reply, ProfilePictureCopy.delete,
                        ProfilePictureCopy.previous, ProfilePictureCopy.next],
                       ["Like picture", "Unlike picture", "Reply to picture", "Delete picture", "Previous picture", "Next picture"])
    }

    // MARK: Carousel

    func testTheCarouselStepsThroughThePicturesCurrentFirst() {
        var carousel = ProfilePictureCarousel(pictures: ProfilePicture.list(Self.list))
        XCTAssertEqual(carousel.current?.id, "pv1")
        XCTAssertFalse(carousel.hasPrevious)
        XCTAssertEqual(carousel.position, "1 of 4")
        XCTAssertNil(carousel.fromLabel(), "no date on a current picture")
        carousel.previous()
        XCTAssertEqual(carousel.current?.id, "pv1", "stays at the first")
        carousel.next(); carousel.next()
        XCTAssertEqual(carousel.position, "3 of 4")
        XCTAssertEqual(carousel.fromLabel(timeZone: TimeZone(identifier: "UTC")!), "From March 2026")
        carousel.next()
        XCTAssertFalse(carousel.hasNext)
        carousel.next()
        XCTAssertEqual(carousel.current?.id, "old2", "stays at the last")
        XCTAssertEqual(carousel.past.map(\.id), ["old1", "old2"])
        carousel.select("pb1")
        XCTAssertEqual(carousel.index, 1)
        XCTAssertEqual(ProfilePictureCarousel(pictures: ProfilePicture.list(Self.list), start: "old1").index, 2)
        XCTAssertEqual(ProfilePictureCarousel(pictures: []).position, "")
        XCTAssertNil(ProfilePictureCarousel(pictures: []).current)
    }

    func testLikingMovesTheCountAndTheServerCanCorrectIt() {
        var carousel = ProfilePictureCarousel(pictures: ProfilePicture.list(Self.list))
        carousel.setLiked("pv1", true)
        XCTAssertEqual(carousel.pictures[0].likes, 3)
        XCTAssertTrue(carousel.pictures[0].liked)
        carousel.setLiked("pv1", true)
        XCTAssertEqual(carousel.pictures[0].likes, 3, "liking twice counts once")
        carousel.setLiked("pv1", false)
        XCTAssertEqual(carousel.pictures[0].likes, 2)
        carousel.setLiked("pv1", true, likes: 9)
        XCTAssertEqual(carousel.pictures[0].likes, 9)
        XCTAssertFalse(ProfilePictureCarousel.canLike(own: true, signedIn: true), "not your own")
        XCTAssertFalse(ProfilePictureCarousel.canLike(own: false, signedIn: false), "not as a guest")
        XCTAssertTrue(ProfilePictureCarousel.canLike(own: false, signedIn: true))
    }

    func testVisibilityAndDeleteKeepAPictureOnScreen() {
        var carousel = ProfilePictureCarousel(pictures: ProfilePicture.list(Self.list), start: "old2")
        carousel.setVisibility("old2", .everyone)
        XCTAssertEqual(carousel.current?.visibility, .everyone)
        XCTAssertFalse(carousel.current?.encrypted ?? true, "revealed")
        carousel.remove("old2")
        XCTAssertEqual(carousel.current?.id, "old1", "the last one gone: the previous shows")
        carousel.select("pv1")
        carousel.remove("old1")
        XCTAssertEqual(carousel.current?.id, "pv1", "a later one gone: stays")
        var list = ProfilePicture.list(Self.list)
        list.removeFirst()
        carousel.replace(list)
        XCTAssertEqual(carousel.current?.id, "pb1", "gone after a refresh: the nearest")
        carousel.select("old1")
        carousel.replace(ProfilePicture.list(Self.list))
        XCTAssertEqual(carousel.current?.id, "old1", "a refresh keeps the picture")
    }

    // MARK: Live

    func signedIn() async throws -> LiveSession {
        let defaults = UserDefaults(suiteName: "ProfilePicturesTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in },
                                  profileImageStore: ProfileImageStore())
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        return session
    }

    func testTheLiveOpsUseTheCoreJSON() async throws {
        let live = try await signedIn()
        bridge.profilePictureLists["p2"] = Self.list
        let pictures = try await live.profilePictures(of: "acct:p2")
        XCTAssertEqual(bridge.args(of: "profile_pictures")?["person"], "p2", "the account id, without the app prefix")
        XCTAssertEqual(pictures.count, 4)
        _ = try await live.profilePictures(of: "me")
        XCTAssertEqual(bridge.args(of: "profile_pictures")?["person"], "me")

        let path = await live.profilePictureImage(person: "acct:p2", id: "old1")
        XCTAssertEqual(live.profileImageStore.data(path), Data("p2-picture:old1-large".utf8))
        let again = await live.profilePictureImage(person: "acct:p2", id: "old1")
        XCTAssertEqual(again, path)
        XCTAssertEqual(bridge.ops().filter { $0 == "profile_image" }.count, 1, "cached")

        bridge.profilePictureLikeCount = 6
        let count = try await live.likeProfilePicture("old1", liked: true)
        XCTAssertEqual(count, 6)
        XCTAssertEqual(bridge.args(of: "profile_picture_like"), ["id": "old1", "liked": true])

        bridge.profilePictureLikes = ["likes": [["account_id": "a2", "username": "mika_42", "at": 1]]]
        let likes = try await live.profilePictureLikes("old1")
        XCTAssertEqual(likes.map(\.username), ["mika_42"])

        try await live.setProfilePictureVisibility("old2", .met)
        XCTAssertEqual(bridge.args(of: "profile_picture_visibility"), ["id": "old2", "visibility": "met"])

        let mine = await live.profilePictureImage(person: "me", id: "old2")
        XCTAssertNotNil(mine)
        try await live.deleteProfilePicture("old2")
        XCTAssertEqual(bridge.args(of: "profile_picture_delete"), ["id": "old2"])
        XCTAssertNil(live.profileImageStore.data(mine), "its bytes leave this device")
    }

    func testLikingNeedsAnAccount() async throws {
        let defaults = UserDefaults(suiteName: "ProfilePicturesTests-\(UUID().uuidString)")!
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let live = LiveSession(client: client, profileStore: LocalProfileStore(defaults: defaults), autoPoll: false, sleep: { _ in })
        do {
            try await live.likeProfilePicture("pb1", liked: true)
            XCTFail("a guest can't like")
        } catch {}
        XCTAssertFalse(bridge.ops().contains("profile_picture_like"))
    }

    func testAPictureReplyTravelsWithTheChatMessage() async throws {
        let live = try await signedIn()
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["kind": "direct", "members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        try await live.refreshChats()
        try await live.readChat("c1")
        let reply = PictureReply(owner: "p2", picture: "old1")
        try await live.send("Love this one", in: "c1", pictureReply: reply)
        let args = try XCTUnwrap(bridge.args(of: "chat_send"))
        XCTAssertEqual(args["picture_reply"], ["owner": "p2", "picture": "old1"])
        XCTAssertEqual(args["text"], "Love this one")
        let sent = try XCTUnwrap(live.chat("c1")?.messages.last { $0.authorId == "me" })
        XCTAssertEqual(sent.details?.pictureReply, reply, "the server's copy keeps the quote")
    }

    func testAMessageRequestCanReplyToAPicture() async throws {
        let live = try await signedIn()
        try await live.sendMessageRequest(to: "acct:a1", text: "Great photo", pictureReply: PictureReply(owner: "a1", picture: "pb1"))
        XCTAssertEqual(bridge.args(of: "message_request_send")?["picture_reply"], ["owner": "a1", "picture": "pb1"])
        try await live.sendMessageRequest(to: "acct:a1", text: "Hello")
        XCTAssertEqual(bridge.args(of: "message_request_send")?["picture_reply"], .null)
    }

    func testRepositionKeepsTheSamePicture() async throws {
        let live = try await signedIn()
        let photo = PreparedProfilePicture(small: Data("s".utf8), medium: Data("m".utf8), large: Data("l".utf8), width: 10, height: 10)
        _ = try await live.setProfileImage(.public, photo)
        XCTAssertEqual(bridge.args(of: "profile_image_set")?["same_picture"], .null, "a new picture")
        _ = try await live.setProfileImage(.public, photo, samePicture: true)
        XCTAssertEqual(bridge.args(of: "profile_image_set")?["same_picture"], true, "Reposition")
    }
}
