// Invite links and connection requests (docs/specs/invite-links.md): the link format (build and
// parse), the visitor's error lines, request rows with their sealed introduction (intro/via), the
// request cards' swipe decision and tilt, their wording, the demo's requesters, the share
// screen's sizes, and the live ops against the fake core.
//
// Web counterparts: frontend/tests/unit (invite-link parsing), frontend/tests/components/request-cards.spec.ts,
// frontend/tests/flows/invite-links.spec.ts (fit at 390×664 and up)
import XCTest
@testable import SocialHubKit

final class InviteLinksTests: XCTestCase {
    let token = String(repeating: "A", count: 21) + "_-" + String(repeating: "z", count: 20)
    let fingerprint = String(repeating: "0a", count: 32)

    // MARK: Link format

    func testURLBuildAndParseRoundTrip() throws {
        let link = InviteLink(token: token, fingerprint: fingerprint, name: "Ari B & Co")
        let url = InviteLinks.url(link, origin: "https://socialhub.glowingkitty.com/")
        XCTAssertEqual(url, "https://socialhub.glowingkitty.com/i/\(token)#f=\(fingerprint)&n=Ari+B+%26+Co")
        XCTAssertEqual(InviteLinks.parse(url), link)
        let contactLink = InviteLink(token: token, fingerprint: fingerprint, name: "Ari B & Co", forContact: true)
        let contactURL = InviteLinks.url(contactLink, origin: ShareLinks.liveOrigin)
        XCTAssertTrue(contactURL.hasSuffix("&a=1"))
        XCTAssertEqual(InviteLinks.parse(contactURL), contactLink)

        // No name: no `n`.
        let bare = InviteLinks.url(InviteLink(token: token, fingerprint: fingerprint, name: "  "), origin: "https://example.org")
        XCTAssertEqual(bare, "https://example.org/i/\(token)#f=\(fingerprint)")
        XCTAssertEqual(InviteLinks.formEncode("Zoë*-._ /"), "Zo%C3%AB*-._+%2F")
    }

    func testParseMirrorsTheWeb() {
        XCTAssertEqual(InviteLinks.parse(path: "/i/\(token)/", fragment: "f=\(fingerprint)")?.name, "")
        XCTAssertNil(InviteLinks.parse(path: "/i/\(token)", fragment: nil), "no fingerprint")
        XCTAssertNil(InviteLinks.parse(path: "/i/\(token)", fragment: "f=\(fingerprint.uppercased())"), "lower-case hex only")
        XCTAssertNil(InviteLinks.parse(path: "/i/short", fragment: "f=\(fingerprint)"))
        XCTAssertNil(InviteLinks.parse(path: "/s/\(token)", fragment: "f=\(fingerprint)"))
        XCTAssertNil(InviteLinks.parse(path: "/i/\(token)/x", fragment: "f=\(fingerprint)"))
        // Control characters go, the name is trimmed and at most 60 characters.
        let long = String(repeating: "x", count: 70)
        XCTAssertEqual(InviteLinks.parse(path: "/i/\(token)", fragment: "#f=\(fingerprint)&n=%20Ari%0A%01+")?.name, "Ari")
        XCTAssertEqual(InviteLinks.parse(path: "/i/\(token)", fragment: "f=\(fingerprint)&n=\(long)")?.name.count, 60)
        // Only SocialHub web hosts.
        XCTAssertNil(InviteLinks.parse("https://example.org/i/\(token)#f=\(fingerprint)"))
        XCTAssertNotNil(InviteLinks.parse("https://socialhub-ui-demo.vercel.app/i/\(token)#f=\(fingerprint)"))
    }

