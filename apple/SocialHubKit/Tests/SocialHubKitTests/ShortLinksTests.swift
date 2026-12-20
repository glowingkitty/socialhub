// Short share links (`/s/<code>`) and "People met here" on a space page: URL building and parsing,
// the demo codes, the fixture backend and the on-device filter. Synthetic data only.
import XCTest
@testable import SocialHubKit

@MainActor
final class ShortLinksTests: XCTestCase {
    final class Holder: DemoStateHolder {
        var state: DemoState
        init(_ state: DemoState) { self.state = state }
    }

    // MARK: Codes and URLs

    func testCodesAreThreeToFifteenLowercaseCharacters() {
        for good in ["abc", "a-b", "k3x9q2", "abcdefghijklmno", "0-9"] { XCTAssertTrue(ShortLinks.isCode(good), good) }
        for bad in ["ab", "abcdefghijklmnop", "ABC", "ab_c", "ab c", "", "äöü"] { XCTAssertFalse(ShortLinks.isCode(bad), bad) }
    }

    func testLinkBuildingAndDisplay() {
        XCTAssertEqual(ShortLinks.url(origin: "https://example.org", code: "k3x9q2"), "https://example.org/s/k3x9q2")
        XCTAssertEqual(ShortLinks.url(origin: "https://example.org/", code: "k3x9q2"), "https://example.org/s/k3x9q2")
        XCTAssertEqual(ShortLinks.display("https://example.org/s/k3x9q2"), "example.org/s/k3x9q2")
        XCTAssertEqual(ShortLinks.display("example.org/s/k3x9q2"), "example.org/s/k3x9q2")
    }

    func testParsingOnlyOpensShortCodesOnKnownHosts() throws {
        let origin = ShareLinks.demoOrigin
        let url = try XCTUnwrap(URL(string: "\(origin)/s/k3x9q2"))
        XCTAssertEqual(ShortLinks.code(url), "k3x9q2")
        XCTAssertEqual(ShortLinks.code("  \(origin)/s/k3x9q2/ "), "k3x9q2")
        XCTAssertNil(ShortLinks.code("https://other.example/s/k3x9q2"))
        XCTAssertNil(ShortLinks.code("\(origin)/s/ab"))
        XCTAssertNil(ShortLinks.code("\(origin)/x/k3x9q2"))
        XCTAssertNil(ShortLinks.code("\(origin)/s/k3x9q2/extra"))
    }

    func testLongPrivatePostTokensAreNotShortCodesAndStillParse() throws {
        let token = ShareLinks.demoToken(postId: "p1")
        let long = "\(ShareLinks.demoOrigin)/s/\(token)#k=sample"
        XCTAssertNil(ShortLinks.code(long))
        XCTAssertEqual(ShareLinks.target(long)?.token, token)
        XCTAssertNil(ShareLinks.target("\(ShareLinks.demoOrigin)/s/k3x9q2"))
    }

    func testServerAnswersAreDecoded() {
        XCTAssertEqual(ShortLinks.code(created: ["code": .string("k3x9q2")]), "k3x9q2")
        XCTAssertNil(ShortLinks.code(created: ["code": .string("NOPE!")]))
        XCTAssertNil(ShortLinks.code(created: [:]))
        XCTAssertEqual(ShortLinks.target(resolved: ["kind": .string("space"), "id": .string("s1")]),
                       ShortLinkTarget(kind: .space, id: "s1"))
        XCTAssertNil(ShortLinks.target(resolved: ["kind": .string("album"), "id": .string("s1")]))
        XCTAssertNil(ShortLinks.target(resolved: ["kind": .string("post"), "id": .string("")]))
        let api = URL(string: "https://api.example.org/v1")!
        XCTAssertEqual(ShortLinks.resolveURL(api: api, code: "k3x9q2").absoluteString, "https://api.example.org/v1/short-links/k3x9q2")
    }

    // MARK: Demo

