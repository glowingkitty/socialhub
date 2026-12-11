import XCTest
@testable import SocialHubKit

final class VerificationLiveTests: XCTestCase {
    func testImageStatusCarriesTheBadgeOnlyForTheShownPrivatePhoto() {
        let json: JSONValue = ["public": .null, "private": true, "verified": ["verified_at": 1_764_288_000_000, "expires_at": 1_795_824_000_000]]
        let status = ProfileImageStatus(json)
        XCTAssertEqual(status.shownKind, .private)
        XCTAssertNotNil(status.verified)
        XCTAssertNil(ProfileImageStatus(["public": .null, "private": true, "verified": .null]).verified)
        // A live person shows the badge only with a picture.
        var person = LivePerson(id: "acct:p1", coreId: "p1", username: "mika", name: "mika", connected: true, closeFriend: false)
        person.verified = status.verified
        XCTAssertNil(person.asPerson.verified, "no picture, no badge")
        person.picture = "/tmp/p1.jpg"
        XCTAssertEqual(person.asPerson.verified, status.verified)
    }
}
