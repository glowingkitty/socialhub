import XCTest
@testable import SocialHubKit

final class WatchNavigationTests: XCTestCase {
    func testSectionsAndActionsFollowTheWatchFrames() {
        XCTAssertEqual(WatchTab.allCases.map(\.title), ["People", "Posts", "Events", "Spaces", "Chats", "Search"])
        XCTAssertEqual(WatchTab.people.actions, [.filter, .cards, .add])
        XCTAssertEqual(WatchTab.posts.actions, [.filter, .add])
        XCTAssertEqual(WatchTab.chats.actions, [.filter, .add])
        XCTAssertEqual(WatchTab.events.actions, [.filter])
        XCTAssertEqual(WatchTab.spaces.actions, [.filter])
        XCTAssertEqual(WatchTab.search.actions, [])
        XCTAssertEqual(WatchAction.add.label(for: .people), "Add contact")
        XCTAssertEqual(WatchTab.peopleTitle(city: "Berlin"), "People nearby in Berlin")
    }

    func testCrownAndSwipeMoveOneSectionAtATime() {
        XCTAssertEqual(WatchNavigation.index(crown: 2.4, count: 6), 2)
        XCTAssertEqual(WatchNavigation.index(crown: -3, count: 6), 0)
        XCTAssertEqual(WatchNavigation.index(crown: 9, count: 6), 5)
        XCTAssertEqual(WatchNavigation.index(after: -40, from: 1, count: 6), 2)
        XCTAssertEqual(WatchNavigation.index(after: 45, from: 1, count: 6), 0)
        XCTAssertEqual(WatchNavigation.index(after: -10, from: 3, count: 6), 3)
        XCTAssertEqual(WatchNavigation.index(after: -400, from: 4, count: 6), 5)
        XCTAssertGreaterThanOrEqual(WatchNavigation.autoOpenDelay, 1)
        XCTAssertLessThanOrEqual(WatchNavigation.autoOpenDelay, 2)
    }

    func testShortPlaceAndLink() {
        XCTAssertEqual(WatchNavigation.shortPlace("xHain, Berlin"), "xHain, Ber…")
        XCTAssertEqual(WatchNavigation.shortPlace("Berlin"), "Berlin")
        XCTAssertNil(WatchNavigation.shortPlace("  "))
        XCTAssertEqual(WatchNavigation.displayLink("https://socialhub.com/#9j3g4"), "socialhub.com/#9j3g4")
        XCTAssertEqual(WatchNavigation.displayLink("https://socialhub.com/connect#c=v1.abcdefghijklmnop").count, 26)
    }
}
