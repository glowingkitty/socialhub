import XCTest
@testable import SocialHubKit

final class WatchPeopleSyncTests: XCTestCase {
    private func real(_ id: String, avatar: String = "") -> Person {
        var person = Person.live(id: "\(LiveMirror.personPrefix)\(id)", name: id, handle: id, connected: true)
        person.avatar = avatar
        return person
    }

    func testOnlyRealAccountsGoToTheWatchWithTheirThumbnailAndNoDevicePaths() {
        var dummy = real("filler")
        dummy.dummy = true
        var listed = real("listed")
        listed.publicDirectory = true
        let sample = Person.live(id: "lena", name: "Lena", handle: "lena")
        let people = [real("ana", avatar: "profile-image:ana-3"), sample, dummy, listed, real("ben")]
        let snapshot = WatchPeopleSnapshot.make(account: "acc", people: people, filters: nil) { person in
            person.avatar.isEmpty ? nil : Data([1, 2, 3])
        }
        XCTAssertEqual(snapshot.people.map(\.person.id), ["acct:ana", "acct:ben"])
        XCTAssertEqual(snapshot.people.first?.thumb, Data([1, 2, 3]))
        XCTAssertNil(snapshot.people.last?.thumb)
        XCTAssertTrue(snapshot.people.allSatisfy { $0.person.avatar.isEmpty && $0.person.cover.isEmpty })
    }

    func testBeforeTheCoreSyncedTheWatchShowsThePhonesPeopleInThePhonesOrder() {
        let snapshot = WatchPeopleSnapshot(account: "acc", people: [
            .init(person: real("ben"), thumb: Data([9])), .init(person: real("ana"), thumb: nil),
        ], filters: nil)
        let merged = snapshot.merged(into: [], pictures: ["acct:ben": "profile-image:phone-1"], hasPicture: { _ in false })
        XCTAssertEqual(merged.map(\.id), ["acct:ben", "acct:ana"])
        XCTAssertEqual(merged.first?.avatar, "profile-image:phone-1")
        XCTAssertEqual(merged.last?.avatar, "")
    }

    func testOnceTheCoreHasPeopleItsListWinsAndThePhoneOnlyFillsMissingPictures() {
        let snapshot = WatchPeopleSnapshot(account: "acc", people: [
            .init(person: real("ana"), thumb: Data([1])), .init(person: real("gone"), thumb: Data([2])),
        ], filters: nil)
        let core = [real("ana", avatar: "profile-image:stale-1"), real("cara", avatar: "profile-image:cara-2")]
        let merged = snapshot.merged(into: core, pictures: ["acct:ana": "profile-image:phone-1", "acct:gone": "profile-image:phone-2"],
                                     hasPicture: { $0 == "profile-image:cara-2" })
        XCTAssertEqual(merged.map(\.id), ["acct:ana", "acct:cara"], "someone the core no longer lists is not brought back")
        XCTAssertEqual(merged.map(\.avatar), ["profile-image:phone-1", "profile-image:cara-2"])
    }

    func testTheSnapshotRoundTripsWithTheFilterAndRefusesAnotherVersion() throws {
        var filters = PeopleFilterPreferences()
        filters.sort = .newest
        let snapshot = WatchPeopleSnapshot(account: "acc", people: [.init(person: real("ana"), thumb: Data([1]))], filters: filters)
        let decoded = try XCTUnwrap(WatchPeopleSnapshot.decoded(snapshot.encoded()))
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.filters?.sort, .newest)
        var old = snapshot
        old.version = 0
        XCTAssertNil(WatchPeopleSnapshot.decoded(try old.encoded()))
    }
}
