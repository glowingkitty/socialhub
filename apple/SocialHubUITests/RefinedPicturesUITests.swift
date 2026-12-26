// The nine screens of the refined design on iPhone, iPad and Mac, to hold beside the web
// (frontend/scripts/refined-shots.mjs). Each opens the screen as a person does and keeps a picture
// named <iphone|ipad|mac>-<light|dark>-refined-<screen>. Runs in both UI test targets.
import XCTest
#if os(iOS)
import UIKit
#endif

@MainActor
final class RefinedPicturesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private var device: String {
        #if os(macOS)
        "mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    private func start(_ section: String, appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // "YES" keeps the values in pairs: with one left over the Mac app starts without its window.
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "YES", "-SHLook", "refined", "-SHSeed", "apple-reference",
                               "-SHAppearance", appearance, "-SHSection", section, "-ApplePersistenceIgnoreState", "YES"] + extra
        app.launch()
        return app
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func open(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "Missing \(element)")
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    /// Waits for the screen and keeps its picture; pictures and maps get a moment to load.
    private func keep(_ app: XCUIApplication, _ landmark: String, _ screen: String, appearance: String = "light") {
        XCTAssertTrue(any(app, landmark).waitForExistence(timeout: 30), "\(screen): missing \(landmark)")
        Thread.sleep(forTimeInterval: 2)
        #if os(macOS)
        let picture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        #else
        let picture = XCTAttachment(screenshot: app.screenshot())
        #endif
        picture.name = "\(device)-\(appearance)-refined-\(screen)"
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testPeople() { keep(start("people"), "people-list", "people") }

    func testPeopleInTheDark() { keep(start("people", appearance: "dark"), "people-list", "people", appearance: "dark") }

    func testAPerson() { keep(start("people", extra: ["-SHOpenPerson", "lena"]), "profile-message", "person") }

    func testPosts() { keep(start("posts"), "post-composer", "posts") }

    func testEvents() { keepList("events", card: "event-crafting") }

    func testSpaces() { keepList("spaces", card: "space-xhain") }

    /// The top of the list, then the known card further down.
    private func keepList(_ section: String, card: String) {
        let app = start(section)
        XCTAssertTrue(app.firstCard(of: section).waitForExistence(timeout: 30), "\(section): no card")
        keep(app, "\(section)-list", section)
        XCTAssertTrue(app.reveal(app.buttons[card]), "\(section): missing \(card)")
    }

    func testChats() {
        let app = start("chats")
        keep(app, "chat-christopher", "chats")
        open(app.buttons["chat-christopher"].firstMatch)
        keep(app, "message-field", "chat")
    }

    func testSettings() {
        let app = start("people")
        open(app.buttons["open-menu"].firstMatch)
        keep(app, "settings-group-account", "settings")
    }

    func testSignUp() {
        let app = start("people", extra: ["-SHGuestPreview", "YES"])
        open(any(app, "guest-signup"))
        // Text inside the dialog: the button behind it would also be there if nothing had opened.
        keep(app, "guest-signup-web-only", "sign-up")
    }

    func testShareMyProfile() {
        let app = start("people")
        open(app.buttons["share-profile"].firstMatch)
        keep(app, "share-qr", "share")
    }
}
