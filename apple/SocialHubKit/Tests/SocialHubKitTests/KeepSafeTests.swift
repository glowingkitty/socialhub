import XCTest
@testable import SocialHubKit

final class KeepSafeTests: XCTestCase {
    private func person(_ id: String, _ name: String = "", connected: Bool = true, at: String? = nil, dummy: Bool? = nil) throws -> Person {
        let json = """
        {"id":"\(id)","name":"\(name)","handle":"","location":"","tagline":"","about":"","avatar":"","cover":"",
        "connected":\(connected),"following":false,"mutual":0,"interests":[]}
        """
        var person = try JSONDecoder().decode(Person.self, from: Data(json.utf8))
        person.connectedAt = at; person.dummy = dummy
        return person
    }

    func testAsksFromTheThirdPersonThenStaysQuietFor30Days() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
        XCTAssertEqual([0, 2, 3, 40].map { KeepSafe.due(met: $0, askedAt: 0, now: now) }, [false, false, true, true])
        XCTAssertFalse(KeepSafe.due(met: 5, askedAt: 1_800_000_000 - 29 * day, now: now))
        XCTAssertTrue(KeepSafe.due(met: 5, askedAt: 1_800_000_000 - 30 * day, now: now))
        XCTAssertFalse(KeepSafe.due(met: 5, askedAt: 1_800_000_000 + day, now: now))
    }

    func testOnlyPeopleReallyMetCountTheLatestFirst() throws {
        let people = try [person("old", at: "2026-12-01"), person("sample", at: "2027-01-01", dummy: true),
                          person("stranger", connected: false), person("new", at: "2026-12-31")]
        XCTAssertEqual(KeepSafe.metPeople(people, live: false).map(\.id), ["new", "old"])
        XCTAssertFalse(KeepSafe.nameArrived(try person("acct:3fa2b1", L10n.Misc.someoneId(id: "3fa2"))))
        XCTAssertTrue(KeepSafe.nameArrived(try person("acct:3fa2b1", "Lena")))
        // The live app counts accounts only, never example people.
        let mixed = [try person("maya", at: "2026-12-31"), try person("acct:1", at: "2026-12-30")]
        XCTAssertEqual(KeepSafe.metPeople(mixed, live: true).map(\.id), ["acct:1"])
    }

    func testFirstNamesOnly() throws {
        let names = try KeepSafe.names([person("a", "Lena Hoffmann"), person("b", "Ravi"), person("c", "Elif Kaya")])
        XCTAssertTrue(names.hasPrefix("Lena, Ravi"))
        XCTAssertTrue(names.hasSuffix("Elif"))
    }
}
