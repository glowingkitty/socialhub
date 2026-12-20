import XCTest
@testable import SocialHubKit

final class SpotlightEntryTests: XCTestCase {
    func testNamespacedIdentifiersKeepTheWholeRecordID() throws {
        for kind in [SpotlightEntry.Kind.contact, .imported, .profile, .post, .event, .community] {
            let item = try XCTUnwrap(SpotlightEntry(kind: kind, id: "acct:demo", title: " Example "))
            let route = try XCTUnwrap(SpotlightEntry.route(for: item.identifier))
            XCTAssertEqual(route.kind, kind)
            XCTAssertEqual(route.id, "acct:demo")
            XCTAssertEqual(item.title, "Example")
        }
        XCTAssertNil(SpotlightEntry.route(for: "Chat:123"))
        XCTAssertNil(SpotlightEntry.route(for: "Post:"))
    }

    func testMetadataIsBoundedAndBlankTitlesAreOmitted() throws {
        let item = try XCTUnwrap(SpotlightEntry(kind: .post, id: "test",
                                               title: String(repeating: "🙂", count: 150),
                                               text: String(repeating: "a", count: 600)))
        XCTAssertEqual(item.title.count, 120)
        XCTAssertEqual(item.text.count, 512)
        XCTAssertNil(SpotlightEntry(kind: .profile, id: "test", title: " "))
    }

    func testImportedContactHasOneDescriptionAndOnlyRealPhoneActions() throws {
        var contact = SavedContact(id: "imported", name: "Synthetic Contact", phone: "+1 (202) 555-0104",
                                   photoId: "portrait", homeCities: ["Berlin"],
                                   meetingPlace: MeetingPlace(name: "Community\nLab", date: "2023-04-15"))
        let entry = try XCTUnwrap(SpotlightEntry.imported(contact))
        XCTAssertEqual(entry.text, L10n.Places.metAtWhen(place: "Community Lab",
                                                        when: try XCTUnwrap(MeetingDate.spotlightMonth("2023-04"))))
        XCTAssertEqual(entry.phoneNumbers, ["+12025550104"])
        XCTAssertEqual(entry.thumbnail, "portrait")
        XCTAssertFalse(entry.canCallInSocialHub)

        contact.notMet = true
        contact.phone = "extension 999"
        let notMet = try XCTUnwrap(SpotlightEntry.imported(contact))
        XCTAssertEqual(notMet.text, "Berlin")
        XCTAssertTrue(notMet.phoneNumbers.isEmpty)
        contact.homeCities = nil
        XCTAssertEqual(SpotlightEntry.imported(contact)?.text, "")
    }

    func testConnectedContactKeepsAlternateNamesOutOfTheSubtitle() throws {
        let entry = try XCTUnwrap(SpotlightEntry.contact(id: "acct:synthetic", name: "Synthetic",
                                                         privateName: "Nickname", handle: "@handle", thumbnail: nil,
                                                         meeting: MeetingPlace(name: " ", city: "Paris", date: "2023")))
        XCTAssertEqual(entry.alternateNames, ["Nickname", "handle"])
        XCTAssertEqual(entry.text, "Paris")
        XCTAssertTrue(entry.canCallInSocialHub)
        XCTAssertTrue(entry.phoneNumbers.isEmpty)
    }

    func testAccountSwitchAndOptOutInvalidatePreviouslyIndexedIdentifiers() throws {
        let first = SpotlightSnapshot(account: "acct:a")
        let sameRecord = "Imported:shared:id"
        let identifier = try XCTUnwrap(first.scope(sameRecord))
        XCTAssertEqual(first.resolve(identifier), sameRecord)
        let second = SpotlightSnapshot(account: "acct:b")
        XCTAssertNil(second.resolve(identifier))
        XCTAssertNil(first.resolve(sameRecord))
        XCTAssertTrue(second.requiresReset(after: first))
        XCTAssertTrue(first.requiresReset(after: nil))
        XCTAssertFalse(first.requiresReset(after: first))
        let disabled = SpotlightSnapshot(account: nil)
        XCTAssertTrue(disabled.requiresReset(after: first))
        XCTAssertNil(disabled.resolve(identifier))
    }

    func testReindexRewritesUnchangedRecordsAndNormalRefreshOnlyWritesChanges() throws {
        let kept = try XCTUnwrap(SpotlightEntry(kind: .imported, id: "kept", title: "Kept", thumbnail: "photo"))
        let removed = try XCTUnwrap(SpotlightEntry(kind: .imported, id: "removed", title: "Removed"))
        let before = SpotlightSnapshot(account: "acct:a", entries: [kept.identifier: kept, removed.identifier: removed])
        let after = SpotlightSnapshot(account: "acct:a", entries: [kept.identifier: kept])
        XCTAssertEqual(after.removedIdentifiers(after: before), [try XCTUnwrap(before.scope(removed.identifier))])
        XCTAssertTrue(after.changedEntries(after: before, reindex: false).isEmpty)
        XCTAssertEqual(after.changedEntries(after: before, reindex: true), [kept])
        var photoArrived = after
        photoArrived.availablePhotos.insert(kept.identifier)
        XCTAssertEqual(photoArrived.changedEntries(after: after, reindex: false), [kept])
    }

}
