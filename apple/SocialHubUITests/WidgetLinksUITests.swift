// Widgets (docs/specs/widgets.md): the links the widgets open (`socialhub://widget/…`) land on the
// chat (Message also brings up the keyboard), the post, the event and the section; no widget link
// starts a call (the call button is an App Intent). The Privacy setting "Show message previews in
// widgets" is off by default. Widgets themselves are drawn by the system: they are checked on the
// Simulator's Home Screen (apple/README.md "Widgets").
// Named states: <device>-light-widget-link-chat, -widget-link-post, -widget-link-event,
// -widget-previews-on.
// Web counterpart: none (widgets are native-only).
import XCTest

final class WidgetLinksUITests: SocialHubUITestCase {
    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func testChatLinkOpensTheChat() throws {
        let app = launch(section: "people")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://widget/chat/lena")))
        waitFor(any(app, "chat-screen"))
        snapshot(app, "\(device)-light-widget-link-chat")
    }

    func testMessageLinkOpensTheChat() throws {
        let app = launch(section: "posts")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://widget/chat/sofia/compose")))
        waitFor(any(app, "chat-screen"))
    }

    func testPostAndEventLinksOpenTheirPages() throws {
        let app = launch(section: "chats")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://widget/post/drawing")))
        waitFor(any(app, "post-detail"))
        snapshot(app, "\(device)-light-widget-link-post")
        app.open(try XCTUnwrap(URL(string: "socialhub://widget/event/drawing-circle")))
        waitFor(any(app, "event-cover"))
        snapshot(app, "\(device)-light-widget-link-event")
    }

    func testCallAndUnknownLinksDoNothing() throws {
        let app = launch(section: "people")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://widget/call/lena")))
        app.open(try XCTUnwrap(URL(string: "socialhub://widget/chat/nobody-here")))
        XCTAssertFalse(any(app, "chat-screen").waitForExistence(timeout: 2))
    }

    func testMessagePreviewsInWidgetsAreOffByDefault() {
        let app = launch(section: "people")
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let setting = app.buttons["widget-previews-setting"]
        waitFor(setting)
        XCTAssertEqual(setting.value as? String, "Off")
        openSettingsSheet(app, "privacy-device-more")
        XCTAssertTrue(any(app, "widget-previews-summary").label.contains("names and pictures"))
        closeSettingsSheet(app)
        setting.tap()
        XCTAssertEqual(setting.value as? String, "On")
        snapshot(app, "\(device)-light-widget-previews-on")
    }
}
