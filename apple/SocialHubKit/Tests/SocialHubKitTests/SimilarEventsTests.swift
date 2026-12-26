// "Is it one of these?" when publishing an event for everyone: the demo's rules (the same as the server's) and
// the arguments sent to the core and the public endpoint. Fake clock: every check passes `now`.
//
// Web counterpart: frontend/tests/unit/similar-events.spec.ts (similar-events.ts)
import XCTest
@testable import SocialHubKit

final class SimilarEventsTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-12-05T12:00:00Z")!

    private func item(_ id: String, _ title: String, starts: String? = "2026-12-10T18:00:00+01:00", ends: String? = "2026-12-10T21:00:00+01:00",
                      lat: Double? = 52.5132, lon: Double? = 13.4537, audience: ItemAudience? = .everyone, own: Bool? = nil) -> EventItem {
        var event = EventItem(host: nil, hostId: nil, id: id, title: title, venue: "", spaceId: "", date: "", time: "", image: "", description: "",
                              category: "", attendees: [], going: false, address: "", x: 0, y: 0, latitude: lat, longitude: lon)
        event.startsAt = starts; event.endsAt = ends; event.audience = audience; event.own = own
        return event
    }

    private var events: [EventItem] {
        [
            item("walk", "Lantern walk in Friedrichshain"),
            item("supper", "Lantern supper", audience: .met),
            item("mine", "Lantern workshop", own: true),
            item("munich", "Lantern walk Munich", lat: 48.137, lon: 11.575),
            item("later", "Lantern walk again", starts: "2026-12-20T18:00:00+01:00", ends: "2026-12-20T21:00:00+01:00"),
            item("over", "Lantern walk last week", starts: "2026-12-01T18:00:00+01:00", ends: "2026-12-01T21:00:00+01:00"),
            item("sample", "Lantern parade", starts: nil, ends: nil, audience: nil),
        ]
    }

    private func ids(_ query: SimilarEvents.Query) -> [String] {
        SimilarEvents.matches(events, query, now: now).map(\.id)
    }

    func testWordsAreLowercaseLongEnoughAndNoStopwords() {
        XCTAssertEqual(SimilarEvents.words("The Lantern-walk and the LANTERN fun"), ["lantern", "walk", "fun"])
        XCTAssertFalse(SimilarEvents.shouldSearch("la"))
        XCTAssertFalse(SimilarEvents.shouldSearch("the and"))
        XCTAssertTrue(SimilarEvents.shouldSearch("Lan"))
    }

    func testOnlyAnEventForEveryoneIsCompared() {
        for audience in ItemAudience.allCases where audience != .everyone {
            XCTAssertNil(SimilarEvents.query(title: "Lantern walk", audience: audience, startsAt: "2026-12-10T19:00:00+01:00"), audience.rawValue)
        }
        XCTAssertEqual(SimilarEvents.query(title: " Lantern walk ", audience: .everyone), .init(title: "Lantern walk"))
        XCTAssertNil(SimilarEvents.query(title: "la", audience: .everyone))
    }

    func testPublishingNeverWaitsForASlowSearch() async {
        let found = [item("walk", "Lantern walk")]
        let quick = await SimilarEvents.inTime(5) { found }
        XCTAssertEqual(quick, found)
        let began = Date()
        let slow = await SimilarEvents.inTime(0.05) { try? await Task.sleep(for: .seconds(30)); return found }
        XCTAssertEqual(slow, [])
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
        XCTAssertLessThanOrEqual(SimilarEvents.wait, 2)
    }

    func testCancellingStopsTheSearch() async {
        let stopped = expectation(description: "search stopped")
        let search = Task {
            await SimilarEvents.inTime(30) {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { stopped.fulfill() }
                return []
            }
        }
        try? await Task.sleep(for: .milliseconds(50))
        search.cancel()
        let found = await search.value
        XCTAssertEqual(found, [])
        await fulfillment(of: [stopped], timeout: 5)
    }

    /// The title of a private event goes nowhere: the app searches in one place only, while
    /// publishing, with a query that exists for everyone's events alone.
    func testTheAppSearchesOnlyWhilePublishing() throws {
        var apple = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { apple.deleteLastPathComponent() }
        let sources = apple.appendingPathComponent("SocialHub/Sources")
        var calls: [String] = []
        for case let file as URL in try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            calls += Array(repeating: file.lastPathComponent, count: text.components(separatedBy: "model.similarEvents(").count - 1)
        }
        XCTAssertEqual(calls, ["EventForm.swift"])
        let form = try String(contentsOf: sources.appendingPathComponent("Features/Events/EventForm.swift"), encoding: .utf8)
        XCTAssertFalse(form.contains("SimilarEvents.Query("), "only SimilarEvents.query decides, by audience")
        XCTAssertEqual(form.components(separatedBy: "mayPublish(").count - 1, 2, "declared once, called once: in submit")
    }

    func testTitleOnlyFindsPublicEventsOfOthersThatAreNotOver() {
        let found = ids(.init(title: "Lantern walk Munich"))
        XCTAssertEqual(found.first, "munich")
        XCTAssertTrue(Set(["walk", "later", "sample"]).isSubset(of: Set(found)))
        XCTAssertFalse(found.contains("supper") || found.contains("mine") || found.contains("over"))
    }

    func testDateAndPlaceNarrowItToTheSameDayNearbyAndAtMostFive() {
        XCTAssertEqual(ids(.init(title: "lantern", startsAt: "2026-12-10T19:00:00+01:00", latE6: 52_515_000, lonE6: 13_450_000)), ["walk", "sample"])
        let many = (0..<8).map { item("m\($0)", "Lantern \($0)") }
        XCTAssertEqual(SimilarEvents.matches(many, .init(title: "lantern"), now: now).count, 5)
    }

    func testOnlineEventsNeverMatchAChosenPlace() {
        var online = item("online", "Lantern talk")
        online.body = EventBody(title: "Lantern talk", text: "", startsAt: "", endsAt: "", timezone: "UTC", online: ItemLink(url: "https://example.org"))
        XCTAssertEqual(SimilarEvents.matches([online], .init(title: "lantern"), now: now).map(\.id), ["online"])
        XCTAssertEqual(SimilarEvents.matches([online], .init(title: "lantern", latE6: 52_515_000, lonE6: 13_450_000), now: now), [])
    }

    func testCoreArgumentsAndPublicQuery() {
        let query = SimilarEvents.Query(title: "lantern walk", startsAt: "2026-12-10T19:00:00+01:00", latE6: 52_515_000, lonE6: 13_450_000)
        XCTAssertEqual(query.args["title"].text, "lantern walk")
        XCTAssertEqual(query.args["starts_at"].text, "2026-12-10T19:00:00+01:00")
        XCTAssertEqual(query.queryItems.map(\.name), ["q", "starts_at", "lat_e6", "lon_e6"])
        XCTAssertEqual(SimilarEvents.Query(title: "lantern").queryItems.map(\.name), ["q"])
        let url = query.publicURL(URL(string: "https://api.example.org/api")!)!.absoluteString
        XCTAssertTrue(url.hasPrefix("https://api.example.org/api/public/events/similar?q=lantern%20walk&starts_at=2026-12-10T19:00:00%2B01:00"), url)
    }
}
