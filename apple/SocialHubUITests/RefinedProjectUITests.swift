// Projects in the refined design: create, edit and delete on one page, the card in a profile and the
// opened project.
//
// Web counterparts: frontend/tests/components/refined-projects.spec.ts, frontend/src/lib/components/ProjectOpen.tsx
import XCTest

final class RefinedProjectUITests: SocialHubUITestCase {
    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func ownProjects(appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, extra: ["-SHLook", "refined"])
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        openProjects(app)
        return app
    }

    private func openProjects(_ app: XCUIApplication) {
        let tab = app.buttons["profile-tab-Projects"]
        let tabs = any(app, "profile-tabs")
        waitFor(tabs)
        for _ in 0..<3 where !tab.isHittable { tabs.swipeLeft() }
        tab.tap()
    }

    private func openLenasProject(appearance: String = "light", media: String? = nil) -> XCUIApplication {
        let extra = ["-SHLook", "refined", "-SHOpenPerson", "lena"]
        let app = media.map { launch(appearance: appearance, extra: extra, media: $0) } ?? launch(appearance: appearance, extra: extra)
        openProjects(app)
        let card = app.buttons["profile-project-open-sketchbook"]
        waitFor(card)
        for _ in 0..<6 where !card.isHittable { app.swipeUp(velocity: .slow) }
        card.tap()
        waitFor(app.staticTexts["project-title"])
        return app
    }

    func testAProjectIsCreatedEditedAndDeleted() {
        let app = ownProjects()
        waitFor(app.buttons["profile-new-project"])
        app.buttons["profile-new-project"].tap()
        let title = app.textFields["project-title"]
        waitFor(title)
        XCTAssertFalse(app.buttons["project-save"].isEnabled)
        typeText(into: title, "Repair café\n")

        // A wrong link is named, opens its field again and nothing is created.
        app.buttons["project-tool-links"].tap()
        let link = app.textFields["project-link-1"]
        waitFor(link)
        typeText(into: link, "ftp://example.org\n")
        app.buttons["project-tool-links"].tap()
        XCTAssertTrue(link.waitForNonExistence(timeout: 3))
        app.buttons["project-save"].tap()
        waitFor(app.staticTexts["item-error"])
        waitFor(link)
        app.buttons["project-link-remove-1"].tap()
        app.buttons["project-save"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))

        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'View project Repair café'")).firstMatch
        waitFor(card)
        for _ in 0..<6 where !card.isHittable { app.swipeUp(velocity: .slow) }
        card.tap()
        waitFor(app.buttons["project-edit"])
        app.buttons["project-edit"].tap()
        waitFor(app.buttons["project-delete"])
        app.buttons["project-delete"].tap()
        waitFor(app.buttons["project-delete-keep"])
        app.buttons["project-delete-keep"].tap()
        waitFor(app.buttons["project-save"])
        app.buttons["project-delete"].tap()
        waitFor(app.buttons["project-delete-confirm"])
        app.buttons["project-delete-confirm"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["project-title"].exists)
    }

    func testSomebodyElsesProjectCanBeSharedAndShowsItsSections() {
        let app = openLenasProject()
        XCTAssertTrue(app.buttons["share-project"].exists)
        XCTAssertFalse(app.buttons["project-edit"].exists)
        XCTAssertFalse(app.buttons["project-add-post"].exists)
        app.buttons["project-tab-events"].tap()
        XCTAssertTrue(app.buttons["project-tab-events"].isSelected)
        waitFor(app.buttons["event-drawing-circle"])
        app.buttons["project-people"].tap()
        XCTAssertTrue(app.staticTexts["project-title"].waitForNonExistence(timeout: 5))
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            var app = openLenasProject(appearance: appearance)
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-refined-project-open")
            app.buttons["project-tab-about"].tap()
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-refined-project-about")
            app.terminate()

            app = ownProjects(appearance: appearance)
            waitFor(app.buttons["profile-new-project"])
            snapshot(app, "\(device)-\(appearance)-refined-projects")
            app.buttons["profile-new-project"].tap()
            waitFor(app.textFields["project-title"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-refined-project-form")
            app.terminate()
        }
    }

    func testAnOpenedProjectWithoutSamplePictures() {
        let app = openLenasProject(media: "none")
        snapshot(app, "\(device)-light-refined-project-open-media-off")
    }
}
