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
        XCTAssertEqual(ProfileInfo.metAt(lena), "Neighbourhood Garden")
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

    func testInviteFallsBackToSMSAndShare() {
        let withPhone = SavedContact(id: "c", name: "Mia Lux", phone: "+49 170 1")
        XCTAssertEqual(ContactInvite.target(withPhone).kind, .sms)
        XCTAssertEqual(ContactInvite.messageTarget(withPhone)?.href, "sms:+491701")
        XCTAssertEqual(ContactInvite.target(SavedContact(id: "d", name: "")).kind, .share)
        XCTAssertTrue(ContactInvite.message(firstName: "Mia").hasPrefix("Hi Mia!"))
    }
}
