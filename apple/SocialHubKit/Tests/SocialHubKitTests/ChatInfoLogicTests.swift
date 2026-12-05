// Chat info (ChatInfoLogic) and profile Share (ProfileShare): the same cases as the web.
// Web counterparts: frontend/src/lib/chat-info.ts, frontend/src/lib/profile-share.ts,
// frontend/tests/flows/chat-info.spec.ts
import XCTest
@testable import SocialHubKit

final class ChatInfoLogicTests: XCTestCase {
    private func message(_ id: String, _ text: String = "", author: String = "me", media: [ChatMedia.Kind] = []) -> Message {
        Message(id: id, authorId: author, text: text, time: "12:0\(id.count)",
                media: media.isEmpty ? nil : media.map { ChatMedia(kind: $0, width: 10, height: 10) })
    }

    private func chat(_ messages: [Message]) -> Conversation {
        Conversation(id: "c", personIds: ["lena"], title: "Lena Example", unread: 0, messages: messages)
    }

    func testTabsAndEmptyCopy() {
        XCTAssertEqual(ChatInfoLogic.tabs.map(\.label), ["Media", "Files", "Voice messages", "Links"])
        XCTAssertEqual(ChatInfoTab.media.empty.title, "No photos or videos yet")
        XCTAssertEqual(ChatInfoTab.links.empty.body, "Links you send each other in this chat show up here.")
        XCTAssertEqual(ChatInfoTab.files.empty.title, "No files yet")
        XCTAssertEqual(ChatInfoTab.voice.empty.title, "No voice messages yet")
    }

    func testLinksInTextWwwPunctuationAndBrackets() {
        XCTAssertEqual(ChatInfoLogic.linksIn("Look at https://example.org/menu and www.example.com/map."),
                       ["https://example.org/menu", "https://www.example.com/map"])
        XCTAssertEqual(ChatInfoLogic.linksIn("(see https://example.org/a), ok!"), ["https://example.org/a"])
        XCTAssertEqual(ChatInfoLogic.linksIn("Wiki: https://en.example.org/wiki/Foo_(bar)."), ["https://en.example.org/wiki/Foo_(bar)"])
        XCTAssertEqual(ChatInfoLogic.linksIn("Link: \"https://example.org/q?x=1\" and ‘https://example.org/b’."), ["https://example.org/q?x=1", "https://example.org/b"])
        XCTAssertEqual(ChatInfoLogic.linksIn("WWW.Example.com"), ["https://WWW.Example.com"])
        XCTAssertEqual(ChatInfoLogic.linksIn("no links here, ftp://x.org"), [])
    }

    func testLinksNewestFirstDedupedPerMessageAndFiltered() {
        var deleted = message("d", "https://deleted.example.org")
        deleted.details = ChatMessageDetails()
        deleted.details?.deleted = true
        var timed = message("t", "https://timed.example.org")
        timed.details = ChatMessageDetails()
        timed.details?.expiry = ChatMediaExpiry(policy: .once, status: .unopened)
        var call = message("k", "https://call.example.org")
        call.call = CallRecord(outcome: .completed, seconds: 3, outgoing: true)
        let system = Message(id: "s", authorId: "me", text: "https://system.example.org", time: "", system: GroupEvent(type: .renamed))
        let links = ChatInfoLogic.links(chat([
            message("1", "First https://example.org/one and again https://example.org/one"),
            deleted, timed, call, system,
            message("2", "Then www.example.com/two, and https://www.example.com/two", author: "lena"),
        ]))
        XCTAssertEqual(links.map(\.href), ["https://www.example.com/two", "https://example.org/one"])
        XCTAssertEqual(links.map(\.host), ["example.com", "example.org"])
        XCTAssertEqual(links.first?.initial, "E")
        XCTAssertEqual(links.first?.message.id, "2")
    }

    func testItemsSplitByKindNewestFirst() {
        var timed = message("t", media: [.image])
        timed.details = ChatMessageDetails()
        timed.details?.expiry = ChatMediaExpiry(policy: .timed(10), status: .opened)
        let items = ChatInfoLogic.items(chat([
            message("1", media: [.image, .video]),
            message("2", media: [.audio]),
            timed,
            message("3", author: "lena", media: [.file, .image]),
        ]))
        XCTAssertEqual(items.media.map { $0.id }, ["3:1", "1:1", "1:0"])
        XCTAssertEqual(items.files.map { $0.id }, ["3:0"])
        XCTAssertEqual(items.voice.map { $0.id }, ["2:0"])
        XCTAssertEqual(ChatInfoLogic.counts(chat([message("1", "www.example.org", media: [.image])])),
                       [.media: 1, .files: 0, .voice: 0, .links: 1])
    }

