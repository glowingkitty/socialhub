// Project route and the "project-detail" frames compared on Marco's Mac.
import XCTest

final class ProjectsUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    private func openRepairLibrary(_ app: XCUIApplication) {
        let marco = app.buttons["person-marco"]
        waitFor(marco)
        marco.tap()
        let projects = app.buttons["profile-tab-Projects"]
        let tabs = app.descendants(matching: .any)["profile-tabs"].firstMatch
        waitFor(tabs)
        for _ in 0..<3 where !projects.isHittable { tabs.swipeLeft() }
        waitFor(projects)
        projects.tap()
        let card = app.buttons["profile-project-repair-library"]
        let profile = app.scrollViews["person-profile"]
        for _ in 0..<3 where !card.isHittable { profile.swipeUp() }
        waitFor(card)
        card.tap()
        waitFor(app.staticTexts["The repair library"])
    }

    func testProjectPageFollowAndReturnToProfile() {
        let app = launch()
        openRepairLibrary(app)
        let breadcrumb = app.buttons["breadcrumb"]
        let follow = app.buttons["project-follow"]
        waitFor(follow)
        waitFor(breadcrumb)
        XCTAssertEqual(breadcrumb.label, "Back to Projects")
        XCTAssertFalse(app.buttons["Close project"].exists)
        waitFor(app.buttons["open-menu"])
        follow.tap()
        XCTAssertEqual(follow.label, "Following project")
        follow.tap()
        XCTAssertEqual(follow.label, "Follow project")

        let page = app.descendants(matching: .any)["project-detail"].firstMatch
        let relatedEvent = app.buttons["project-event-crafting"]
        for _ in 0..<4 where !relatedEvent.isHittable { page.swipeUp() }
        waitFor(relatedEvent)
        XCTAssertTrue(breadcrumb.isHittable)
        relatedEvent.tap()
        waitFor(app.staticTexts["Neurodivergent Crafting Night"])
        breadcrumb.tap()
        waitFor(follow)
        breadcrumb.tap()
        waitFor(app.buttons["profile-project-repair-library"])
        XCTAssertTrue(app.buttons["profile-tab-Projects"].isSelected)
    }

    func testProjectDetailScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            openRepairLibrary(app)
            waitFor(app.buttons["project-follow"])
            snapshot(app, "\(device)-\(appearance)-project-detail")
            app.terminate()
        }
    }
}
