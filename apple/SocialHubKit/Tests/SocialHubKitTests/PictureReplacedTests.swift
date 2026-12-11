// Previous private picture data from older accounts.
import XCTest
@testable import SocialHubKit

final class PictureReplacedTests: XCTestCase {
    func testTheStatusCarriesTheKeptPreviousPicture() throws {
        let json = try JSONValue.parse(#"{"state":"none","previous":{"until":1767225600000,"verified":true}}"#)
        let status = VerificationStatus(json: json)
        XCTAssertEqual(status.previous, .init(until: Date(timeIntervalSince1970: 1_767_225_600), verified: true))
        XCTAssertNil(VerificationStatus(json: try JSONValue.parse(#"{"state":"verified","previous":null}"#)).previous)
    }
}
