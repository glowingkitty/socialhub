// Web reference: frontend/scripts/apple-reference.mjs (profile-photo-*).
import XCTest

final class PhotoConfirmationUITests: SocialHubUITestCase {
    func testQuestionChoicesAndOwnerStatusMatchWeb() {
        let question = launch(appearance: "light", extra: ["-SHPhotoConfirmationPreview", "question"])
        waitFor(question.staticTexts["Just a routine check, nothing's wrong. Does this photo look like the person you met?"])
        XCTAssertTrue(question.buttons["photo-question-no"].exists)
        XCTAssertTrue(question.buttons["photo-question-unsure"].exists)
        snapshot(question, "\(device)-light-profile-photo-question")
        question.buttons["photo-question-yes"].tap()
        XCTAssertFalse(question.buttons["photo-question-yes"].exists)
        question.terminate()

        // The sheet's content (web PhotoQuestionSheet preview): who and where, why, three answers.
        let sheet = launch(appearance: "light", extra: ["-SHPhotoConfirmationPreview", "sheet"])
        waitFor(sheet.staticTexts["Just a routine check, nothing's wrong. You met Alex at Café Linde last week. Does this photo look like them?"])
        XCTAssertTrue(sheet.buttons["Yes, looks like them"].exists)
        XCTAssertTrue(sheet.buttons["Not sure"].exists)
        snapshot(sheet, "\(device)-light-photo-question-sheet")
        sheet.buttons["photo-question-unsure"].tap()
        waitFor(sheet.staticTexts["Thanks! Your answer stays private."])
        sheet.terminate()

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
