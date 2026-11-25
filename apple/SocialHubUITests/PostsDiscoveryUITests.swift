// Web counterparts: frontend/tests/flows/posts-discovery.spec.ts and the composer reference states.
import XCTest

final class PostsDiscoveryUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testDiscoveryComposerAndOwnPostRoutes() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let field = element(app, "post-text-input")
            waitFor(field)
            XCTAssertFalse(app.staticTexts["Your posts"].exists)
            XCTAssertFalse(element(app, "post-my-community-note").exists)
            XCTAssertFalse(element(app, "post-demo-post-balcony-morning").exists)
            snapshot(app, "\(device)-\(appearance)-posts-composer")

            app.buttons["add-fab"].tap()
            expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)
            waitForExpectations(timeout: 5)
            typeText(into: field, "I’ll bring a spare lamp to the repair meetup.")
            app.buttons["share-post"].tap()
            waitFor(element(app, "own-profile"))
            let published = app.staticTexts["I’ll bring a spare lamp to the repair meetup."]
            waitFor(published)
            XCTAssertTrue(published.isHittable)
            XCTAssertGreaterThan(published.frame.minY, app.buttons["profile-back"].frame.maxY)
            snapshot(app, "\(device)-\(appearance)-own-post-published")
            app.buttons["profile-back"].tap()
            waitFor(element(app, "posts-list"))
            XCTAssertFalse(published.exists)

            app.buttons["my-profile"].tap()
            waitFor(element(app, "own-profile"))
            let profileAdd = app.buttons["profile-post-add"]
            waitFor(profileAdd)
            profileAdd.tap()
            let ownField = element(app, "own-profile").descendants(matching: .any)["post-text-input"].firstMatch
            waitFor(ownField)
            expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: ownField)
            waitForExpectations(timeout: 5)
            snapshot(app, "\(device)-\(appearance)-own-posts-composer")
            typeText(into: ownField, "A draft from my profile.")
            element(app, "own-profile").buttons["share-post"].tap()
            waitFor(app.staticTexts["A draft from my profile."])
            app.buttons["profile-back"].tap()
            waitFor(profileAdd)
            app.buttons["profile-back"].tap()

            let notice = element(app, "post-comment-notice")
            waitFor(notice)
            notice.tap()
            waitFor(element(app, "post-my-workbench-update"))
            let comment = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'bring my lamp'")).firstMatch
            waitFor(comment)
            XCTAssertTrue(comment.isHittable)
            snapshot(app, "\(device)-\(appearance)-own-post-comments")
            app.terminate()
        }
    }

    func testColdOwnPostLinkAndOtherProfilesHaveNoComposer() {
        let app = launch(extra: ["-SHOpenURL", "socialhub://profile/own/posts/my-workbench-update?comments=1"])
        waitFor(element(app, "post-my-workbench-update"))
        waitFor(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'bring my lamp'")).firstMatch)
        app.buttons["profile-back"].tap()
        waitFor(app.buttons["tab-people"])
        app.buttons["tab-people"].tap()
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        let profile = element(app, "person-profile")
        waitFor(profile)
        XCTAssertFalse(profile.descendants(matching: .any)["post-composer"].exists)
        XCTAssertFalse(app.buttons["profile-post-add"].exists)
    }
}
