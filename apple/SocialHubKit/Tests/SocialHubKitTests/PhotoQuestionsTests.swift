// Routine photo questions (PhotoQuestions.swift): never at night, the shared catch-up cap, a
// daytime slot, the words from this device and the offered list from the server.
//
// Web counterpart: frontend/tests/unit/photo-questions.spec.ts
import XCTest
@testable import SocialHubKit

final class PhotoQuestionsTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }()
    func at(_ hour: Int, day: Int = 18, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testNeverAtNight() {
        for hour in [21, 23, 0, 3, 7] { XCTAssertTrue(PhotoQuestions.isQuiet(at(hour), calendar: calendar), "\(hour)") }
        for hour in [8, 12, 18, 20] { XCTAssertFalse(PhotoQuestions.isQuiet(at(hour), calendar: calendar), "\(hour)") }
        XCTAssertFalse(PhotoQuestions.mayShow("alex", at: at(22), state: CatchUp.State(), calendar: calendar))
        XCTAssertTrue(PhotoQuestions.mayShow("alex", at: at(10), state: CatchUp.State(), calendar: calendar))
    }

    func testSharesTheCatchUpCap() {
        var full = CatchUp.State()
        full.noteNudged("acct:a", at: at(10, day: 14), now: at(10, day: 14))
        full.noteNudged("acct:b", at: at(10, day: 15), now: at(10, day: 15))
        XCTAssertFalse(PhotoQuestions.mayShow("alex", at: at(10), state: full, calendar: calendar))

        var today = CatchUp.State()
        today.noteNudged("acct:a", at: at(9), now: at(9))
        XCTAssertFalse(PhotoQuestions.mayShow("alex", at: at(10), state: today, calendar: calendar))
        XCTAssertTrue(PhotoQuestions.mayShow("alex", at: at(10, day: 19), state: today, calendar: calendar))
        // A booked catch-up nudge or birthday reminder on that day keeps it away too.
        XCTAssertFalse(PhotoQuestions.mayShow("alex", at: at(12, day: 19), state: today, busy: [at(18, day: 19)], calendar: calendar))
    }

    func testSlotIsDaytimeAndSkipsBusyDays() throws {
        let night = try XCTUnwrap(PhotoQuestions.slot("alex", after: at(22), state: CatchUp.State(), calendar: calendar))
        XCTAssertFalse(PhotoQuestions.isQuiet(night, calendar: calendar))
        XCTAssertTrue(calendar.isDate(night, inSameDayAs: at(12, day: 19)))
        let hour = calendar.component(.hour, from: night)
        XCTAssertTrue((11..<18).contains(hour), "\(hour)")
        let busy = try XCTUnwrap(PhotoQuestions.slot("alex", after: at(22), state: CatchUp.State(), busy: [at(17, day: 19)], calendar: calendar))
        XCTAssertFalse(calendar.isDate(busy, inSameDayAs: at(12, day: 19)))
        // The same person and day: the same minute on every device.
        XCTAssertEqual(PhotoQuestions.slot("alex", after: at(22), state: CatchUp.State(), calendar: calendar), night)
        // A full week waits for the next one.
        var full = CatchUp.State()
        full.noteNudged("acct:a", at: at(10, day: 14), now: at(10, day: 14))
        full.noteNudged("acct:b", at: at(10, day: 15), now: at(10, day: 15))
        let later = try XCTUnwrap(PhotoQuestions.slot("alex", after: at(10), state: full, calendar: calendar))
        XCTAssertGreaterThanOrEqual(later, at(0, day: 21))
    }

    func testWordsSayItIsRoutineAndNameWhoAndWhere() {
        let met = PhotoQuestions.Context(name: "Alex", place: "Café Linde", metAt: at(10, day: 10))
        XCTAssertEqual(PhotoQuestions.question(met, now: at(10)),
                       "Just a routine check, nothing's wrong. You met Alex at Café Linde last week. Does this photo look like them?")
        XCTAssertEqual(PhotoQuestions.question(.init(name: "Alex"), now: at(10)),
                       "Just a routine check, nothing's wrong. You met Alex in person. Does this photo look like them?")
        XCTAssertEqual(PhotoQuestions.question(.init(name: ""), now: at(10)),
                       "Just a routine check, nothing's wrong. Does this photo look like the person you met?")
        XCTAssertTrue(PhotoQuestions.explainer(met).contains("It doesn't mean anyone was reported or that anything is wrong with Alex."))
        var person = Person(id: "acct:alex", name: "Alex Example", handle: "alex", location: "", tagline: "", about: "", avatar: "", cover: "",
                            connected: true, following: false, mutual: 0, interests: [])
        person.privateName = "Lexi Friend"
        person.meetingPlace = MeetingPlace(name: "Café Linde", source: "typed")
        let context = PhotoQuestions.Context(person: person, contacts: [])
        XCTAssertEqual(context.name, "Lexi")
        XCTAssertEqual(context.place, "Café Linde")
    }

    func testOfferedListAndAnswers() {
        let list = PhotoQuestions.Offered.list(["questions": [["person": "p1", "check_id": "c1"], ["person": "p2"]]])
        XCTAssertEqual(list, [PhotoQuestions.Offered(person: "p1", check: "c1")])
        XCTAssertEqual(PhotoQuestions.markKey("acct:p1"), PhotoQuestions.markKey("p1"))
        for answer in PhotoQuestions.Answer.allCases {
            XCTAssertEqual(PhotoQuestions.Answer(actionId: answer.actionId), answer)
        }
        XCTAssertNil(PhotoQuestions.Answer(actionId: "catchup.message"))
    }
}