    func testDemoLinkAndCopy() {
        let link = InviteLinks.demoLink(version: 2, name: "Marco")
        XCTAssertEqual(link.token.count, 43)
        XCTAssertTrue(link.token.hasPrefix("demo") && link.token.hasSuffix("02"))
        XCTAssertNotNil(InviteLinks.parse(path: "/i/\(link.token)", fragment: "f=\(link.fingerprint)"))
        XCTAssertEqual(InviteLinks.resetMessage(expiry: nil),
                       "The link you shared stops working right away. Requests people already sent stay in People. Links work for 7 days.")
        XCTAssertTrue(InviteLinks.resetMessage(expiry: "7 Dec 2026").hasSuffix("Your current link works until 7 Dec 2026."))
    }

    func testVisitorErrorsAndSheetCopy() {
        XCTAssertEqual(InviteLinks.errorMessage(code: "invite_link_unavailable", name: "Ari"),
                       "This invite link has expired or was reset. Ask Ari for a new one, or scan their code when you meet.")
        XCTAssertEqual(InviteLinks.errorMessage(code: "own_invite_link", name: "Ari"), "This is your own invite link. Send it to people you’ve met.")
        XCTAssertEqual(InviteLinks.errorMessage(code: "verification_failed", name: "Ari"),
                       "This link doesn’t match the person it names. Ask them to send it again.")
        XCTAssertEqual(InviteLinks.errorMessage(code: "invite_link_rate_limited", name: "Ari"), "Too many requests right now. Try again later.")
        XCTAssertNil(InviteLinks.errorMessage(code: "transport_failed", name: "Ari"))
        let named = InviteLinks.SheetCopy(linkName: "Ari")
        XCTAssertEqual(named.invited, "Ari invited you to connect")
        XCTAssertEqual(named.signUp, "Sign up to send Ari a connection request. Ari decides whether you’ve met.")
        XCTAssertEqual(named.sent, "Ari will see it in People. You’re connected once Ari confirms you’ve met.")
        let anonymous = InviteLinks.SheetCopy(linkName: "")
        XCTAssertEqual(anonymous.invited, "Someone invited you to connect")
        XCTAssertEqual(anonymous.signUp, "Sign up to send them a connection request. They decide whether you’ve met.")
        XCTAssertEqual(anonymous.sent, "They’ll see it in People. You’re connected once they confirms you’ve met.")
    }

    // MARK: Request cards

    func testSwipeDecisionThresholdsAndTilt() {
        XCTAssertEqual(RequestSwipe.decide(distance: 97, velocity: 0), .accept)
        XCTAssertEqual(RequestSwipe.decide(distance: -97, velocity: 0), .reject)
        XCTAssertNil(RequestSwipe.decide(distance: 96, velocity: 0.1), "exactly 96 springs back")
        XCTAssertEqual(RequestSwipe.decide(distance: 31, velocity: 0.7), .accept, "a fast flick")
        XCTAssertEqual(RequestSwipe.decide(distance: -31, velocity: -0.7), .reject)
        XCTAssertNil(RequestSwipe.decide(distance: 29, velocity: 2), "a flick needs 30 pt")
        XCTAssertNil(RequestSwipe.decide(distance: 60, velocity: 0.5))
        XCTAssertEqual(RequestSwipe.tilt(offset: 100), 7, accuracy: 0.0001)
        XCTAssertEqual(RequestSwipe.tilt(offset: 520), 14)
        XCTAssertEqual(RequestSwipe.tilt(offset: -520), -14)
        XCTAssertEqual(RequestSwipe.lean(offset: 41), .accept)
        XCTAssertEqual(RequestSwipe.lean(offset: -41), .reject)
        XCTAssertNil(RequestSwipe.lean(offset: 40))
    }

