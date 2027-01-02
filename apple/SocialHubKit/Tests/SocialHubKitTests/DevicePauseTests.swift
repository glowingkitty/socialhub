import XCTest
@testable import SocialHubKit

final class DevicePauseTests: XCTestCase {
    func testAPausedDeviceNeverClearsItself() {
        let paused = CoreError("403: device_paused")
        XCTAssertTrue(CoreError.devicePaused(paused))
        XCTAssertFalse(CoreError.wipesDevice(paused))
        XCTAssertFalse(CoreError.devicePaused(CoreError("403: device_signed_out")))
    }

    func testOnlyWhoeverHadPlusReadsThatItEnded() {
        XCTAssertEqual(BillingStatus(["plan": "free", "subscription": .null, "offer": .null])?.hadPlus, false)
        XCTAssertEqual(BillingStatus(["plan": "free", "offer": ["plan": "plus"]])?.hadPlus, true)
        XCTAssertEqual(BillingStatus(["plan": "free", "subscription": ["plan": "plus", "status": "canceled"]])?.hadPlus, true)
    }

    func testTheServerSaysWhetherADeviceHasToBeChosen() {
        XCTAssertEqual(BillingStatus(["plan": "free", "device_choice": "choose"])?.deviceChoice, .choose)
        XCTAssertEqual(BillingStatus(["plan": "free", "device_choice": "paused"])?.deviceChoice, .paused)
        XCTAssertNil(BillingStatus(["plan": "plus", "device_choice": .null])?.deviceChoice)
    }
}
