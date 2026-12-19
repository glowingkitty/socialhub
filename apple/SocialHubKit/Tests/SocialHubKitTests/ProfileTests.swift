// Profile rules: header lines, tab order, share link, start chat, contact invites.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx, components/ProfileHeader.tsx,
// components/ShareProfile.tsx, frontend/src/lib/invite.ts, frontend/src/lib/demo.ts (startChat)
import XCTest
@testable import SocialHubKit

final class ProfileTests: XCTestCase {
    func person(_ id: String, name: String, connected: Bool = true) -> Person {
        Person(id: id, name: name, handle: id, location: "Berlin", tagline: "", about: "", avatar: "/images/\(id).jpg",
               cover: "", connected: connected, following: false, mutual: 0, interests: [], currentCity: nil,
               homeCity: "Hamburg", country: "Germany", closeFriend: nil, privateName: nil, contacts: nil,
               homeAddress: nil, meetingPlace: MeetingPlace(name: "Neighbourhood Garden"))
    }

    func testHeaderLines() {
        let lena = person("lena", name: "Lena Berg")
        XCTAssertEqual(ProfileInfo.livesIn(lena), "Hamburg, Germany")
        XCTAssertEqual(ProfileInfo.metAt(lena), "You met at Neighbourhood Garden", "the place, worded like the web profile")
        XCTAssertNil(ProfileInfo.metAt(person("x", name: "X", connected: false)))
        XCTAssertEqual(ProfileInfo.firstName(lena.name), "Lena")
        XCTAssertEqual(ProfileInfo.initials("Lena Berg"), "LB")
        XCTAssertEqual(ProfileInfo.relation(lena), .met)
    }

    func testTabOrder() {
        XCTAssertEqual(ProfileTab.order(contact: false, wide: false).first, .posts)
        XCTAssertEqual(ProfileTab.order(contact: true, wide: false).first, .aboutMe)
        XCTAssertEqual(ProfileTab.order(contact: false, wide: true, hasMutuals: true).last, .bothMet)
    }

    /// Web ProfilePage: "We both have met" only when there are real mutual connections.
    func testMutualTabIsLeftOutWithoutMutualsAndTheTabFallsBack() {
        XCTAssertFalse(ProfileTab.order(contact: false, wide: false).contains(.bothMet))
        XCTAssertFalse(ProfileTab.order(contact: true, wide: true).contains(.bothMet))
        XCTAssertEqual(ProfileTab.order(contact: false, wide: false, hasMutuals: true),
                       [.posts, .aboutMe, .bothMet, .events, .projects])
        let tabs = ProfileTab.order(contact: false, wide: false)
        XCTAssertEqual(ProfileTab.shown(.bothMet, in: tabs), .posts)
        XCTAssertEqual(ProfileTab.shown(.events, in: tabs), .events)
    }

    func testFillerIsNeverShownAsMet() {
        var filler = person("lena", name: "Lena Berg")
        filler.dummy = true
        XCTAssertNil(ProfileInfo.metAt(filler))
        XCTAssertFalse(CircleOrder.isMet(filler))
    }