    func testRequestWording() {
        XCTAssertNil(RequestCopy.more(0))
        XCTAssertEqual(RequestCopy.more(1), "1 more request")
        XCTAssertEqual(RequestCopy.more(2), "2 more requests")
        XCTAssertEqual(RequestCopy.pending(1), "1 person says you’ve met")
        XCTAssertEqual(RequestCopy.pending(2), "2 people say you’ve met")
        XCTAssertEqual(RequestCopy.via("link"), "Through your invite link")
        XCTAssertEqual(RequestCopy.via("qr"), "Scanned your code")
        XCTAssertEqual(RequestCopy.via(nil), "Sent you a request")
        XCTAssertEqual(RequestCopy.acceptLabel("Ari"), "We’ve met: accept Ari")
        XCTAssertEqual(RequestCopy.rejectLabel("Ari"), "Reject Ari")
        XCTAssertEqual(RequestCopy.undoLabel("Ari"), "Undo reject: Ari")
        XCTAssertEqual(RequestCopy.rejected("Ari"), "Rejected Ari. You can undo this in Settings.")
        XCTAssertEqual(EmailSettings(connectionRequests: true, nativeApp: true).note,
                       "The SocialHub app on your iPhone, iPad or Mac notifies you, so no emails are sent.")
    }

    func testDemoRequestersPendingAndRejected() throws {
        let people = try SocialHubKitTests.fixtures().people
        let pending = DemoRequests.pending(people: people, dismissed: [])
        XCTAssertEqual(pending.map(\.personId), DemoRequests.requesters.filter { id in people.contains { $0.id == id && !$0.connected } })
        XCTAssertTrue(pending.allSatisfy { $0.via == "link" && $0.id.hasPrefix("demo-request-") })
        let rejected = DemoRequests.rejected(people: people, dismissed: ["sofia"])
        XCTAssertEqual(rejected.map(\.personId), ["sofia"])
        XCTAssertFalse(DemoRequests.pending(people: people, dismissed: ["sofia"]).contains { $0.personId == "sofia" })
        XCTAssertEqual(DemoRequests.personId(ofRequest: "demo-request-amina"), "amina")
    }

    // MARK: Share screen sizes

    func testShareScreenFitsEveryHeight() {
        // iPhone SE (568 − chrome), 390×664 (the web's smallest checked), a tall phone, iPad, a Mac window.
        for height in [520.0, 568, 664, 844, 1024, 760] {
            for (canInvite, live, pending) in [(true, true, true), (false, true, false), (true, false, true), (false, false, false)] {
                let wide = height == 760 || height == 1024
                let layout = ShareLayout.compute(height: height, wide: wide, canInvite: canInvite, live: live, pending: pending)
                XCTAssertTrue(ShareLayout.qrRange.contains(layout.qr))
                XCTAssertTrue(ShareLayout.portraitRange.contains(layout.portrait))
                if layout.qr > ShareLayout.qrRange.lowerBound, layout.portrait > ShareLayout.portraitRange.lowerBound {
                    XCTAssertLessThanOrEqual(layout.columnHeight(canInvite: canInvite, live: live), height + 0.001,
                                             "fits at \(height) invite \(canInvite) live \(live) pending \(pending)")
                }
            }
        }
        // Tall screens cap at 236 / 170; the photo is smaller than the code.
        let tall = ShareLayout.compute(height: 1200, wide: false, canInvite: true, live: true, pending: false)
        XCTAssertEqual(tall.qr, 236)
        XCTAssertEqual(tall.portrait, 170)
        let phone = ShareLayout.compute(height: 664, wide: false, canInvite: true, live: true, pending: true)
        XCTAssertEqual(phone.top, 664 * 0.087, accuracy: 0.001)
        XCTAssertEqual(phone.bottom, 86)
        XCTAssertLessThan(phone.portrait, phone.qr)
    }
}

// MARK: Live ops

