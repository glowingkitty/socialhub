import SocialHubKit
import XCTest

final class OnDeviceModelPolicyTests: XCTestCase {
    func testAutomaticDownloadIncludesThirtyDecimalMegabytes() {
        XCTAssertTrue(OnDeviceModelPolicy.downloadsAutomatically(bytes: 30_000_000))
        XCTAssertFalse(OnDeviceModelPolicy.downloadsAutomatically(bytes: 30_000_001))
        XCTAssertFalse(OnDeviceModelPolicy.downloadsAutomatically(bytes: 0))
    }

    func testNativeTranscriberRequiresConsent() {
        XCTAssertFalse(OnDeviceModelPolicy.downloadsAutomatically(bytes: VozAssets.totalBytes))
        XCTAssertFalse(OnDeviceModelPolicy.downloadsAutomatically(bytes: TranscriptionLogic.modelBytes))
    }
}
