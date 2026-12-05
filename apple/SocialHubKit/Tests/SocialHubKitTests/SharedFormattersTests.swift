import Foundation
import XCTest
@testable import SocialHubKit

/// Formatters are built once and shared: building them per row hung the main thread on an iPhone.
final class SharedFormattersTests: XCTestCase {
    func testParsesWithAndWithoutFractionalSeconds() throws {
        let plain = try XCTUnwrap(SharedFormatters.parseISO("2026-12-05T14:00:00+01:00"))
        XCTAssertEqual(SharedFormatters.parseISO("2026-12-05T13:00:00.000Z"), plain)
        XCTAssertEqual(SharedFormatters.isoSeconds(plain), "2026-12-05T13:00:00Z")
        XCTAssertEqual(SharedFormatters.isoMilliseconds(plain), "2026-12-05T13:00:00.000Z")
        XCTAssertEqual(SharedFormatters.isoDay(plain), "2026-12-05")
        XCTAssertNil(SharedFormatters.parseISO("yesterday"))
        XCTAssertNil(SharedFormatters.parseISO("yesterday"), "a remembered failure stays nil")
    }

    func testRenderingAListAgainBuildsNoNewFormatters() {
        let zone = TimeZone(identifier: "Europe/Berlin")!
        func render() {
            for index in 0..<500 {
                let start = String(format: "2026-12-05T%02d:%02d:00Z", index % 20, index % 60)
                _ = ItemDates.dateLabel(start, timeZone: zone)
                _ = ItemDates.timeLabel(start, "2026-12-07T10:00:00Z", timeZone: zone)
                _ = MeetingDate.detail("2026-12-05")
            }
        }
        render()
        let built = SharedFormatters.createdCount
        render()
        XCTAssertEqual(SharedFormatters.createdCount, built)
    }

    /// A new `DateFormatter()` or `ISO8601DateFormatter()` in app code brings the hang back.
    func testNoSourceBuildsItsOwnDateFormatter() throws {
        let apple = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../..").standardizedFileURL
        var offenders: [String] = []
        for folder in ["SocialHubKit/Sources", "SocialHub/Sources", "SocialHubWatch/Sources"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(atPath: apple.appendingPathComponent(folder).path))
            for case let file as String in files where file.hasSuffix(".swift") && !file.hasSuffix("SharedFormatters.swift") {
                let source = try String(contentsOf: apple.appendingPathComponent(folder).appendingPathComponent(file), encoding: .utf8)
                if source.contains("DateFormatter()") { offenders.append(file) }
            }
        }
        XCTAssertEqual(offenders, [], "use SharedFormatters")
    }
}

/// The full map keeps only markers in and around what it shows.
final class VisibleMarkersTests: XCTestCase {
    func testDropsMarkersFarOutsideTheViewport() {
        let viewport = MapClustering.viewport(center: GeoPoint(latitude: 52.5, longitude: 13.4), zoom: 12, width: 400, height: 800)
        let near = PointCluster(memberIds: ["near"], center: GeoPoint(latitude: 52.5, longitude: 13.41))
        let far = PointCluster(memberIds: ["far"], center: GeoPoint(latitude: 48.1, longitude: 11.6))
        XCTAssertEqual(MapClustering.visible([near, far], in: viewport), [near])
    }
}

final class SearchFoldCacheTests: XCTestCase {
    func testAsciiAndCachedFoldsMatchTheFullFolding() {
        XCTAssertEqual(SearchText.fold("Berlin HUB 7"), "berlin hub 7")
        for _ in 0..<2 { XCTAssertEqual(SearchText.fold("Große Café-Straße"), "grosse cafe-strasse") }
    }
}