    func testDemoCodesAreStableValidAndDistinct() {
        let a = ShortLinks.demoCode(kind: .space, id: "space-1")
        XCTAssertEqual(a, ShortLinks.demoCode(kind: .space, id: "space-1"))
        XCTAssertTrue(ShortLinks.isCode(a))
        XCTAssertNotEqual(a, ShortLinks.demoCode(kind: .event, id: "space-1"))
        XCTAssertNotEqual(a, ShortLinks.demoCode(kind: .space, id: "space-2"))
        let items = ["s1", "s2", "s3"].map { ShortLinkTarget(kind: .space, id: $0) }
        XCTAssertEqual(ShortLinks.demoMatch(code: ShortLinks.demoCode(kind: .space, id: "s2"), candidates: items), items[1])
        XCTAssertNil(ShortLinks.demoMatch(code: "zzzzzzzz", candidates: items))
    }

    func testFixtureBackendHandsOutDemoCodes() throws {
        let holder = Holder(DemoState(fixtures: try SocialHubKitTests.fixtures()))
        let backend = FixtureBackend(holder: holder)
        XCTAssertEqual(try backend.shortLinks.shortLinkCode(kind: .post, id: "p1"), ShortLinks.demoCode(kind: .post, id: "p1"))
    }

    func testProfileShortLinkIdsRoundTrip() {
        XCTAssertEqual(PublicProfileShare.shortLinkId("ada"), "~ada")
        XCTAssertEqual(PublicProfileShare.personId(shortLinkId: "~ada"), "ada")
        let live = LiveMirror.personPrefix + "a1b2"
        XCTAssertEqual(PublicProfileShare.shortLinkId(live), "a1b2")
        XCTAssertEqual(PublicProfileShare.personId(shortLinkId: "a1b2"), live)
        XCTAssertNil(PublicProfileShare.personId(shortLinkId: ""))
    }

    // MARK: People met here

    private func person(_ id: String, connected: Bool = true, place: MeetingPlace? = nil, dummy: Bool? = nil) -> Person {
        var value = Person(id: id, name: id.capitalized, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
                           connected: connected, following: false, mutual: 0, interests: [])
        value.meetingPlace = place
        value.dummy = dummy
        return value
    }

    func testOnlyPeopleMetAtThisSpaceAppearNewestFirst() {
        let people = [
            person("ada", place: MeetingPlace(name: "Hall", date: "2026-03-01", spaceId: "s1")),
            person("bo", place: MeetingPlace(name: "Hall", date: "2026-05-10", spaceId: "s1")),
            person("cy", place: MeetingPlace(name: "Elsewhere", date: "2026-05-11", spaceId: "s2")),
            person("di", place: MeetingPlace(name: "Hall", spaceId: "s1")),
            person("ed", connected: false, place: MeetingPlace(name: "Hall", spaceId: "s1")),
            person("fay", place: MeetingPlace(name: "Hall", spaceId: "s1"), dummy: true),
            person("gus"),
        ]
        let found = PeopleMetHere.entries(space: "s1", people: people, contacts: [])
        XCTAssertEqual(found.map(\.id), ["bo", "ada", "di"])
        XCTAssertFalse(found[0].when.isEmpty)
        XCTAssertEqual(found[2].when, "")
    }

    func testMeetingsAtEventsOfTheSpaceAndSavedContactsCount() {
        let people = [person("ada", place: MeetingPlace(name: "Fair", eventId: "e1"))]
        var contact = SavedContact(id: "c1", name: "Robin Example")
        contact.meetingPlace = MeetingPlace(name: "Hall", date: "2026-01", spaceId: "s1")
        var notMet = SavedContact(id: "c2", name: "Imported Only")
        notMet.meetingPlace = MeetingPlace(name: "Hall", spaceId: "s1")
        notMet.notMet = true
        let found = PeopleMetHere.entries(space: "s1", eventSpaces: ["e1": "s1", "e2": "s9"], people: people, contacts: [contact, notMet])
        XCTAssertEqual(Set(found.map(\.id)), ["ada", "contact:c1"])
        XCTAssertEqual(PeopleMetHere.entries(space: "s9", eventSpaces: ["e1": "s1"], people: people, contacts: []).count, 0)
    }
}
