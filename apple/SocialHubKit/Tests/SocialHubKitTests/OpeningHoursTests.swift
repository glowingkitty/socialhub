import XCTest
@testable import SocialHubKit

/// The same cases as frontend/tests/unit/opening-hours.spec.ts and picture-tint.spec.ts.
final class OpeningHoursTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 21 December 2026 is a Monday (day 1).
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 20 + day, hour: hour, minute: minute))!
    }

    private func next(_ text: String, _ now: Date) -> OpeningWeek.Next? { OpeningWeek(text)?.next(now: now, calendar: calendar) }

    func testAWeekIsReadFromOpenStreetMapsNotationAndPlainEntries() throws {
        let week = try XCTUnwrap(OpeningWeek("Mo-We 10:00-18:00; Fr,Su 12:00-16:30; Sa off"))
        XCTAssertEqual(week.days.map { $0?.start }, [600, 600, 600, nil, 720, nil, 720])
        XCTAssertEqual(week.days.map { $0?.end }, [1080, 1080, 1080, nil, 990, nil, 990])
        XCTAssertEqual(OpeningWeek("Open community evening · Mon, 19:00–22:00")?.days[0], .init(start: 1140, end: 1320))
        XCTAssertEqual(OpeningWeek("Open Saturday · 14:00–18:00")?.days[5], .init(start: 840, end: 1080))
        XCTAssertEqual(OpeningWeek("Sa-Mo 10:00-12:00")?.days.map { $0 != nil }, [true, false, false, false, false, true, true])
        XCTAssertEqual(OpeningWeek("24/7")?.days.compactMap { $0?.end }, Array(repeating: 1440, count: 7))
    }

    func testAnythingElseStaysWords() {
        let texts = ["", "Open today · Community kitchen", "Mo 10:00-12:00, 14:00-18:00", "Mo[1] 19:00-22:00", "by appointment", "Mo 25:00-26:00",
                     "Mo 10:00-12:00; Mo 14:00-18:00", "PH off", "Mo off", "Sunrise-sunset", "First Monday · Mon 19:00–22:00; Tu 10:00-11:00"]
        for text in texts { XCTAssertNil(OpeningWeek(text), text) }
        XCTAssertNil(OpeningWeek(nil))
    }

    func testTheNextOpening() {
        let text = "Mo 19:00-22:00; Fr 20:00-02:00"
        XCTAssertEqual(next(text, at(1, 20)).map { [$0.open ? 1 : 0, $0.day] }, [1, 0])
        XCTAssertEqual(next(text, at(1, 9)).map { [$0.open ? 1 : 0, $0.day, $0.ahead] }, [0, 0, 0])
        XCTAssertEqual(next(text, at(1, 22)).map { [$0.open ? 1 : 0, $0.day, $0.ahead] }, [0, 4, 4])
        XCTAssertEqual(next(text, at(6, 1, 30)).map { [$0.open ? 1 : 0, $0.day] }, [1, 4])
        XCTAssertEqual(next(text, at(6, 3)).map { [$0.open ? 1 : 0, $0.day, $0.ahead] }, [0, 0, 2])
        XCTAssertEqual(next("Mo 19:00-22:00", at(1, 23)).map { [$0.day, $0.ahead] }, [0, 7])
    }

    func testWords() {
        L10n.use(defaults: UserDefaults(suiteName: "OpeningHoursTests-\(UUID().uuidString)")!)
        XCTAssertEqual(OpeningWeek.dayName(4), "Friday")
        XCTAssertEqual(OpeningWeek.dayName(0, narrow: true), "M")
        XCTAssertEqual(OpeningWeek.Hours(start: 1200, end: 1560).label, "20:00 – 02:00")
        XCTAssertEqual(OpeningWeek.Hours(start: 0, end: 1440).label, L10n.Spaces.allDay)
        XCTAssertEqual(next("Fr 20:00-02:00", at(1, 9))?.label, L10n.Spaces.opensDay(day: "Friday"))
        XCTAssertEqual(OpeningWeek("Mo,Fr 20:00-22:00")?.spoken, L10n.Spaces.openOn(days: "Monday and Friday"))
    }

    func testLongerDaysStandHigher() {
        let hours: [OpeningWeek.Hours?] = [nil, .init(start: 0, end: 180), .init(start: 0, end: 300), .init(start: 0, end: 900)]
        XCTAssertEqual(hours.map(OpeningWeek.barHeight), [9, 18, 24, 28])
    }
}

final class PictureTintTests: XCTestCase {
    private func pixels(_ colours: [[UInt8]]) -> [UInt8] { colours.flatMap { $0.count == 4 ? $0 : $0 + [255] } }

    private func contrastWithWhite(_ colour: UInt32) -> Double {
        let parts = [colour >> 24 & 0xff, colour >> 16 & 0xff, colour >> 8 & 0xff].map { part -> Double in
            let value = Double(part) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 1.05 / (0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2] + 0.05)
    }

    func testADarkPictureKeepsItsColour() {
        XCTAssertEqual(PictureTint.of(pixels([[43, 27, 77], [43, 27, 77]])), 0x2b1b4dff)
    }

    func testABrightPictureIsDarkenedUntilWhiteTextReadsWell() throws {
        for colour: [UInt8] in [[255, 255, 255], [255, 209, 102], [159, 216, 168], [255, 0, 0], [0, 0, 255]] {
            XCTAssertGreaterThan(contrastWithWhite(try XCTUnwrap(PictureTint.of(pixels([colour])))), 4.5, "\(colour)")
        }
    }

    func testColourCountsMoreThanGrey() throws {
        let grey: [UInt8] = [128, 128, 128]
        let tint = try XCTUnwrap(PictureTint.of(pixels([grey, grey, grey, [160, 30, 30]])))
        XCTAssertGreaterThan(tint >> 24 & 0xff, (tint >> 16 & 0xff) + 20)
    }

    func testNothingToSeeGivesNoColour() {
        XCTAssertNil(PictureTint.of([]))
        XCTAssertNil(PictureTint.of([255, 0, 0, 0]))
    }
}
