import XCTest
@testable import SocialHubKit

/// Settings → Appearance → "Default maps app" (web frontend/src/lib/maps-app.ts).
final class MapsAppTests: XCTestCase {
    private let place = MapDestination(name: "Hall", address: "Street 1", latitude: 52.5, longitude: 13.4)
    private let addressOnly = MapDestination(name: "Hall", address: "Street 1", latitude: nil, longitude: nil)

    func testGoogleIsTheDefaultAndTheChoiceIsKeptInPrivatePrefs() throws {
        let suite = "maps-app-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = PrivatePrefs.for(defaults)
        XCTAssertEqual(MapsApp.stored(prefs), .google)
        MapsApp.store(.apple, prefs)
        XCTAssertEqual(MapsApp.stored(prefs), .apple)
        XCTAssertEqual(prefs.string(forKey: "socialhub-maps-app"), "apple", "the web's key and value")
        prefs.set("waze", forKey: MapsApp.key)
        XCTAssertEqual(MapsApp.stored(prefs), .google)
    }

    func testNavigateListsTheDefaultFirst() {
        XCTAssertEqual(MapsApp.ordered(default: .google), [.google, .apple])
        XCTAssertEqual(MapsApp.ordered(default: .apple), [.apple, .google])
    }

    func testTheLiveActivityLinkOpensTheChosenApp() {
        XCTAssertEqual(MapsApp.google.navigateURL(place, googleAppInstalled: true)?.scheme, "comgooglemaps")
        let web = MapsApp.google.navigateURL(place, googleAppInstalled: false)
        XCTAssertEqual(web?.host, "www.google.com", "Google's web directions without the app")
        XCTAssertTrue(web?.absoluteString.contains("destination=52.5,13.4") ?? false)
        XCTAssertEqual(MapsApp.apple.navigateURL(place, googleAppInstalled: true)?.absoluteString, "maps://?daddr=52.5,13.4")
        XCTAssertEqual(MapsApp.apple.navigateURL(addressOnly, googleAppInstalled: false)?.absoluteString, "maps://?daddr=Street%201")
    }
}
