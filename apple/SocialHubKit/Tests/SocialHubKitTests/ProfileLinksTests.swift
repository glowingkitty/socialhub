// Profile links (docs/specs/profile-links.md): the link format (build and parse, old `/i/` links),
// the inspect request (code in the body only) and its answer, the visitor's error lines, the copy,
// and the live ops against the fake core: your link and its reset, a guest starting a chat (the
// device registers first; no connection is made), an account starting one, and sharing the
// private profile.
//
// Web counterparts: frontend/tests/unit (profile-link parsing), frontend/tests/real/profile-links.spec.ts
import XCTest
@testable import SocialHubKit

final class ProfileLinksTests: XCTestCase {
    let code = String(repeating: "A", count: 21) + "_-" + String(repeating: "z", count: 20)
    let fingerprint = String(repeating: "0a", count: 32)

    func testURLBuildAndParseRoundTrip() {
        let url = ProfileLinks.url(id: "abc_12", code: code, fingerprint: fingerprint, origin: "https://socialhub.glowingkitty.com/")
        XCTAssertEqual(url, "https://socialhub.glowingkitty.com/u/abc_12#c=\(code)&f=\(fingerprint)")
        XCTAssertEqual(ProfileLinks.parse(url), ProfileLink(ownerId: "abc_12", code: code, fingerprint: fingerprint))
        // No fingerprint: still a link (the server's answer is trusted then).
        XCTAssertEqual(ProfileLinks.parse(path: "/u/abc_12/", fragment: "c=\(code)"), ProfileLink(ownerId: "abc_12", code: code, fingerprint: ""))
        // A bad fingerprint is dropped, not the link.
        XCTAssertEqual(ProfileLinks.parse(path: "/u/abc", fragment: "c=\(code)&f=XYZ")?.fingerprint, "")
    }

    func testParseMirrorsTheWeb() {
        // Without the code it is a plain profile share (PublicProfileShare), not a profile link.
        XCTAssertNil(ProfileLinks.parse(path: "/u/abc", fragment: nil))
        XCTAssertNil(ProfileLinks.parse(path: "/u/abc", fragment: "c=short"))
        XCTAssertNil(ProfileLinks.parse(path: "/u/~amina", fragment: "c=\(code)"), "demo ids are not owners")
        XCTAssertNil(ProfileLinks.parse(path: "/u/abc/x", fragment: "c=\(code)"))
        // Old personal invite links lead to the same profile; contact invites (`a=1`) don't.
        XCTAssertEqual(ProfileLinks.parse(path: "/i/\(code)", fragment: "f=\(fingerprint)&n=Ari"),
                       ProfileLink(ownerId: nil, code: code, fingerprint: fingerprint))
        XCTAssertNil(ProfileLinks.parse(path: "/i/\(code)", fragment: "f=\(fingerprint)&a=1"))
        // Only SocialHub web hosts.
        XCTAssertNil(ProfileLinks.parse("https://example.org/u/abc#c=\(code)"))
        XCTAssertNotNil(ProfileLinks.parse("https://socialhub-ui-demo.vercel.app/u/abc#c=\(code)"))
    }

    func testLinkBelongsToItsOwnerInEitherViewerMode() {
        let link = ProfileLink(ownerId: "abc", code: code, fingerprint: "")
        XCTAssertTrue(link.belongs(to: "acct:abc"))
        XCTAssertTrue(link.belongs(to: PublicPreviewAPI.personPrefix + "abc"))
        XCTAssertFalse(link.belongs(to: "acct:abd"))
        XCTAssertFalse(link.belongs(to: "abc"), "demo ids never match a live link")
        XCTAssertFalse(ProfileLink(ownerId: nil, code: code, fingerprint: "").belongs(to: "acct:abc"))
    }

