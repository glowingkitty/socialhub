// When Plus ends: keep it, or one device goes on; and the page of a paused device.
// Screenshots: <device>-<appearance>-plus-ended-<page>.
//
// Web counterpart: frontend/tests/components/plus-ended.spec.ts
import XCTest

final class PlusEndedUITests: SocialHubUITestCase {
    private let on = ["-SHLook", "refined", "-SHGuestPlus", "-SHGuestPlusPrices"]

    func testKeepPlusOrGoOnWithOneDevice() {
        for appearance in ["dark", "light"] {
            let app = launch(appearance: appearance, extra: on + ["-SHPlusEnded", "choose"])
            waitFor(app.buttons["plus-ended-keep"])
            snapshot(app, "\(device)-\(appearance)-plus-ended-choose")
            // Bringing chats over only makes sense on the device that goes on.
            app.buttons["plus-ended-device-demo-iphone"].tap()
            waitFor(app.buttons["plus-ended-go-on"])
            XCTAssertFalse(app.buttons["plus-ended-history"].exists)
            app.buttons["plus-ended-back"].tap()
            waitFor(app.buttons["plus-ended-device-demo-this"])
            app.buttons["plus-ended-device-demo-this"].tap()
            waitFor(app.buttons["plus-ended-history"])
            snapshot(app, "\(device)-\(appearance)-plus-ended-confirm")
            app.terminate()
        }
    }

    func testWhoeverNeverHadPlusReadsNothingAboutAnEnd() {
        for appearance in ["dark", "light"] {
            let app = launch(appearance: appearance, extra: on + ["-SHPlusEnded", "never"])
            waitFor(app.buttons["plus-ended-keep"])
            XCTAssertEqual(app.buttons["plus-ended-keep"].label, "Sign up for Plus")
            snapshot(app, "\(device)-\(appearance)-plus-ended-never")
            app.terminate()
        }
    }

    func testAPausedDeviceSaysEverythingIsStillThere() {
        for appearance in ["dark", "light"] {
            let app = launch(appearance: appearance, extra: on + ["-SHPlusEnded", "paused"])
            waitFor(app.buttons["device-paused-here"])
            XCTAssertTrue(app.buttons["device-paused-plus"].exists)
            XCTAssertTrue(app.buttons["device-paused-history"].exists)
            snapshot(app, "\(device)-\(appearance)-plus-ended-paused")
            app.terminate()
        }
    }

    func testNothingShowsWithTheSwitchOff() {
        let app = launch(extra: ["-SHLook", "refined", "-SHPlusEnded", "choose"])
        XCTAssertFalse(app.buttons["plus-ended-keep"].waitForExistence(timeout: 5))
    }
}