    func testCopy() {
        XCTAssertEqual(ChatInfoLogic.firstName("  Lena Example "), "Lena")
        XCTAssertEqual(ChatInfoLogic.blockQuestion("Lena"), "Block Lena?")
        XCTAssertTrue(ChatInfoLogic.blockBody("Lena").contains("They won’t be told."))
        XCTAssertEqual(ChatInfoLogic.blockedNote("Lena"), "You blocked Lena. You can’t message or call each other.")
        XCTAssertEqual(ChatInfoLogic.meta(message("1"), name: { _ in "Lena Example" }), "You · 12:01")
        XCTAssertEqual(ChatInfoLogic.meta(message("1", author: "lena"), name: { _ in "Lena Example" }), "Lena · 12:01")
        XCTAssertEqual(BlockedPeople.removing("a", from: ["a", "b"]), ["b"])
        XCTAssertEqual(BlockedPeopleCopy.unblocked("Lena"), "Lena is unblocked. You aren’t connected again; you can send a new “We’ve met”.")
    }
}

final class PublicProfileShareTests: XCTestCase {
    private func person(_ id: String, handle: String = "lena", publicDirectory: Bool? = nil, dummy: Bool? = nil) -> Person {
        var value = Person(id: id, name: "Lena Example", handle: handle, location: "", tagline: "", about: "", avatar: "", cover: "",
                           connected: true, following: false, mutual: 0, interests: [], closeFriend: nil)
        value.publicDirectory = publicDirectory
        value.dummy = dummy
        return value
    }

    func testWhoCanBeShared() {
        XCTAssertTrue(PublicProfileShare.canShare(person("lena")))
        XCTAssertFalse(PublicProfileShare.canShare(person("lena"), viewerIsGuest: true))
        XCTAssertFalse(PublicProfileShare.canShare(person("me")))
        XCTAssertFalse(PublicProfileShare.canShare(person("lena", dummy: true)))
        XCTAssertFalse(PublicProfileShare.canShare(person("lena", handle: "")))
        XCTAssertFalse(PublicProfileShare.canShare(person("contact:1")))
        XCTAssertFalse(PublicProfileShare.canShare(person("acct:abc")))
        XCTAssertFalse(PublicProfileShare.canShare(person("acct:abc", publicDirectory: false)))
        XCTAssertTrue(PublicProfileShare.canShare(person("acct:abc", publicDirectory: true)))
        XCTAssertFalse(PublicProfileShare.canShare(nil))
    }

    func testLinkCarriesOnlyTheAccountId() {
        let demo = PublicProfileShare.url("lena", origin: ShareLinks.demoOrigin)
        XCTAssertEqual(demo, "https://socialhub-ui-demo.vercel.app/u/~lena")
        let account = PublicProfileShare.url("acct:0f3a-77", origin: ShareLinks.liveOrigin + "/")
        XCTAssertEqual(account, "https://socialhub.glowingkitty.com/u/0f3a-77")
        for link in [demo, account] {
            XCTAssertNil(link.range(of: #"#|k=|token|key"#, options: [.regularExpression, .caseInsensitive]), link)
        }
    }

    func testLinksOpenTheProfile() throws {
        XCTAssertEqual(PublicProfileShare.personId(path: "/u/~lena"), "lena")
        XCTAssertEqual(PublicProfileShare.personId(path: "/u/0f3a-77/"), "acct:0f3a-77")
        XCTAssertNil(PublicProfileShare.personId(path: "/u/"))
        XCTAssertNil(PublicProfileShare.personId(path: "/p/abc"))
        XCTAssertNil(PublicProfileShare.personId(path: "/u/a/b"))
        XCTAssertEqual(PublicProfileShare.personId(try XCTUnwrap(URL(string: "https://socialhub.glowingkitty.com/u/0f3a-77"))), "acct:0f3a-77")
        XCTAssertNil(PublicProfileShare.personId(try XCTUnwrap(URL(string: "https://example.org/u/0f3a-77"))))
        XCTAssertEqual(PublicProfileShare.title("Lena"), "Share Lena’s profile")
    }
}
