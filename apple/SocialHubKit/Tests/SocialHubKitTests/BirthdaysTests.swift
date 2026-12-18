import XCTest
@testable import SocialHubKit

final class BirthdaysTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 7) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testDaysValidateLikeTheCore() {
        for ok in [BirthdayDay(m: 3, d: 14), BirthdayDay(m: 2, d: 29), BirthdayDay(m: 2, d: 29, y: 2000)] {
            XCTAssertTrue(Birthdays.valid(ok), "\(ok)")
        }
        for bad in [BirthdayDay(m: 2, d: 30), BirthdayDay(m: 4, d: 31), BirthdayDay(m: 13, d: 1),
                    BirthdayDay(m: 2, d: 29, y: 2001), BirthdayDay(m: 1, d: 1, y: 1800)] {
            XCTAssertFalse(Birthdays.valid(bad), "\(bad)")
        }
        XCTAssertNil(BirthdayDay(["m": 2, "d": 30]))
        XCTAssertEqual(BirthdayDay(["m": 5, "d": 6, "y": 1990]), BirthdayDay(m: 5, d: 6, y: 1990))
    }

    func testLeapDayIsCelebratedOn28FebInANonLeapYear() {
        let leapling = BirthdayDay(m: 2, d: 29, y: 1996)
        XCTAssertTrue(Birthdays.isBirthday(leapling, on: date(2027, 2, 28), calendar: calendar))
        XCTAssertFalse(Birthdays.isBirthday(leapling, on: date(2027, 3, 1), calendar: calendar))
        XCTAssertFalse(Birthdays.isBirthday(leapling, on: date(2028, 2, 28), calendar: calendar))
        XCTAssertTrue(Birthdays.isBirthday(leapling, on: date(2028, 2, 29), calendar: calendar))
        XCTAssertEqual(Birthdays.turning(leapling, on: date(2028, 2, 29), calendar: calendar), 32)
        XCTAssertNil(Birthdays.turning(BirthdayDay(m: 1, d: 1), on: date(2028, 1, 1), calendar: calendar))
    }

    private let people = [
        Birthdays.Person(key: "acct:alex", name: "Alex", day: BirthdayDay(m: 12, d: 18), chatPersonId: "acct:alex"),
        Birthdays.Person(key: "contact:sam", name: "Sam", day: BirthdayDay(m: 12, d: 18, y: 1990), contactId: "sam"),
        Birthdays.Person(key: "acct:alex", name: "Alex", day: BirthdayDay(m: 12, d: 18), chatPersonId: "acct:alex"),
        Birthdays.Person(key: "acct:lee", name: "Lee", day: BirthdayDay(m: 12, d: 19)),
    ]

    func testOneReminderPerPersonInTheMorningWithAStableId() {
        let list = Birthdays.reminders(people, now: date(2026, 12, 18), on: true, calendar: calendar)
        XCTAssertEqual(list.map(\.key), ["acct:alex", "contact:sam"])
        XCTAssertEqual(list[0].title, "It’s Alex’s birthday today 🎂")
        XCTAssertEqual(list[0].date, date(2026, 12, 18, 9))
        XCTAssertEqual(list[0].id, "birthday.acct:alex.2026")
        // Planned again later the same day, or by another device: the same ids, so nothing doubles.
        let later = Birthdays.reminders(people, now: date(2026, 12, 18, 22), on: true, calendar: calendar)
        XCTAssertEqual(later.map(\.id), list.map(\.id))
    }

    func testTheHorizonListsUpcomingDaysAndTheLeapDayMovesToThe28th() {
        let all = people + [Birthdays.Person(key: "acct:lea", name: "Lea", day: BirthdayDay(m: 2, d: 29, y: 1996))]
        // 2027 has no 29 Feb: Lea's reminder comes on 28 Feb, once.
        let list = Birthdays.reminders(all, now: date(2027, 2, 26), on: true, days: 5, calendar: calendar)
        XCTAssertEqual(list.map(\.key), ["acct:lea"])
        XCTAssertEqual(list.first?.date, date(2027, 2, 28, 9))
        XCTAssertEqual(list.first?.id, "birthday.acct:lea.2027")
        // 2028 is a leap year: 28 Feb is not her day, 29 Feb is.
        let leap = Birthdays.reminders(all, now: date(2028, 2, 27), on: true, days: 4, calendar: calendar)
        XCTAssertEqual(leap.first?.date, date(2028, 2, 29, 9))
        // Across two days both people show up in date order.
        let two = Birthdays.reminders(people, now: date(2026, 12, 18), on: true, days: 2, calendar: calendar)
        XCTAssertEqual(two.map(\.key), ["acct:alex", "contact:sam", "acct:lee"])
        let occ = Birthdays.occasions(people, now: date(2026, 12, 18), on: true, days: 2, calendar: calendar)
        XCTAssertEqual(occ.last?.day, calendar.startOfDay(for: date(2026, 12, 19)))
    }

    func testTheSwitchAndTheLeaseDecideWhoBooks() {
        XCTAssertTrue(Birthdays.reminders(people, now: date(2026, 12, 18), on: false, calendar: calendar).isEmpty)
        XCTAssertTrue(Birthdays.shouldBook(isBooker: true, on: true))
        XCTAssertFalse(Birthdays.shouldBook(isBooker: false, on: true), "another device books: no second notification")
        XCTAssertFalse(Birthdays.shouldBook(isBooker: true, on: false))
    }

    func testABirthdayReminderTakesTheCatchUpNudgeSlotOfThatPerson() {
        let found = Birthdays.occasions(people, now: date(2026, 12, 18), on: true, calendar: calendar)
        XCTAssertEqual(found.map(\.key), ["acct:alex", "contact:sam"])
        XCTAssertEqual(found.first?.day, calendar.startOfDay(for: date(2026, 12, 18)))
        XCTAssertTrue(Birthdays.occasions(people, now: date(2026, 12, 18), on: false, calendar: calendar).isEmpty)
    }

    func testOwnSettingsDefaultToCloseFriendsAndRemindersOn() {
        let own = Birthdays.Own(json: .null)
        XCTAssertEqual(own, Birthdays.Own())
        XCTAssertEqual(own.audience, .close)
        XCTAssertTrue(own.reminders)
        XCTAssertFalse(own.showYear)
        let set = Birthdays.Own(json: ["day": ["m": 2, "d": 29], "show_year": true, "audience": "met", "reminders": false])
        XCTAssertEqual(set.day, BirthdayDay(m: 2, d: 29))
        XCTAssertEqual(set.audience, .met)
        XCTAssertFalse(set.reminders)
    }
}