@MainActor
final class LiveInvitesTests: XCTestCase {
    func signedIn() async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveInvitesTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        return (session, bridge)
    }

    func testRequestRowsCarryTheIntroductionAndVia() async throws {
        let (session, bridge) = try await signedIn()
        let photo = Data([0xff, 0xd8, 0xff, 0xe0]).base64EncodedString()
        bridge.requests = [
            ["id": "r1", "direction": "incoming", "sender": ["id": "p1", "username": "ari_b"], "via": "link",
             "intro": ["name": "Ari", "photo": ["mime": "image/jpeg", "data": .string(photo)]]],
            ["id": "r2", "direction": "incoming", "sender": ["id": "p2", "username": "noa"], "via": "qr", "intro": .null],
            ["id": "r3", "direction": "incoming", "sender": ["id": "p3", "username": "sam"]],
        ]
        await session.poll()
        XCTAssertEqual(session.incoming.map(\.name), ["Ari", "noa", "sam"])
        XCTAssertEqual(session.incoming[0].photo, Data([0xff, 0xd8, 0xff, 0xe0]))
        XCTAssertEqual(session.incoming.map(\.via), ["link", "qr", nil])
        XCTAssertNil(session.incoming[1].photo)
        XCTAssertEqual(session.badgeCount, 3)
    }

    func testSilentRejectRestoreAndRejectedList() async throws {
        let (session, bridge) = try await signedIn()
        bridge.requests = [["id": "r1", "direction": "incoming", "sender": ["id": "p1", "username": "ari_b"], "intro": ["name": "Ari"]]]
        await session.poll()
        try await session.rejectRequest("r1")
        XCTAssertTrue(session.incoming.isEmpty)
        XCTAssertEqual(bridge.args(of: "connection_reject")?["id"], "r1")
        let rejected = try await session.rejectedRequests()
        XCTAssertEqual(rejected.map(\.name), ["Ari"])
        XCTAssertEqual(bridge.args(of: "connection_requests")?["rejected"], .bool(true))
        try await session.restoreRequest("r1")
        XCTAssertEqual(session.incoming.map(\.id), ["r1"])
    }

    func testInviteLinkInspectSendEmailAndAlertToken() async throws {
        let (session, bridge) = try await signedIn()
        XCTAssertTrue(session.invitesAvailable)
        let link = try await session.inviteLink()
        XCTAssertTrue(link.url.hasPrefix("https://socialhub.glowingkitty.com/i/tok1"))
        XCTAssertTrue(link.url.hasSuffix("#f=\(String(repeating: "ab", count: 32))&n=Ari+B"))
        XCTAssertEqual(link.expiresAt, "2026-12-07T10:00:00Z")
        let reset = try await session.inviteLink(reset: true)
        XCTAssertTrue(reset.url.contains("/i/tok2"))
        XCTAssertEqual(bridge.args(of: "invite_link")?["reset"], .bool(true))

        let received = InviteLink(token: String(repeating: "B", count: 43), fingerprint: String(repeating: "cd", count: 32), name: "Noa")
        let found = try await session.inspectInvite(received)
        XCTAssertEqual(found, InviteInspection(personId: "acct:p7", connected: false, pending: false))
        XCTAssertEqual(bridge.args(of: "invite_link_inspect")?["fingerprint"], .string(received.fingerprint))
        try await session.sendInviteRequest(received)
        XCTAssertEqual(bridge.args(of: "invite_link_request")?["token"], .string(received.token))

        let email = try await session.emailSettings()
        XCTAssertEqual(email, EmailSettings(connectionRequests: true, nativeApp: false))
        let off = try await session.setEmailSettings(connectionRequests: false)
        XCTAssertEqual(off, EmailSettings(connectionRequests: false, nativeApp: false))
        try await session.registerAlertToken("00ff", platform: "ios", environment: "sandbox")
        XCTAssertEqual(bridge.args(of: "alert_token"), ["token": "00ff", "platform": "ios", "environment": "sandbox"])
        let registered = try await session.emailSettings()
        XCTAssertTrue(registered.nativeApp, "a registered Apple device stops request emails")

        bridge.failing["invite_link_inspect"] = "404: invite_link_unavailable"
        do {
            _ = try await session.inspectInvite(received)
            XCTFail("expected invite_link_unavailable")
        } catch {
            XCTAssertNotNil(InviteLinks.errorMessage(code: CoreErrors.code(error), name: "Noa"))
        }
    }
}
