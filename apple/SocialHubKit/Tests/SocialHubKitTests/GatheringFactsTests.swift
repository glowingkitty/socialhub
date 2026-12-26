import XCTest
@testable import SocialHubKit

final class GatheringFactsTests: XCTestCase {
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "GatheringFactsTests-\(UUID().uuidString)")!)
    }

    private func event(startsAt: String? = nil, going: Bool = false) -> EventItem {
        var item = EventItem(host: nil, hostId: nil, id: "e", title: "Repair evening", venue: "c-base", spaceId: "", date: "Fri, Oct 23",
                             time: "18:00–21:00", image: "", description: "", category: "", attendees: [], going: going, address: "",
                             x: 0, y: 0)
        item.startsAt = startsAt
        return item
    }

    private func space(category: String = "Library", distance: String = "2.1 km away", rating: String = "4.8 · 213 ratings") -> SpaceItem {
        SpaceItem(id: "s", title: "Reading room", distance: distance, rating: rating, image: "", description: "", category: category,
                  visitors: [], saved: false, address: "", hours: "", x: 0, y: 0)
    }

    func testAnEventShowsItsDateItsStartAndItsPlace() {
        let facts = GatheringFacts.event(event(startsAt: "2026-12-31T23:30:00Z"), names: [], timeZone: berlin)
        guard case .date(let month, let day, let label) = facts.tile else { return XCTFail("no date") }
        XCTAssertEqual(month, "Jan")
        XCTAssertEqual(day, "1")
        XCTAssertTrue(label.contains("2027"), label)
        XCTAssertEqual(facts.meta, "00:30 · c-base")
        XCTAssertEqual(facts.people, L10n.Events.beFirst)
        XCTAssertTrue(facts.spoken.hasSuffix("00:30 · c-base, \(L10n.Events.beFirst)"), facts.spoken)
    }

    func testAWrittenDateCountsWithoutAnExactOne() {
        let facts = GatheringFacts.event(event(), names: ["Lena Vogt", "Noah", "Amina"])
        guard case .date(_, let day, _) = facts.tile else { return XCTFail("no date") }
        XCTAssertEqual(day, "23")
        XCTAssertEqual(facts.meta, "18:00 · c-base")
        XCTAssertEqual(facts.people, "Lena +2")
    }

    func testGoingCancelledAndNoDate() {
        XCTAssertEqual(GatheringFacts.event(event(going: true), names: []).people, L10n.Events.youreGoing)
        XCTAssertEqual(GatheringFacts.event(event(going: true), names: ["Lena Vogt"]).people, "Lena")
        var item = event()
        item.date = ""
        item.cancelled = true
        let facts = GatheringFacts.event(item, names: [])
        XCTAssertEqual(facts.tile, .noDate)
        XCTAssertEqual(facts.meta, L10n.Events.cancelled)
        XCTAssertTrue(facts.cancelled)
    }

    func testASpaceShowsItsStarsTypeAndDistance() {
        let facts = GatheringFacts.space(space(), names: [])
        XCTAssertEqual(facts.tile, .stars("4.8", label: "4.8 · 213 ratings"))
        XCTAssertEqual(facts.meta, "Library · 2.1 km")
        XCTAssertEqual(facts.people, L10n.Spaces.nextPlace)
    }

    func testARealSpaceOnlyCountsSaves() {
        let facts = GatheringFacts.space(space(category: "Hackerspace", distance: "Berlin", rating: "3 saved"), names: [])
        XCTAssertEqual(facts.tile, .place)
        XCTAssertEqual(facts.meta, "Hackerspace · Berlin")
        XCTAssertNil(SpaceFacts.stars("4.85"))
        XCTAssertNil(SpaceFacts.distance("Berlin"))
        XCTAssertEqual(SpaceFacts.distance("850 m"), "850 m")
    }

    func testListingsNameTheirSourceInsteadOfPeople() {
        var listed = event()
        listed.listingSource = ListingSource(name: "Open calendar", url: "https://example.org")
        XCTAssertEqual(GatheringFacts.event(listed, names: ["Lena"]).people, "Open calendar")
        var place = space()
        place.listingSource = ListingSource(name: "Open calendar", url: "https://example.org")
        XCTAssertEqual(GatheringFacts.space(place, names: ["Lena"]).people, L10n.Places.spaceListing)
    }

    func testSpaceTypes() {
        XCTAssertEqual(SpaceType.of(" library "), .library)
        XCTAssertEqual(SpaceType.stored("community CAFÉ"), "Community café")
        XCTAssertEqual(SpaceType.stored("Queer centre"), "Queer centre")
        XCTAssertEqual(SpaceType.label("Queer centre"), "Queer centre")
        XCTAssertTrue(SpaceType.matches("Hackerspace", ["Makerspace"]))
        XCTAssertTrue(SpaceType.matches("xHain hack & makespace", ["Makerspace"]))
        XCTAssertFalse(SpaceType.matches("Library", ["Makerspace"]))
        XCTAssertTrue(SpaceType.matches("Anything", []))
        XCTAssertEqual(Set(SpaceType.allCases.map(\.label)).count, 8)
    }

    func testGroupIcons() {
        let icons: [String: LucideIcon] = ["mine": .calendarCheck, "interested": .star, "saved": .bookmark, "city:berlin": .mapPin,
                                           "other:Around the world": .globe, "circle-c:unplaced": .globe, "time:This week": .calendar]
        for (key, icon) in icons { XCTAssertEqual(RefinedIcons.groupIcon(key: key), icon, key) }
    }
}

final class RefinedListLayoutTests: XCTestCase {
    func testColumnsAndMapByWidth() {
        let phone = RefinedListLayout(width: 390, beside: false)
        let tablet = RefinedListLayout(width: 834, beside: false)
        let laptop = RefinedListLayout(width: 1440, beside: false)
        XCTAssertEqual([phone, tablet, laptop].map(\.columns), [1, 2, 3])
        XCTAssertEqual([phone, tablet, laptop].map(\.mapHeight), [250, 300, 330])
        XCTAssertEqual([phone, tablet, laptop].map(\.gutter), [16, 24, 80])
    }

    func testBesideAnOpenItemThereIsOneColumnWithLowPictures() {
        let column = RefinedListLayout(width: 1440, beside: true)
        XCTAssertEqual(column.columns, 1)
        XCTAssertEqual(column.mapHeight, 220)
        XCTAssertEqual(column.pictureHeight, 130)
    }
}
