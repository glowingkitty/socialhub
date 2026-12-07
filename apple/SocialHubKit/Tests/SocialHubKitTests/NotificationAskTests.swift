// The shared notification-permission decision (docs/specs/notification-permission.md): every case
// in the vectors the web unit spec runs too, the wording and the stored state.
// Web counterparts: frontend/tests/unit/notification-ask.vectors.json
import XCTest
@testable import SocialHubKit

private struct AskVectors: Decodable {
    struct Expect: Decodable { var card: String?; var primary: String? }
    struct DecideCase: Decodable {
        var name: String
        var moment: String
        var permission: String
        var state: NotificationAsk.State
        var expect: Expect
        var after: NotificationAsk.State
    }
    struct BannerCase: Decodable {
        var name: String
        var permission: String
        var state: NotificationAsk.State
        var expect: Bool
    }
    var decide: [DecideCase]
    var banner: [BannerCase]
}

final class NotificationAskTests: XCTestCase {
    private func vectors() throws -> AskVectors {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/notification-ask.vectors.json")
        return try JSONDecoder().decode(AskVectors.self, from: Data(contentsOf: url))
    }

    func testSharedDecideVectors() async throws {
        let file = try vectors()
        XCTAssertFalse(file.decide.isEmpty)
        for c in file.decide {
            let moment = try XCTUnwrap(NotificationAsk.Moment(rawValue: c.moment), c.name)
            let permission = try XCTUnwrap(NotificationAsk.Permission(rawValue: c.permission), c.name)
            let decision = NotificationAsk.decide(moment: moment, permission: permission, state: c.state)
            XCTAssertEqual(decision.card?.rawValue, c.expect.card, c.name)
            XCTAssertEqual(decision.primary?.rawValue, c.expect.primary, c.name)
            XCTAssertEqual(decision.state, c.after, c.name)
        }
    }

    func testSharedBannerVectors() async throws {
        let file = try vectors()
        XCTAssertFalse(file.banner.isEmpty)
        for c in file.banner {
            let permission = try XCTUnwrap(NotificationAsk.Permission(rawValue: c.permission), c.name)
            XCTAssertEqual(NotificationAsk.banner(permission: permission, state: c.state), c.expect, c.name)
        }
    }

    func testWording() async {
        XCTAssertEqual(NotificationAsk.title(.message, chatTitle: "Anna"), "Get notified when Anna replies")
        XCTAssertEqual(NotificationAsk.title(.post), "Get notified when someone comments")
        XCTAssertEqual(NotificationAsk.title(.event), "Get notified when someone joins")
        XCTAssertEqual(NotificationAsk.body(.event, card: .remind), "Notifications are off for SocialHub.")
        XCTAssertEqual(NotificationAsk.body(.post, card: .explain), "Hear about comments and likes on your posts, even when the app is closed.")
        XCTAssertEqual(NotificationAsk.primaryTitle(.prompt), "Turn on notifications")
        XCTAssertEqual(NotificationAsk.primaryTitle(.settings), "Turn on in Settings")
    }

    func testStoredStateRoundTripAndWebShape() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotificationAskTests-\(UUID().uuidString)"))
        XCTAssertEqual(NotificationAsk.load(defaults), NotificationAsk.State())
        let state = NotificationAsk.State(asked: true, reminded: [.message, .post], bannerClosed: true)
        NotificationAsk.save(state, defaults)
        XCTAssertEqual(NotificationAsk.load(defaults), state)
        // The web's localStorage shape decodes too, and unknown kinds are dropped.
        let web = #"{"asked":true,"reminded":["event","later"],"bannerClosed":false}"#
        defaults.set(web, forKey: NotificationAsk.storageKey)
        XCTAssertEqual(NotificationAsk.load(defaults), NotificationAsk.State(asked: true, reminded: [.event]))
        defaults.set("not json", forKey: NotificationAsk.storageKey)
        XCTAssertEqual(NotificationAsk.load(defaults), NotificationAsk.State())
    }
}
