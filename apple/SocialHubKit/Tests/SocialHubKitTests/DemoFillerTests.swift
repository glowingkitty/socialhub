// Demo filler after the real data (web frontend/tests/unit/demo-filler.spec.ts and
// frontend/tests/real/demo-filler.spec.ts).
import XCTest
@testable import SocialHubKit

final class DemoFillerTests: XCTestCase {
    struct Item: Identifiable, Equatable {
        var id: String
        var live = false
        var liked = false
    }

    func testFillerGroupsFollowRealGroupsWithTheirOwnKeys() {
        let now = ListGrouper.demoToday
        let items = [Item(id: "f1"), Item(id: "r1", live: true), Item(id: "f2"), Item(id: "r2", live: true)]
        let groups = DemoFiller.trailing(items, isFiller: { !$0.live }) { list, _ in
            ListGrouper.groupByNewest(list, dateOf: { _ in now }, now: now)
        }
        XCTAssertEqual(groups.map(\.key), ["time:Today", "filler:time:Today"])
        XCTAssertEqual(groups.flatMap { $0.items.map(\.id) }, ["r1", "r2", "f1", "f2"])
        let realOnly = DemoFiller.trailing([Item(id: "r", live: true)], isFiller: { !$0.live }) { list, _ in
            ListGrouper.flatList(list)
        }
        XCTAssertEqual(realOnly.map(\.key), ["all"])
    }

    func testFillerIsAppendedAfterLiveItemsAndKeepsLocalLikes() {
        let samples = [Item(id: "s1"), Item(id: "s2")]
        let kept = [Item(id: "s1", liked: true), Item(id: "old-live", live: true)]
        let live = [Item(id: "l1", live: true)]
        let next = DemoFiller.appended(live: live, samples: samples, kept: kept, isLive: \.live)
        XCTAssertEqual(next.map(\.id), ["l1", "s1", "s2"])
        XCTAssertTrue(next[1].liked)
        XCTAssertEqual(DemoFiller.appended(live: [Item(id: "s1", live: true)], samples: samples, kept: [], isLive: \.live).map(\.id),
                       ["s1", "s2"])
    }

    func testLiveEventsComeFirstThenTheSampleEvents() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let samples = state.events
        var live = samples[0]
        live.id = "live-event"
        live.live = true
        LiveMirror.apply(events: [live], fixtures: samples, to: &state)
        XCTAssertEqual(state.events.map(\.id), ["live-event"] + samples.map(\.id))
        XCTAssertEqual(LiveMirror.persistable(state).events.map(\.id), samples.map(\.id))
        LiveMirror.apply(events: nil, fixtures: samples, to: &state)
        XCTAssertEqual(state.events.map(\.id), samples.map(\.id))
    }

    func testPeopleListShowsFillerAfterRealPeopleInItsOwnGroups() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let grouper = ListGrouper(knownCities: fixtures.knownCities ?? [:])
        let real = Person.live(id: "acct:friend", name: "friend", handle: "friend", connected: true)
        let filler = DemoFiller.asDemoFiller(Array(fixtures.people.prefix(4)))
        let query = PeopleDirectory.Query(filter: .all, interests: [], search: "", sort: .nearby)
        let result = PeopleDirectory.build(available: filler + [real], contacts: [], me: fixtures.me, query: query,
                                           seed: "s", grouper: grouper, guestPreview: true)
        let ids = result.groups.flatMap { $0.items.map(\.person.id) }
        XCTAssertEqual(ids.first, "acct:friend")
        XCTAssertEqual(Set(ids.dropFirst()), Set(filler.map(\.id)))
        XCTAssertTrue(result.groups.dropFirst().allSatisfy { $0.key.hasPrefix("filler:") })
        // Filler has no relationship: never under Following, Met or Close friends.
        var following = filler[0]
        following.following = true
        let followQuery = PeopleDirectory.Query(filter: .following, interests: [], search: "", sort: .nearby)
        let followed = PeopleDirectory.build(available: [following], contacts: [], me: fixtures.me, query: followQuery,
                                             seed: "s", grouper: grouper, guestPreview: true)
        XCTAssertTrue(followed.groups.isEmpty)
    }
}
