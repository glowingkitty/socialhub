// Web reference: frontend/scripts/apple-reference.mjs (profile-photo-*).
import XCTest

final class PhotoConfirmationUITests: SocialHubUITestCase {
    func testQuestionChoicesAndOwnerStatusMatchWeb() {
        let question = launch(appearance: "light", extra: ["-SHPhotoConfirmationPreview", "question"])
        waitFor(question.staticTexts["Does this photo look like them?"])
        snapshot(question, "\(device)-light-profile-photo-question")
        question.buttons["profile-photo-yes"].tap()
        XCTAssertFalse(question.buttons["profile-photo-yes"].exists)
        question.terminate()

        let owner = launch(appearance: "light", extra: ["-SHPhotoConfirmationPreview", "owner-not-confirmed"])
        waitFor(owner.buttons["profile-photo-update"])
        XCTAssertTrue(owner.staticTexts["On-device check unverified"].exists)
        snapshot(owner, "\(device)-light-profile-photo-owner-not-confirmed")
        owner.terminate()

        let attested = launch(appearance: "light", extra: ["-SHPhotoConfirmationPreview", "owner-attested"])
        waitFor(attested.staticTexts["On-device check attested"])
        snapshot(attested, "\(device)-light-profile-photo-owner-attested")
    }
}
