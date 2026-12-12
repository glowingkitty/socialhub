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
}
