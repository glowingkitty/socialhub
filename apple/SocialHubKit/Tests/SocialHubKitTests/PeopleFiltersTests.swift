import XCTest
@testable import SocialHubKit

final class PeopleFiltersTests: XCTestCase {
    func testReciprocityAndPrivateBirthYear() {
        let grouper = ListGrouper(knownCities: [:])
        var filter = PeopleFilters()
        filter.minAge = 25
        filter.maxAge = 35

        let unset = PeopleFilterProfile()
        XCTAssertNil(filter.enabled(for: unset, grouper: grouper).minAge)
        let own = PeopleFilterProfile(birthYear: 1996)
        var person = Person.live(id: "test", name: "Sample", handle: "sample", connected: true)
        person.privateFilterProfile = PeopleFilterProfile(birthYear: 1997)
        let allowed = PeopleFilterProfile.allowed(person, met: true)
        let publicOnly = PeopleFilterProfile.allowed(person, met: false)
        XCTAssertTrue(filter.matches(profile: allowed, own: own, grouper: grouper, meeting: .inPerson,
                                     sharedEvent: false, sharedCommunity: false, year: 2026))
        XCTAssertFalse(filter.matches(profile: publicOnly, own: own, grouper: grouper, meeting: .online,
                                      sharedEvent: false, sharedCommunity: false, year: 2026))
    }

    func testCopyCreatesAnIndependentPrivateValue() {
        let publicProfile = PeopleFilterProfile(languages: ["English"])
        var privateProfile = PeopleFilterProfile(birthYear: 1996)
        privateProfile.copy(.languages, from: publicProfile)
        privateProfile.languages?.append("German")
        XCTAssertEqual(publicProfile.languages, ["English"])
        XCTAssertEqual(privateProfile.languages, ["English", "German"])
        XCTAssertEqual(privateProfile.birthYear, 1996)
    }

    func testAnyOfTheChosenLanguagesIsEnough() {
        let grouper = ListGrouper(knownCities: [:])
        var filter = PeopleFilters()
        filter.languages = ["German", "French"]
        func matches(_ languages: [String]?) -> Bool {
            filter.matches(profile: PeopleFilterProfile(languages: languages), own: PeopleFilterProfile(), grouper: grouper,
                           meeting: nil, sharedEvent: false, sharedCommunity: false)
        }
        XCTAssertTrue(matches(["french", "English"]))
        XCTAssertFalse(matches(["English"]))
        XCTAssertFalse(matches(nil))
        XCTAssertEqual(filter.count, 1)
    }

    func testTheOneLanguageOfOlderVersionsIsKept() throws {
        let older = try JSONDecoder().decode(PeopleFilters.self, from: Data(#"{"minAge":25,"language":"German"}"#.utf8))
        XCTAssertEqual(older.languages, ["German"])
        XCTAssertEqual(older.minAge, 25)
        XCTAssertEqual(try JSONDecoder().decode(PeopleFilters.self, from: JSONEncoder().encode(older)), older)
        XCTAssertEqual(try JSONDecoder().decode(PeopleFilters.self, from: Data("{}".utf8)), PeopleFilters())
    }
}
