// Your own About me edited in place (owner request, 5 Dec 2026; web tests/flows/own-about.spec.ts):
// no Edit profile button, the header name jumps to the name field, ONE audience switch ("People
// you’ve met" / "Everyone") shows one version of each field, the text, city and name are edited
// and saved in place and kept, "Ways to reach me" always shows its heading and + (also with no
// entries), a new way to reach you is private on the met tab and can be shown to everyone (globe)
// or hidden from everyone on the Everyone tab, no re-upload prompt or stray Replace on the own
// profile, camera badges never on someone else's profile, other people's "From" line has only a
// city, and the profile Events and Projects tabs say what is empty and use the shared +.
// Screenshots own-about-met, own-about-everyone and own-about-messengers-empty match
// frontend/scripts/apple-reference.mjs.
// The camera badges on your own picture and background need a signed-in account (live core),
// covered by the web's tests/real/own-about.spec.ts; here only their absence is checked.
//
// Written, not run (apple/README.md "Written but unrun"): Apple tests are not run on the Mac.
import XCTest

final class OwnAboutUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        let page = app.scrollViews.firstMatch
        for _ in 0..<12 where !(target.exists && target.isHittable) { page.swipeUp() }
    }

    private func openOwnAbout(_ app: XCUIApplication) {
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        let tab = app.buttons["profile-tab-About me"]
        waitFor(tab)
        tab.tap()
        // The page's first control: its own container may merge with the tab content around it.
        waitFor(any(app, "about-audience"))
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.buttons["profile-tab-\(name)"]
        let tabs = any(app, "profile-tabs")
        waitFor(tabs)
        // One swipe moves one tab further. A sliver at the edge counts as hittable but takes no tap.
        for _ in 0..<5 where !tab.isHittable || tab.frame.maxX > tabs.frame.maxX { tabs.swipeLeft() }
        tab.tap()
    }

    func testNoEditProfileButtonAndTheNameEditsInPlace() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        waitFor(app.buttons["profile-name"])
        XCTAssertFalse(app.buttons["edit-profile"].exists)
        // The fixtures demo has no editable account pictures: no camera badges.
        XCTAssertFalse(any(app, "profile-picture-badge").exists)
        XCTAssertFalse(any(app, "profile-background-badge").exists)

        // The name jumps to About me and starts editing the private name.
        app.buttons["profile-name"].tap()
        let field = app.textFields["name-private-input"]
        waitFor(field)
        XCTAssertEqual(field.value as? String, "Alex")
        field.typeText(" B.")
        app.buttons["name-private-save"].tap()
        waitFor(any(app, "name-private-saved"))
        XCTAssertEqual(app.buttons["profile-name"].label, "Alex B.")
    }

    private func revealAbove(_ app: XCUIApplication, _ target: XCUIElement) {
        let page = app.scrollViews.firstMatch
        for _ in 0..<12 where !(target.exists && target.isHittable) { page.swipeDown() }
    }

    /// Picks a tab of the audience switch at the top of own About me.
    private func audience(_ app: XCUIApplication, _ tab: String) {
        let button = app.buttons["about-audience-\(tab)"]
        revealAbove(app, button)
        waitFor(button)
        button.tap()
        XCTAssertTrue(button.isSelected)
    }

    func testOneAudienceSwitchShowsOneVersionOfEachField() {
        let app = launch()
        openOwnAbout(app)
        // Default: People you've met, with one note at the top and no per-field captions.
        waitFor(any(app, "about-audience"))
        XCTAssertTrue(app.buttons["about-audience-met"].isSelected)
        XCTAssertEqual(app.buttons["about-audience-met"].label, "People you’ve met")
        XCTAssertEqual(app.buttons["about-audience-public"].label, "Everyone")
        XCTAssertEqual(any(app, "about-audience-note").label, "End-to-end encrypted. Only people you’ve met can read it.")
        XCTAssertTrue(any(app, "about-private").exists)
        XCTAssertFalse(any(app, "about-public").exists)
        XCTAssertTrue(any(app, "city-private").exists)
        XCTAssertFalse(any(app, "city-public").exists)
        XCTAssertFalse(app.staticTexts["Shown on your public profile. Checked against the community guidelines before it’s saved."].exists)
        snapshot(app, "own-about-met")

        // Everyone: the public versions only.
        audience(app, "public")
        XCTAssertEqual(any(app, "about-audience-note").label, "Shown on your public profile. Checked against the community guidelines.")
        waitFor(any(app, "about-public"))
        XCTAssertFalse(any(app, "about-private").exists)
        XCTAssertTrue(any(app, "city-public").exists)
        XCTAssertFalse(any(app, "city-private").exists)
        reveal(app, any(app, "name-public"))
        XCTAssertFalse(any(app, "name-private").exists)
        revealAbove(app, app.buttons["about-audience-public"])
        snapshot(app, "own-about-everyone")

        // Back to People you've met.
        audience(app, "met")
        waitFor(any(app, "about-private"))
        XCTAssertFalse(any(app, "about-public").exists)
    }

    func testAboutCityAndPublicNameAreSavedInPlaceAndKept() {
        let app = launch()
        openOwnAbout(app)
        waitFor(any(app, "about-private"))

        // A little about me, for people you've met: tap, type, ✓ Save.
        app.buttons["about-private-value"].tap()
        let about = app.textViews["about-private-input"].exists ? app.textViews["about-private-input"] : app.textFields["about-private-input"]
        waitFor(about)
        waitFor(any(app, "about-private-count"))
        let current = (about.value as? String) ?? ""
        about.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + "Bread, bikes and a little choir.")
        XCTAssertEqual(any(app, "about-private-count").label, "31 of 1000 characters")
        app.buttons["about-private-save"].tap()
        waitFor(any(app, "about-private-saved"))
        XCTAssertEqual(app.buttons["about-private-value"].label, "People you’ve met: Bread, bikes and a little choir.. Edit")

        // Home city with a suggestion.
        let city = app.buttons["city-private-value"]
        reveal(app, city)
        city.tap()
        let cityField = app.textFields["city-private-input"]
        waitFor(cityField)
        let typed = (cityField.value as? String) ?? ""
        cityField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count) + "Berl")
        let option = app.buttons["Berlin, Germany"]
        waitFor(option)
        option.tap()
        waitFor(any(app, "city-private-saved"))

        // Everyone: Cancel restores the text.
        audience(app, "public")
        let publicAbout = app.buttons["about-public-value"]
        reveal(app, publicAbout)
        publicAbout.tap()
        waitFor(app.buttons["about-public-cancel"])
        app.buttons["about-public-cancel"].tap()
        XCTAssertEqual(app.buttons["about-public-value"].label, "Write something for everyone. Everyone")

        // The public display name; leaving the field (another field) saves it.
        let publicName = app.buttons["name-public-value"]
        reveal(app, publicName)
        publicName.tap()
        let nameField = app.textFields["name-public-input"]
        waitFor(nameField)
        nameField.typeText("Alex the maker")
        let other = app.buttons["city-public-value"]
        revealAbove(app, other)
        other.tap()
        waitFor(any(app, "name-public-saved"))

        // Kept after leaving About me and coming back (the switch starts on People you've met).
        openTab(app, "Posts")
        openTab(app, "About me")
        waitFor(any(app, "own-about"))
        XCTAssertTrue(app.buttons["about-audience-met"].isSelected)
        XCTAssertTrue(app.buttons["about-private-value"].label.contains("Bread, bikes and a little choir."))
        XCTAssertTrue(app.buttons["city-private-value"].label.contains("Berlin, Germany"))
        audience(app, "public")
        reveal(app, app.buttons["name-public-value"])
        XCTAssertTrue(app.buttons["name-public-value"].label.contains("Alex the maker"))
        snapshot(app, "\(device)-light-own-about-edit")
    }

    func testWaysToReachYouShowTheHeadingAndPlusWithNoEntries() {
        let app = launch()
        openOwnAbout(app)
        let messengers = any(app, "own-shared-messengers")
        waitFor(messengers)
        XCTAssertTrue(app.staticTexts["Ways to reach me"].exists)
        let add = app.buttons["private-add"]
        waitFor(add)
        XCTAssertEqual(add.label, "Add a way to reach you")
        // The fixtures demo has no ways to reach you yet: the met hint.
        let hint = any(app, "own-shared-hint")
        waitFor(hint)
        XCTAssertEqual(hint.label, "Add how people you’ve met can reach you.")
        snapshot(app, "own-about-messengers-empty")
        audience(app, "public")
        XCTAssertEqual(any(app, "own-shared-hint").label, "Add a link everyone can see on your public profile.")
        XCTAssertTrue(app.buttons["private-add"].exists)
    }

    func testAWayToReachYouIsPrivateOnTheMetTabAndCanBeShownToEveryone() {
        let app = launch()
        openOwnAbout(app)
        waitFor(any(app, "own-shared-messengers"))
        // Met tab: + adds a private entry; no "Show to everyone" checkbox any more.
        app.buttons["private-add"].tap()
        app.buttons["private-type-telegram"].tap()
        typeText(into: app.textFields["private-input"], "ari_bikes")
        XCTAssertFalse(app.buttons["private-public-toggle"].exists)
        app.buttons["private-save"].tap()
        waitFor(any(app, "own-shared-status"))
        XCTAssertEqual(any(app, "own-shared-status").label, "Saved. People you’ve met can see it, end-to-end encrypted.")
        let circle = app.buttons["messenger-telegram"]
        waitFor(circle)
        XCTAssertTrue(circle.label.hasPrefix("Open Telegram"), "the circle opens its link")
        XCTAssertFalse(any(app, "messenger-public-telegram").exists)
        XCTAssertFalse(any(app, "own-shared-hint").exists, "no hint once there are entries")

        // Everyone tab: not public yet; the add form offers it as a chip.
        audience(app, "public")
        XCTAssertFalse(app.buttons["messenger-telegram"].exists)
        app.buttons["private-add"].tap()
        let chip = app.buttons["private-show-telegram"]
        waitFor(chip)
        XCTAssertTrue(chip.label.hasPrefix("Show Telegram") && chip.label.hasSuffix("to everyone"))
        chip.tap()
        waitFor(app.buttons["messenger-telegram"])
        XCTAssertEqual(any(app, "own-shared-status").label, "Saved. Everyone can see it on your public profile.")

        // + on the Everyone tab adds one and makes it public.
        app.buttons["private-add"].tap()
        app.buttons["private-type-instagram"].tap()
        typeText(into: app.textFields["private-input"], "ari.bikes")
        app.buttons["private-save"].tap()
        waitFor(app.buttons["messenger-instagram"])
        XCTAssertEqual(any(app, "own-shared-status").label, "Saved. Everyone can see it on your public profile.")

        // × on the Everyone tab hides it from everyone; it stays for people you've met.
        app.buttons["private-edit-toggle"].tap()
        let hide = app.buttons["private-remove-telegram"]
        waitFor(hide)
        XCTAssertTrue(hide.label.hasPrefix("Hide Telegram") && hide.label.hasSuffix("from everyone"))
        hide.tap()
        XCTAssertFalse(app.buttons["messenger-telegram"].waitForExistence(timeout: 2) && app.buttons["messenger-telegram"].isHittable)
        if app.buttons["private-edit-toggle"].exists && app.buttons["private-edit-toggle"].isSelected {
            app.buttons["private-edit-toggle"].tap()
        }
        audience(app, "met")
        waitFor(app.buttons["messenger-telegram"])
        XCTAssertFalse(any(app, "messenger-public-telegram").exists)
        XCTAssertTrue(any(app, "messenger-public-instagram").exists, "a small globe marks a public one")
    }

    func testNoReUploadPromptOrStrayReplaceOnTheOwnProfile() {
        // Owner correction (5 Dec 2026): the "Upload your picture again …" line and its Replace are gone.
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        waitFor(app.buttons["profile-tab-About me"])
        let prompt = NSPredicate(format: "label CONTAINS 'sharper full-screen'")
        XCTAssertEqual(app.descendants(matching: .any).matching(prompt).count, 0)
        XCTAssertFalse(any(app, "legacy-picture-prompt").exists)
        XCTAssertFalse(app.buttons["legacy-picture-replace"].exists)
        XCTAssertFalse(app.buttons["Replace"].exists, "no free Replace button on the own profile")
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertEqual(app.descendants(matching: .any).matching(prompt).count, 0)
        XCTAssertFalse(app.buttons["Replace"].exists)
    }

    func testEventsAndProjectsTabsSayWhatIsEmptyAndUseTheSharedPlus() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        openTab(app, "Events")
        let addEvent = app.buttons["profile-new-event"]
        waitFor(addEvent)
        XCTAssertEqual(addEvent.label, "Create event")
        if app.staticTexts["No events match your search."].exists {
            XCTFail("with no search, an empty tab says what is missing")
        }
        addEvent.tap()
        waitFor(any(app, "event-composer"))
        app.terminate()

        // Someone else's profile: no + and the short empty texts.
        let other = launch(extra: ["-SHOpenPerson", "lena"])
        openTab(other, "Projects")
        XCTAssertFalse(other.buttons["profile-new-project"].exists)
        let empty = any(other, "profile-projects-empty")
        if empty.waitForExistence(timeout: 3) { XCTAssertEqual(empty.label, "No projects yet.") }
        XCTAssertFalse(other.staticTexts["No shared projects to show yet."].exists)
    }

    func testOtherPeoplesAboutShowsOnlyACityAndNoBadges() {
        let app = launch(extra: ["-SHOpenPerson", "lena"])
        waitFor(app.buttons["profile-tab-About me"])
        XCTAssertFalse(any(app, "profile-picture-badge").exists)
        XCTAssertFalse(any(app, "profile-background-badge").exists)
        app.buttons["profile-tab-About me"].tap()
        let from = any(app, "profile-about-city")
        waitFor(from)
        XCTAssertTrue(from.label.hasPrefix("From "))
        XCTAssertFalse(from.label.contains("@"), "no handle in the From line")
        XCTAssertFalse(any(app, "own-about").exists)
    }
}