    func testInspectSendsTheCodeOnlyInTheBody() throws {
        let api = URL(string: "https://socialhub-api.example.org/api")!
        let request = ProfileLinks.inspectRequest(api: api, link: ProfileLink(ownerId: "abc", code: code, fingerprint: fingerprint))
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://socialhub-api.example.org/api/profile-links/inspect")
        XCTAssertFalse(request.url!.absoluteString.contains(code))
        let body = try JSONDecoder().decode(JSONValue.self, from: try XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, ["token": .string(code), "owner_id": "abc"])

        let answer = Data(#"{"owner_id":"abc","own":false,"profile":{"id":"abc","username":"marco","name":"Marco","message_requests":false}}"#.utf8)
        let opened = try ProfileLinks.decodeInspect(answer, status: 200)
        XCTAssertEqual(opened.ownerId, "abc")
        XCTAssertEqual(opened.profile?.name, "Marco")
        XCTAssertFalse(opened.own)
        XCTAssertThrowsError(try ProfileLinks.decodeInspect(Data(#"{"detail":"profile_link_unavailable"}"#.utf8), status: 404)) { error in
            XCTAssertEqual(ProfileLinks.problem(CoreErrors.code(error)), "This link doesn’t work anymore. Ask them for their current profile link.")
        }
    }

    func testVisitorProblemsAndCopy() {
        XCTAssertEqual(ProfileLinks.problem("409: own_profile_link"), "This is your own profile link. Share it with people you want to hear from.")
        XCTAssertEqual(ProfileLinks.problem("verification_failed"), "This link doesn’t match the person it names. Ask them to send it again.")
        XCTAssertEqual(ProfileLinks.problem("429: profile_link_busy"), "They’re getting a lot of new messages right now. Try again later.")
        XCTAssertEqual(ProfileLinks.problem("429: profile_link_rate_limited"), "Too many new chats right now. Try again later.")
        XCTAssertEqual(ProfileLinks.problem("transport_failed"), "Couldn’t open this profile link. Try again.")
        XCTAssertTrue(ProfileLinks.isFinal("404: profile_link_unavailable"))
        XCTAssertFalse(ProfileLinks.isFinal("429: profile_link_rate_limited"))
        XCTAssertEqual(ProfileLinks.Sheet.title("Marco"), "Message Marco")
        XCTAssertEqual(ProfileLinks.ChatTop.owner("Anna"), "Anna wrote via your profile link. You haven’t met in person.")
        XCTAssertTrue(ProfileLinks.ChatTop.metBody("Anna").hasPrefix("Only if you really have. Anna gets a request to confirm."))
        XCTAssertEqual(ProfileLinks.ChatTop.waiting("Anna"), "Waiting for Anna to confirm")
        XCTAssertTrue(ProfileLinks.ChatTop.guestIntro.contains("end-to-end encrypted"))
        XCTAssertTrue(ProfileLinks.demoURL(version: 2).hasPrefix("https://socialhub.example/u/~me#c=demo"))
    }
}

@MainActor
final class LiveProfileLinksTests: XCTestCase {
    let code = String(repeating: "B", count: 43)

    func session(signedIn: Bool) async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveProfileLinksTests-\(UUID().uuidString)")!)
        store.accept(name: "anna")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        if signedIn { try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456") }
        return (session, bridge)
    }

    func testOwnLinkAndReset() async throws {
        let (session, bridge) = try await session(signedIn: true)
        XCTAssertTrue(session.profileLinksAvailable)
        let link = try await session.profileLink()
        XCTAssertTrue(link.hasPrefix("https://socialhub.glowingkitty.com/u/me1#c=cod1"))
        XCTAssertTrue(link.hasSuffix("&f=\(String(repeating: "ab", count: 32))"))
        let again = try await session.profileLink()
        XCTAssertEqual(again, link, "stable: the same link every time")
        let reset = try await session.profileLink(reset: true)
        XCTAssertTrue(reset.contains("#c=cod2"))
        XCTAssertEqual(bridge.args(of: "profile_link")?["reset"], .bool(true))
    }

    func testAGuestStartsAChatWithoutMeeting() async throws {
        let (session, bridge) = try await session(signedIn: false)
        XCTAssertFalse(session.profileLinksAvailable, "guests have no link of their own")
        let link = ProfileLink(ownerId: "o1", code: code, fingerprint: String(repeating: "cd", count: 32))
        let id = try await session.profileLinkChat(link, personId: PublicPreviewAPI.personPrefix + "o1")
        XCTAssertEqual(id, "link-chat-o1")
        let ops = bridge.ops()
        XCTAssertLessThan(try XCTUnwrap(ops.firstIndex(of: "guest_connect")), try XCTUnwrap(ops.firstIndex(of: "profile_link_chat")),
                          "the device registers first")
        XCTAssertEqual(bridge.args(of: "profile_link_chat"),
                       ["code": .string(code), "owner_id": "o1", "fingerprint": .string(link.fingerprint), "existing": ""])
        XCTAssertEqual(session.chat(id)?.link, "sent")
        XCTAssertEqual(session.chat(id)?.personIds, ["acct:o1"])
        XCTAssertFalse(ops.contains("connection_accept"), "a link chat never connects anyone")
        // Again: the same chat is reopened.
        _ = try await session.profileLinkChat(link, personId: "acct:o1")
        XCTAssertEqual(bridge.args(of: "profile_link_chat")?["existing"], .string(id))
    }

    func testWeveMetSendsTheNormalMetRequest() async throws {
        let (session, bridge) = try await session(signedIn: true)
        try await session.profileLinkMet("acct:g7")
        XCTAssertEqual(bridge.args(of: "profile_link_met"), ["peer_id": "g7"])
        XCTAssertNil(bridge.args(of: "share_private_profile"))
    }
}