    func testProfileEventsAreHostedOrJoined() throws {
        let data = Data(#"{"id":"nearby","title":"Nearby","venue":"","spaceId":"","date":"","time":"","image":"","description":"","category":"","attendees":[],"going":false,"address":"","x":0,"y":0}"#.utf8)
        let nearby = try JSONDecoder().decode(EventItem.self, from: data)
        var hosted = nearby
        hosted.id = "hosted"
        hosted.hostId = "me"
        var pending = nearby
        pending.id = "pending"
        pending.going = true
        pending.rsvp = EventRsvp(mine: .going, approval: .pending)
        var joined = nearby
        joined.id = "joined"
        joined.going = true
        joined.rsvp = EventRsvp(mine: .going, connectionsGoing: [ItemPerson(id: "lena", name: "Lena")])
        let events = [nearby, hosted, pending, joined]
        XCTAssertEqual(ProfileInfo.events(of: person("me", name: "Alex"), in: events, own: true).map(\.id),
                       ["hosted", "joined"])
        XCTAssertEqual(ProfileInfo.events(of: person("lena", name: "Lena"), in: events, own: false).map(\.id),
                       ["joined"])
    }

    func testMetShareRequiresEveryRecipientToBeAMutualConnection() {
        var author = person("author", name: "Author")
        author.mutualIds = ["mutual", "unknown"]
        let mutual = person("mutual", name: "Mutual")
        let unconnected = person("unknown", name: "Unknown", connected: false)
        let chats = [
            Conversation(id: "mutual", personIds: ["mutual"], title: "Mutual", unread: 0, messages: []),
            Conversation(id: "group", personIds: ["mutual", "unknown"], title: "Mixed group", unread: 0, messages: [])
        ]
        XCTAssertEqual(ShareRecipients.eligible(chats, audience: .met, own: false, author: author,
                                                people: [author, mutual, unconnected]).map(\.id), ["mutual"])
        XCTAssertTrue(ShareRecipients.eligible(chats, audience: .met, own: false, author: nil,
                                              people: [mutual]).isEmpty)
        XCTAssertEqual(ShareRecipients.eligible(chats, audience: .everyone, own: false, author: author,
                                               people: [mutual]).count, 2)
    }

    func testShareURL() {
        let preset = SharePreset(id: "default", name: "Default", displayName: "Alex Makes", channels: ["Public profile"], color: "#ae5136")
        XCTAssertEqual(ProfileShare.url(personId: "me", palette: "terracotta", preset: preset),
                       "https://socialhub-ui-demo.vercel.app/?palette=terracotta&preset=default&name=Alex+Makes#profile")
        XCTAssertEqual(ProfileShare.url(personId: "lena", palette: "lagoon", preset: nil),
                       "https://socialhub-ui-demo.vercel.app/?palette=lagoon&person=lena&panel=profile%3Alena#people")
    }

    func testStartChatCreatesOnce() {
        var chats: [Conversation] = []
        let lena = person("lena", name: "Lena")
        XCTAssertEqual(ProfileChat.start(with: lena, in: &chats), "lena")
        XCTAssertEqual(ProfileChat.start(with: lena, in: &chats), "lena")
        XCTAssertEqual(chats.count, 1)
    }

    func testMessageFallsBackToSMS() {
        let withPhone = SavedContact(id: "c", name: "Mia Lux", phone: "+49 170 1")
        XCTAssertEqual(ContactInvite.messageTarget(withPhone)?.href, "sms:+491701")
        XCTAssertNil(ContactInvite.messageTarget(SavedContact(id: "d", name: "")))
    }

    /// Reorder → Message target: the leftmost way to reach them wins (web invite.spec.ts).
    func testOwnersOrderDecidesTheMessageTarget() throws {
        let signal = try XCTUnwrap(ContactLinks.parse("https://signal.me/#eu/opaque-example")).linkedAccount(id: "s", addedAt: "2026-11-21T00:00:00Z", via: "typed")
        let instagram = try XCTUnwrap(ContactLinks.parse("https://www.instagram.com/robin.demo/")).linkedAccount(id: "i", addedAt: "2026-11-21T00:00:00Z", via: "typed")
        var contact = SavedContact(id: "c", name: "Robin", phone: "+49 151 2345678", accounts: [signal, instagram])
        XCTAssertEqual(ContactInvite.messageTarget(contact)?.kind, .signal)
        contact.messengerOrder = ["instagram", "signal"]
        XCTAssertEqual(ContactInvite.messageTarget(contact)?.kind, .instagram)
        XCTAssertEqual(ContactReach.messageTarget(for: contact, order: contact.messengerOrder)?.key, "instagram")
        contact.messengerOrder = ["phone"]
        XCTAssertEqual(ContactInvite.messageTarget(contact)?.kind, .sms)
        XCTAssertEqual(ContactReach.messageTarget(for: contact, order: contact.messengerOrder)?.key, "sms")
        // The profile icons follow the same order.
        contact.messengerOrder = ["instagram"]
        XCTAssertEqual(PrivateMessengers.entries(contact).first?.field, .instagram)
        let moved = PrivateMessengers.withOrder(ContactDraft(contact: contact), PrivateMessengers.entries(contact).reversed())
        XCTAssertEqual(moved.messengerOrder?.first, "phone")
    }

    /// Invite fills the text in where the deep link can, otherwise it is copied (web invite.spec.ts).
    func testInviteFillsTextWhereTheMessengerAllows() throws {
        let whatsapp = try XCTUnwrap(ContactLinks.parse("https://wa.me/4915123456789")).linkedAccount(id: "w", addedAt: "2026-11-21T00:00:00Z", via: "typed")
        var contact = SavedContact(id: "c", name: "Robin", phone: "+49 151 2345678", accounts: [whatsapp])
        contact.email = "robin@example.org"
        let text = "Hi! Join me: https://socialhub.example/invite/x?a=1&b=2"
        let target = try XCTUnwrap(ContactInvite.messageTarget(contact))
        let url = ContactInvite.inviteURL(for: target, text: text)
        XCTAssertTrue(url.prefilled)
        XCTAssertTrue(url.href.hasPrefix("https://wa.me/4915123456789?text=Hi!%20Join%20me:"))
        XCTAssertTrue(url.href.contains("%26b%3D2"))
        contact.messengerOrder = ["phone"]
        let sms = ContactInvite.inviteURL(for: try XCTUnwrap(ContactInvite.messageTarget(contact)), text: text)
        XCTAssertTrue(sms.prefilled)
        XCTAssertTrue(sms.href.hasPrefix("sms:+491512345678"))
        XCTAssertTrue(sms.href.contains("body="))
        contact.messengerOrder = ["email"]
        let email = try XCTUnwrap(ContactInvite.messageTarget(contact))
        XCTAssertEqual(email.kind, .email)
        XCTAssertTrue(ContactInvite.inviteURL(for: email, text: text).href.hasPrefix("mailto:robin@example.org?subject=&body="))
        contact.accounts = [try XCTUnwrap(ContactLinks.parse("https://signal.me/#eu/opaque-example")).linkedAccount(id: "s", addedAt: "2026-11-21T00:00:00Z", via: "typed")]
        contact.messengerOrder = ["signal"]
        let signal = ContactInvite.inviteURL(for: try XCTUnwrap(ContactInvite.messageTarget(contact)), text: text)
        XCTAssertFalse(signal.prefilled)
        XCTAssertFalse(signal.href.contains("text="))
    }
}
