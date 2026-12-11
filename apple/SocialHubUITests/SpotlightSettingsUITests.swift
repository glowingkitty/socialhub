// The iOS/iPadOS Privacy control uses the system's private Spotlight index.
import XCTest

final class SpotlightSettingsUITests: SocialHubUITestCase {
    func testSpotlightCanBeTurnedOffInPrivacy() {
        let app = launch(section: "people")
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let setting = app.buttons["spotlight-search-setting"]
        waitFor(setting)
        XCTAssertEqual(setting.value as? String, "On")
        setting.tap()
        XCTAssertEqual(setting.value as? String, "Off")
        snapshot(app, "\(device)-light-spotlight-off")
    }
}
