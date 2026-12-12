import XCTest
@testable import SocialHubKit

/// Marco, 12 Dec 2026: post photos stayed grey placeholders. Same rules as the web
/// (frontend/tests/unit/post-media-unavailable.spec.ts).
final class LiveMediaRetryTests: XCTestCase {
    func testTwoRetriesThenNotAvailable() {
        XCTAssertEqual(LiveMediaRetry.delay(afterAttempt: 1), .seconds(2))
        XCTAssertEqual(LiveMediaRetry.delay(afterAttempt: 2), .seconds(8))
        XCTAssertNil(LiveMediaRetry.delay(afterAttempt: 3), "the third failure shows \"not available\"")
    }

    func testOnlyGoneMediaSkipsTheRetries() {
        for gone in ["410: expired", "404: not_found", "unknown_media", "media_integrity_failed", "unavailable"] {
            XCTAssertTrue(LiveMediaRetry.gone(gone), gone)
        }
        for passing in ["503: busy", "network_error", "timeout", "401: session", "The file couldn't be saved."] {
            XCTAssertFalse(LiveMediaRetry.gone(passing), passing)
        }
    }
}
