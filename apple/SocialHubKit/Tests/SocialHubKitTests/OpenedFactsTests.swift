import XCTest
@testable import SocialHubKit

final class OpenedFactsTests: XCTestCase {
    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "OpenedFactsTests-\(UUID().uuidString)")!)
    }

    private func event(_ id: String = "e", space: String = "s", host: String? = "h", startsAt: String? = nil) -> EventItem {
        var item = EventItem(host: nil, hostId: host, id: id, title: "Repair evening", venue: "c-base", spaceId: space, date: "Fri, Oct 23",
                             time: "18:00–21:00", image: "", description: "", category: "", attendees: [], going: false, address: "",
                             x: 0, y: 0)
        item.startsAt = startsAt
        return item
    }

    private func space(rating: String, distance: String) -> SpaceItem {
        var item = SpaceItem(id: "s", title: "Reading room", distance: distance, rating: rating, image: "", description: "", category: "Library",
                             visitors: [], saved: false, address: "", hours: "", x: 0, y: 0)
        item.city = "Berlin"
        return item
    }

    func testTheSectionsAnEventHas() {
        let plain = OpenedFacts.sections(event(), familiar: [], interested: [], sessions: false, photos: false, more: false)
        XCTAssertEqual(plain, [.about, .people, .place])
        let full = OpenedFacts.sections(event(), familiar: ["Lena"], interested: [], sessions: true, photos: true, more: true)
        XCTAssertEqual(full, [.schedule, .about, .people, .place, .pictures, .more])
    }

    func testAListingHasPeopleOnlyWhenYouKnowSomebody() {
        var listing = event()
        listing.listingSource = ListingSource(name: "City calendar", url: "https://example.org")
        XCTAssertFalse(OpenedFacts.sections(listing, familiar: [], interested: [], sessions: false, photos: false, more: false).contains(.people))
        XCTAssertTrue(OpenedFacts.sections(listing, familiar: [], interested: ["Noah"], sessions: false, photos: false, more: false).contains(.people))
    }

    func testAnOnlineEventHasNoPlace() {
        var online = event()
        var body = EventBody(title: "Repair evening", text: "", startsAt: "2026-10-23T16:00:00Z", endsAt: "2026-10-23T19:00:00Z", timezone: "Europe/Berlin")
        body.online = ItemLink(url: "https://example.org/room")
        online.body = body
        XCTAssertFalse(OpenedFacts.sections(online, familiar: [], interested: [], sessions: false, photos: false, more: false).contains(.place))
    }

    func testWhoYouKnowThere() {
        XCTAssertEqual(OpenedFacts.friends(going: ["Lena Vogt", "Noah"], interested: ["Amina"]), L10n.Events.friendsGoing(count: 2))
        XCTAssertEqual(OpenedFacts.friends(going: ["Lena Vogt"], interested: []), "Lena is going")
        XCTAssertEqual(OpenedFacts.friends(going: [], interested: ["Lena Vogt", "Noah"]), L10n.Events.metInterestedMore(count: 1, name: "Lena"))
        XCTAssertEqual(OpenedFacts.friends(going: [], interested: []), "")
    }

    func testTheOthersAreCountedWithoutYouAndTheOnesYouKnow() {
        var item = event()
        XCTAssertNil(OpenedFacts.going(item, familiar: 2))
        item.rsvp = EventRsvp(going: 8)
        item.going = true
        XCTAssertEqual(OpenedFacts.going(item, familiar: 2), L10n.Events.knownAndOthers(others: 5, known: "2"))
        XCTAssertEqual(OpenedFacts.going(item, familiar: 0), ItemCopy.summary(item.rsvp))
        item.rsvp = EventRsvp(going: 1)
        XCTAssertEqual(OpenedFacts.going(item, familiar: 1), L10n.Events.knownAndOthers(others: 0, known: "1"))
    }

    func testDateAndTime() {
        var item = event()
        XCTAssertTrue(OpenedFacts.date(item).contains("23"), OpenedFacts.date(item))
        XCTAssertEqual(OpenedFacts.time(item), "18:00 – 21:00")
        item.date = "23–25 October"
        XCTAssertEqual(OpenedFacts.date(item), "23–25 October")
    }

    func testMoreEventsAreTheOnesToComeAtTheSamePlaceOrByTheSameHost() {
        let now = ItemDates.date("2026-10-01T00:00:00Z")!
        var session = event("session", startsAt: "2026-10-05T10:00:00Z")
        session.parentEventId = "conference"
        let all = [
            event(), event("late", startsAt: "2026-11-02T10:00:00Z"), event("host", space: "other", startsAt: "2026-10-04T10:00:00Z"),
            event("past", startsAt: "2026-09-01T10:00:00Z"), event("elsewhere", space: "other", host: "somebody", startsAt: "2026-10-04T10:00:00Z"), session,
        ]
        XCTAssertEqual(OpenedFacts.more(event(), in: all, now: now).map(\.id), ["host", "late"])
        XCTAssertEqual(OpenedFacts.more(event("alone", space: "", host: nil), in: all, now: now), [])
        let many = (0..<9).map { event("e\($0)", startsAt: "2026-10-1\($0)T10:00:00Z") }
        XCTAssertEqual(OpenedFacts.more(event(), in: many, now: now).count, 6)
    }

    func testWhatIsWrittenBesideASpacesStars() {
        XCTAssertEqual(OpenedFacts.about(space(rating: "4.8 · 213 ratings", distance: "2.1 km away")), "Library")
        XCTAssertEqual(OpenedFacts.about(space(rating: "3 saved", distance: "Berlin")), "3 saved · Library · Berlin")
        XCTAssertEqual(OpenedFacts.about(space(rating: "0 saved", distance: "")), "Library · Berlin")
    }

    func testASpaceShowsPicturesOnlyWhenItHasSome() {
        XCTAssertEqual(SpaceSection.of(photos: false), [.events, .about, .people, .communities])
        XCTAssertEqual(SpaceSection.of(photos: true), SpaceSection.allCases)
    }
}
