// A verified person changes their private picture (docs/specs/profile-verification.md
// "Changing the picture"): the status carries the kept previous picture, and the card turns into
// "Verify again" / "Restore previous picture". Web: frontend/src/lib/verification/state.ts.
import XCTest
@testable import SocialHubKit

final class PictureReplacedTests: XCTestCase {
    func testTheStatusCarriesTheKeptPreviousPicture() throws {
        let json = try JSONValue.parse(#"{"state":"none","previous":{"until":1767225600000,"verified":true}}"#)
        let status = VerificationStatus(json: json)
        XCTAssertEqual(status.previous, .init(until: Date(timeIntervalSince1970: 1_767_225_600), verified: true))
        XCTAssertNil(VerificationStatus(json: try JSONValue.parse(#"{"state":"verified","previous":null}"#)).previous)
    }

    func testTheCardAsksToVerifyAgainOnlyWhileNotVerified() {
        let kept = VerificationStatus(state: .none, previous: .init(until: Date().addingTimeInterval(86_400), verified: true))
        XCTAssertTrue(VerifyCard.replaced(status: kept, justReplaced: false))
        XCTAssertTrue(VerifyCard.replaced(status: VerificationStatus(state: .none), justReplaced: true))
        XCTAssertFalse(VerifyCard.replaced(status: VerificationStatus(state: .none), justReplaced: false))
        XCTAssertFalse(VerifyCard.replaced(status: VerificationStatus(state: .verified), justReplaced: true))
    }

    func testOnlyARemovedOrMissingBadgeBringsTheCardBack() {
        XCTAssertTrue(VerifyCard.unhides(after: .removed))
        XCTAssertTrue(VerifyCard.unhides(after: .none))
        XCTAssertFalse(VerifyCard.unhides(after: .kept))
        XCTAssertFalse(VerifyCard.unhides(after: .moved))
    }

    func testTheCardCopyMatchesTheWeb() {
        XCTAssertEqual(VerifyCard.title(expired: false, replaced: false), "Verify your profile")
        XCTAssertTrue(VerifyCard.text(expired: false, replaced: false).contains("check mark that shows people you’ve met it’s really you"))
        XCTAssertTrue(VerifyCard.text(expired: false, replaced: false).contains("runs on this device; no video or face data is saved"))
        XCTAssertEqual(VerifyCard.title(expired: false, replaced: true), "Verify your new picture")
        XCTAssertEqual(VerifyCard.title(expired: true, replaced: false), "Renew your verification")
    }
}
