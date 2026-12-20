import XCTest
@testable import SocialHubKit

final class WatchShareTests: XCTestCase {
    private let origin = "https://example.org"

    func testPublicItemsGetAPlainLink() {
        XCTAssertEqual(WatchShare.postLink(id: "p1", origin: origin + "/"), "https://example.org/p/p1")
        XCTAssertEqual(WatchShare.gathering(kind: "event", id: "e1", audience: nil, origin: origin),
                       .publicLink("https://example.org/?panel=event:e1#events"))
        XCTAssertEqual(WatchShare.gathering(kind: "space", id: "s1", audience: .everyone, origin: origin),
                       .publicLink("https://example.org/?panel=space:s1#spaces"))
    }

    func testPrivateItemsNeverGetAPublicLink() {
        for audience in [ItemAudience.met, .close, .invited] {
            XCTAssertEqual(WatchShare.gathering(kind: "event", id: "e1", audience: audience, origin: origin), .withheld(.notPublic))
        }
    }
}
