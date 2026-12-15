// Contact invites and connection requests (docs/specs/invite-links.md): the link format (build and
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

    func testContactInviteBuildAndParseRoundTrip() throws {
        let link = InviteLink(token: token, fingerprint: fingerprint, forContact: true)
        let url = InviteLinks.url(link, origin: "https://socialhub.glowingkitty.com/")
        // No private name in the link (owner, 6 Dec 2026).
        XCTAssertEqual(url, "https://socialhub.glowingkitty.com/i#f=\(fingerprint)&a=1&t=\(token)")
        XCTAssertEqual(InviteLinks.parse(url), link)
        // A name in an older link is ignored.
        XCTAssertEqual(InviteLinks.parse("https://socialhub.glowingkitty.com/i/\(token)#f=\(fingerprint)&n=Ari&a=1"), link)
        // Without `a=1` it is a (personal) profile link now, not a contact invite.
        XCTAssertNil(InviteLinks.parse("https://socialhub.glowingkitty.com/i/\(token)#f=\(fingerprint)&n=Ari"))
        XCTAssertEqual(InviteLinks.formEncode("Zoë*-._ /"), "Zo%C3%AB*-._+%2F")
    }

    func testParseMirrorsTheWeb() {
        XCTAssertEqual(InviteLinks.parse(path: "/i/\(token)/", fragment: "f=\(fingerprint)&a=1")?.token, token)
        XCTAssertNil(InviteLinks.parse(path: "/i/\(token)", fragment: "a=1"), "no fingerprint")
        XCTAssertNil(InviteLinks.parse(path: "/i/\(token)", fragment: "f=\(fingerprint.uppercased())&a=1"), "lower-case hex only")
        XCTAssertNil(InviteLinks.parse(path: "/i/short", fragment: "f=\(fingerprint)&a=1"))
        XCTAssertNil(InviteLinks.parse(path: "/i/\(token)/x", fragment: "f=\(fingerprint)&a=1"))
        XCTAssertEqual(InviteLinks.parse(path: "/i/\(token)", fragment: "#f=\(fingerprint)&n=%20Ari%0A%01+&a=1")?.fingerprint, fingerprint)
        XCTAssertNil(InviteLinks.parse("https://example.org/i/\(token)#f=\(fingerprint)&a=1"))
        XCTAssertNotNil(InviteLinks.parse("https://socialhub-ui-demo.vercel.app/i/\(token)#f=\(fingerprint)&a=1"))
    }

    func testContactInviteCopy() {
        XCTAssertEqual(InviteLinks.invited, "You’re invited to SocialHub")
        XCTAssertEqual(InviteLinks.signUp, "Create an account to connect with the person who sent you this invite.")
        XCTAssertEqual(InviteLinks.connected, "Their name and photo are in People now.")
        XCTAssertEqual(InviteLinks.errorMessage(code: "404: invite_link_unavailable"),
                       "This invite has been used, revoked, or has expired. Ask for a new one.")
        XCTAssertEqual(InviteLinks.errorMessage(code: "verification_failed"),
                       "This invite doesn’t match the person it names. Ask them to send it again.")
        XCTAssertNil(InviteLinks.errorMessage(code: "transport_failed"))
    }

    func testImportedContactInviteChoicesKeepContactDataOutOfTheMessage() throws {
        let signal = try XCTUnwrap(ContactLinks.parse("https://signal.me/#p/+12025550129"))
        let account = LinkedAccount(id: "signal", platform: .signal, kind: signal.kind, raw: signal.raw,
                                    href: signal.href, label: signal.label, phone: signal.phone, addedAt: "", via: "typed")
        let contact = SavedContact(id: "imported", name: "Robin Imported", phone: "+49 151 5550101",
                                   accounts: [account])
        let choices = ContactInvite.choices(contact, link: ContactInvite.demoLink)
        XCTAssertEqual(choices.map(\.kind), [.whatsapp, .signal, .sms, .share])
        XCTAssertTrue(choices[0].prefilled)
        XCTAssertEqual(choices[0].href?.components(separatedBy: "?").first, "https://wa.me/491515550101")
        XCTAssertTrue(choices[0].href?.contains("?text=") == true)
        XCTAssertEqual(choices[1].href, "https://signal.me/#p/+12025550129")
        XCTAssertFalse(choices[1].prefilled)
        XCTAssertEqual(choices[2].href, "sms:+491515550101")
        XCTAssertFalse(choices[2].prefilled)
        for choice in choices {
            XCTAssertFalse(choice.copyText.contains("Robin Imported"))
            XCTAssertFalse(choice.copyText.contains("5550101"))
        }
        XCTAssertEqual(ContactInvite.choices(SavedContact(id: "blank", name: ""), link: ContactInvite.demoLink).map(\.kind), [.share])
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
        XCTAssertEqual(RequestCopy.title, "Says you’ve met")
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
        XCTAssertTrue(pending.allSatisfy { $0.via == "qr" && $0.id.hasPrefix("demo-request-") })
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

    func testEmailSettingsAndAlertToken() async throws {
        let (session, bridge) = try await signedIn()
        XCTAssertTrue(session.invitesAvailable)
        let email = try await session.emailSettings()
        XCTAssertEqual(email, EmailSettings(connectionRequests: true, nativeApp: false))
        let off = try await session.setEmailSettings(connectionRequests: false)
        XCTAssertEqual(off, EmailSettings(connectionRequests: false, nativeApp: false))
        try await session.registerAlertToken("00ff", platform: "ios", environment: "sandbox")
        XCTAssertEqual(bridge.args(of: "alert_token"), ["token": "00ff", "platform": "ios", "environment": "sandbox"])
        let registered = try await session.emailSettings()
        XCTAssertTrue(registered.nativeApp, "a registered Apple device stops request emails")
    }
}
