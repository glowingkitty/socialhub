// Interests (docs/specs/interests.md) in the fixture demo: picking by synonym, own tags (limit
// and the guidelines check), public/private visibility, the shared-interest highlight on Lena's
// profile, Amina's private interest hidden, the Interests filter with its count badge in People,
// Events and Spaces, tags on a new event, and the optional signup step. Named screenshots match
// the web states in frontend/scripts/apple-reference.mjs (interests-*).
//
// Web counterparts: frontend/tests/flows/interests.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class InterestsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Scroll `container` until `element` can be tapped.
    private func reveal(_ element: XCUIElement, in container: XCUIElement, up: Bool = true) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            if up { container.swipeUp() } else { container.swipeDown() }
        }
    }

    /// Replace the picker's search text.
    private func search(_ app: XCUIApplication, _ text: String) {
        let field = app.textFields["interest-search"]
        waitFor(field)
        let current = (field.value as? String) ?? ""
        if !current.isEmpty {
            field.tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        }
        typeText(into: field, text)
    }

    private func openAboutMe(_ app: XCUIApplication) {
        let tab = app.buttons["profile-tab-About me"]
        waitFor(tab)
        tab.tap()
    }

    private func openOwnProfile(_ app: XCUIApplication) {
        let button = app.buttons["my-profile"]
        waitFor(button)
        button.tap()
        openAboutMe(app)
    }

    private func openFilter(_ app: XCUIApplication) {
        revealControlsIfNeeded(app)
        let filter = app.buttons["open-filter"]
        waitFor(filter)
        filter.tap()
        waitFor(any(app, "filter-panel"))
    }

    // MARK: Own profile and the picker

    func testOwnProfilePickBySynonymOwnTagsCheckedAtMostFivePublicOrPrivate() {
        let app = launch()
        openOwnProfile(app)
        // Public ones first, then private ones with a lock (your own profile only).
        waitFor(any(app, "interest-chips"))
        XCTAssertEqual(any(app, "interest-chip-community_building").label, "Community")
        XCTAssertEqual(any(app, "interest-chip-climbing").value as? String, "private")
        XCTAssertTrue(any(app, "interest-chip-climbing").label.hasPrefix("Climbing, private"))
        XCTAssertEqual(any(app, "interest-chip-custom:Sourdough baking").value as? String, "private")
        XCTAssertFalse(any(app, "interests-in-common").exists, "nothing is “shared” on your own profile")

        // Interests are edited right in About me (no Edit profile page since 5 Dec 2026).
        let edit = app.buttons["own-about-edit-interests"]
        reveal(edit, in: app.scrollViews["own-profile"])
        XCTAssertEqual(edit.label, "Edit interests")
        edit.tap()
        waitFor(any(app, "interests-editor"))
        let page = app.scrollViews["own-profile"]
        reveal(app.textFields["interest-search"], in: page)

        // Synonyms: "trekking" finds Hiking.
        search(app, "trekking")
        let hiking = app.buttons["interest-option-hiking"]
        waitFor(hiking)
        XCTAssertEqual(hiking.label, "Hiking matches “trekking”")
        hiking.tap()
        XCTAssertEqual(any(app, "interest-selected-hiking").value as? String, "public")
        // A typed curated synonym is the curated interest, not an own tag.
        search(app, "soccer")
        waitFor(app.buttons["interest-option-football"])
        XCTAssertEqual(app.buttons["interest-option-football"].label, "Football matches “soccer”")
        XCTAssertFalse(app.buttons["interest-add-custom"].exists)

        // A tag that breaks the guidelines is not added, with a friendly reason.
        search(app, "beating up people")
        app.buttons["interest-add-custom"].tap()
        let alert = any(app, "interest-alert")
        waitFor(alert)
        XCTAssertTrue(alert.label.contains("can’t be used on SocialHub"))
        XCTAssertFalse(any(app, "interest-selected-custom:beating up people").exists)

        // Own tags: one exists; four more fit (each starts private), the sixth is refused.
        for tag in ["Tram spotting", "Night swimming", "Mushroom foraging", "Choir singing"] {
            search(app, tag)
            let add = app.buttons["interest-add-custom"]
            waitFor(add)
            XCTAssertEqual(add.label, "Add “\(tag)” as your own tag")
            add.tap()
            let chip = any(app, "interest-selected-custom:\(tag)")
            waitFor(chip)
            XCTAssertEqual(chip.value as? String, "private")
        }
        XCTAssertEqual(any(app, "interest-count").label, "5 of 30 interests · 5 of 5 own tags")
        search(app, "Kite building")
        waitFor(app.buttons["interest-add-custom"])
        XCTAssertFalse(app.buttons["interest-add-custom"].isEnabled)
        XCTAssertEqual(any(app, "interest-hint").label, "You already have 5 own tags. Remove one to add another.")

        // Make an own tag public (checked again for public use), and remove Design.
        let visibility = app.buttons["interest-visibility-custom:Tram spotting"]
        reveal(visibility, in: page, up: false)
        XCTAssertEqual(visibility.label, "Tram spotting: private. Make it public")
        visibility.tap()
        let tram = any(app, "interest-selected-custom:Tram spotting")
        XCTAssertEqual(tram.value as? String, "public")
        app.buttons["Remove Design"].tap()
        XCTAssertFalse(any(app, "interest-selected-design").exists)
        let save = app.buttons["interests-save"]
        reveal(save, in: page)
        save.tap()
        waitFor(any(app, "interests-save-note"))
        app.buttons["interests-done"].tap()

        // Saved: public ones first (Tram spotting is now public), then the private ones.
        waitFor(any(app, "interest-chip-hiking"))
        XCTAssertFalse(any(app, "interest-chip-design").exists)
        XCTAssertEqual(any(app, "interest-chip-custom:Tram spotting").value as? String, "")
        XCTAssertEqual(any(app, "interest-chip-custom:Night swimming").value as? String, "private")
        let chips = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'interest-chip-'"))
        let order = (0..<chips.count).map { chips.element(boundBy: $0).identifier }
        XCTAssertEqual(Array(order.prefix(4)), ["interest-chip-community_building", "interest-chip-outdoors", "interest-chip-hiking",
                                         "interest-chip-custom:Tram spotting"])
    }

    // MARK: Other people's profiles

    func testSharedHighlightOnLenaPrivateHiddenOnAminaOwnTagMatchesByText() {
        var app = launch(extra: ["-SHOpenPerson", "lena"])
        openAboutMe(app)
        waitFor(any(app, "interest-chips"))
        // Climbing is private to Lena's connections and one of yours: highlighted.
        let climbing = any(app, "interest-chip-climbing")
        XCTAssertEqual(climbing.value as? String, "shared")
        XCTAssertTrue(climbing.label.contains("you both like this"))
        XCTAssertEqual(any(app, "interest-chip-art").value as? String, "")
        XCTAssertEqual(any(app, "interests-in-common").label, "1 interest in common")
        app.terminate()

        // Amina hasn't met you: her private interest (Yoga) is not shown.
        app = launch(extra: ["-SHOpenPerson", "amina"])
        openAboutMe(app)
        waitFor(any(app, "interest-chip-gardening"))
        XCTAssertTrue(any(app, "interest-chip-photography").exists)
        XCTAssertTrue(any(app, "interest-chip-food").exists)
        XCTAssertFalse(any(app, "interest-chip-yoga").exists)
        app.terminate()

        // Christopher: an own tag matches yours by its text ("sourdough baking" = "Sourdough baking").
        app = launch(extra: ["-SHOpenPerson", "christopher"])
        openAboutMe(app)
        waitFor(any(app, "interest-chip-custom:sourdough baking"))
        XCTAssertEqual(any(app, "interest-chip-custom:sourdough baking").value as? String, "shared")
    }

    // MARK: Filters

    func testPeopleInterestsFilterWithCountBadgePrivateOnesOnlyForPeopleYouHaveMet() {
        let app = launch()
        waitFor(app.scrollViews["people-list"])
        openFilter(app)
        // Yoga is only Amina's private interest (not met): not an option.
        XCTAssertFalse(app.buttons["interest-yoga"].exists)
        let climbing = app.buttons["interest-climbing"]
        waitFor(climbing)
        XCTAssertTrue(climbing.label.hasPrefix("Climbing"))
        climbing.tap()
        app.buttons["filter-apply"].tap()
        let filter = app.buttons["open-filter"]
        revealControlsIfNeeded(app)
        XCTAssertEqual(filter.value as? String, "1 active filter")
        waitFor(app.buttons["person-lena"])
        XCTAssertFalse(app.buttons["person-christopher"].exists)
        XCTAssertFalse(app.buttons["person-amina"].exists)

        openFilter(app)
        app.buttons["interest-board_games"].tap()
        app.buttons["people-filter-met"].tap()
        app.buttons["filter-apply"].tap()
        revealControlsIfNeeded(app)
        XCTAssertEqual(filter.value as? String, "3 active filters")
        waitFor(app.buttons["person-christopher"])

        openFilter(app)
        app.buttons["filter-reset"].tap()
        app.buttons["filter-apply"].tap()
        revealControlsIfNeeded(app)
        XCTAssertEqual(filter.value as? String ?? "", "")
    }

    func testEventsAndSpacesCarryInterestTagsAndFilterByThemWithTheCountBadge() {
        var app = launch(section: "events")
        openFilter(app)
        app.buttons["interest-repair"].tap()
        app.buttons["show-results"].tap()
        revealControlsIfNeeded(app)
        XCTAssertEqual(app.buttons["open-filter"].value as? String, "1 active filter")
        let repair = app.buttons["View Evening Bike Repair"]
        waitFor(repair)
        XCTAssertFalse(app.buttons["View Sunday Drawing Circle"].exists)
        repair.tap()
        waitFor(any(app, "interest-chip-cycling"))
        XCTAssertTrue(any(app, "interest-chip-repair").exists)
        app.terminate()

        app = launch(section: "spaces")
        openFilter(app)
        app.buttons["interest-board_games"].tap()
        app.buttons["show-results"].tap()
        revealControlsIfNeeded(app)
        XCTAssertEqual(app.buttons["open-filter"].value as? String, "1 active filter")
        waitFor(app.buttons["View Common Ground Café"])
        XCTAssertFalse(app.buttons["View The Open Studio"].exists)
    }

    func testAddingAnEventWithCuratedInterestTagsThenFilterable() {
        let app = launch(section: "events")
        revealControlsIfNeeded(app)
        app.buttons["add-fab"].tap()
        waitFor(any(app, "event-composer"))
        typeText(into: app.textFields["event-title"], "Bouldering meetup")
        typeText(into: app.textFields["event-address"], "Ostbahnhof, Berlin")
        let field = app.textFields["interest-search"]
        for _ in 0..<8 where !(field.exists && field.isHittable) { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        search(app, "bouldering")
        let climbing = app.buttons["interest-option-climbing"]
        waitFor(climbing)
        XCTAssertEqual(climbing.label, "Climbing matches “bouldering”")
        climbing.tap()
        // Events take curated interests only: no own tags.
        search(app, "Sourdough baking")
        XCTAssertFalse(app.buttons["interest-add-custom"].exists)
        XCTAssertEqual(any(app, "interest-count").label, "1 of 5 interests")
        let save = app.buttons["event-save"]
        reveal(save, in: app.scrollViews.firstMatch)
        save.tap()
        waitFor(app.staticTexts["Event created."])
        waitFor(any(app, "interest-chip-climbing"))
        if app.buttons["task-back"].exists { app.buttons["task-back"].tap() }

        openFilter(app)
        app.buttons["interest-climbing"].tap()
        app.buttons["show-results"].tap()
        waitFor(app.buttons["View Bouldering meetup"])
    }

    func testTheOptionalInterestsStep() {
        let app = launch(extra: ["-SHSignupInterests"])
        let step = any(app, "profile-interests-step")
        waitFor(step)
        XCTAssertEqual(any(app, "profile-interests-progress").label, "Optional")
        XCTAssertEqual(any(app, "profile-interests-title").label, "What are you into?")
        XCTAssertEqual(app.buttons["profile-interests-skip"].label, "Skip for now")
        search(app, "jogging")
        let running = app.buttons["interest-option-running"]
        waitFor(running)
        XCTAssertEqual(running.label, "Running matches “jogging”")
        running.tap()
        let save = app.buttons["interests-save"]
        XCTAssertEqual(save.label, "Save and continue")
        save.tap()
        XCTAssertTrue(step.waitForNonExistence(timeout: 3))
        waitFor(app.staticTexts["Add your people"])
        snapshot(app, "\(device)-light-contact-import-onboarding")
        app.buttons["Skip for now"].tap()
        openOwnProfile(app)
        waitFor(any(app, "interest-chip-running"))
    }

    // MARK: Screenshots

    /// Named screenshots for the web comparison, light and dark.
    func testInterestsScreenshots() {
        for appearance in ["light", "dark"] {
            var app = launch(appearance: appearance)
            openOwnProfile(app)
            waitFor(any(app, "interest-chips"))
            let chips = any(app, "interest-chips")
            reveal(chips, in: app.scrollViews["own-profile"])
            snapshot(app, "\(device)-\(appearance)-interests-own-profile")
            let edit = app.buttons["own-about-edit-interests"]
            reveal(edit, in: app.scrollViews["own-profile"])
            edit.tap()
            waitFor(any(app, "interests-editor"))
            reveal(app.textFields["interest-search"], in: app.scrollViews["own-profile"])
            search(app, "bouldering")
            waitFor(app.buttons["interest-option-climbing"])
            snapshot(app, "\(device)-\(appearance)-interests-picker-synonym")
            app.terminate()

            app = launch(appearance: appearance, extra: ["-SHOpenPerson", "lena"])
            openAboutMe(app)
            let lena = any(app, "interest-chips")
            waitFor(lena)
            reveal(lena, in: app.scrollViews["person-profile"])
            snapshot(app, "\(device)-\(appearance)-interests-person-shared")
            app.terminate()

            app = launch(appearance: appearance)
            waitFor(app.scrollViews["people-list"])
            openFilter(app)
            app.buttons["interest-climbing"].tap()
            snapshot(app, "\(device)-\(appearance)-interests-people-filter")
            app.terminate()

            app = launch(appearance: appearance, section: "events")
            openFilter(app)
            app.buttons["interest-repair"].tap()
            snapshot(app, "\(device)-\(appearance)-interests-events-filter")
            app.terminate()

            app = launch(appearance: appearance, extra: ["-SHSignupInterests"])
            waitFor(any(app, "profile-interests-step"))
            snapshot(app, "\(device)-\(appearance)-interests-signup-step")
            app.terminate()
        }
    }
}
