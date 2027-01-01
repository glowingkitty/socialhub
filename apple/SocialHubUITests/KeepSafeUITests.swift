// The sheet after the third person a guest met, with the new plans on.
// Screenshots: <device>-<appearance>-keep-safe.
//
// Web counterparts: frontend/tests/components/keep-safe-sheet.spec.ts, keep-safe-host.spec.ts
import XCTest

final class KeepSafeUITests: SocialHubUITestCase {
    private let never = ["-SHGuestPreview", "-socialhub.keep-safe-asked", "0"]

    func testAGuestIsAskedOnceAndCanSignUp() {
        for appearance in ["dark", "light"] {
            let app = launch(appearance: appearance, extra: ["-SHLook", "refined", "-SHGuestPlus", "-SHGuestPlusPrices"] + never)
            waitFor(app.buttons["keep-safe-plus"])
            XCTAssertTrue(app.buttons["keep-safe-plus"].isHittable)
            XCTAssertTrue(app.buttons["keep-safe-later"].isHittable)
            XCTAssertFalse(app.buttons["keep-safe-copy"].exists)
            snapshot(app, "\(device)-\(appearance)-keep-safe")
            app.buttons["keep-safe-later"].tap()
            XCTAssertTrue(app.buttons["keep-safe-plus"].waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testOffByDefaultAndQuietAfterNotNow() {
        let recent = String(Int(Date.now.timeIntervalSince1970) - 86_400)
        for extra in [never, ["-SHGuestPreview", "-SHGuestPlus", "-socialhub.keep-safe-asked", recent]] {
            let app = launch(extra: ["-SHLook", "refined"] + extra)
            XCTAssertFalse(app.buttons["keep-safe-plus"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }
}
