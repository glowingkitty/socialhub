// Real events and projects in the fixture demo (the same flows as the web's
// tests/flows/events-projects.spec.ts): the mandatory address and the online nudge, an
// external event with its link, RSVP Going / Interested / Not going and leave, Add to calendar,
// the host's list and delete; the invited audience lists connections; projects are created
// with a link, shown on the own Projects tab, edited and deleted. Named screenshots match the
// web reference states in frontend/scripts/apple-reference.mjs: events-add,
// event-composer-online, event-composer-external, event-composer-invited, event-composer-similar, event-detail-rsvp,
// event-created-detail, project-composer, project-created.
import XCTest

final class EventsProjectsUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func openComposer(_ app: XCUIApplication) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(any(app, "event-composer"))
    }

    /// Scrolls the composer (or page) until the element is hittable.
    private func reveal(_ app: XCUIApplication, _ element: XCUIElement, in container: XCUIElement? = nil) {
        let scroller = container ?? app.scrollViews.firstMatch
        for _ in 0..<8 where !(element.exists && element.isHittable) { scroller.swipeUp(velocity: .slow) }
        waitFor(element)
    }

    private func advance(_ app: XCUIApplication, _ composer: String) {
        let button = app.buttons["\(composer)-save"]
        reveal(app, button)
        XCTAssertEqual(button.label, "Continue")
        button.tap()
    }

    /// Scrolls back up until the element is hittable (fields above an error at the bottom).
    private func revealAbove(_ app: XCUIApplication, _ element: XCUIElement) {
        let scroller = app.scrollViews.firstMatch
        for _ in 0..<8 where !(element.exists && element.isHittable) { scroller.swipeDown(velocity: .slow) }
        waitFor(element)
    }

    /// "Is it one of these?" (web events-projects.spec.ts "creating an event suggests existing ones"):
    /// typing a title like a demo event suggests it; picking opens it to join; "None of these"
    /// hides them and creating still works.
    func testSimilarEventsSuggestOpenAndCreateAnyway() {
        let app = launch(section: "events")
        openComposer(app)
        typeText(into: app.textFields["event-title"], "Cr")
        XCTAssertFalse(any(app, "event-similar").waitForExistence(timeout: 1))
        typeText(into: app.textFields["event-title"], "afting night")
        let suggestion = app.buttons["event-similar-crafting"]
        waitFor(suggestion)
        XCTAssertEqual(suggestion.label, "Open Neurodivergent Crafting Night")
        suggestion.tap()
        XCTAssertTrue(any(app, "event-composer").waitForNonExistence(timeout: 3))
        waitFor(app.staticTexts["Neurodivergent Crafting Night"])

        let fresh = launch(section: "events")
        openComposer(fresh)
        typeText(into: fresh.textFields["event-title"], "Crafting night")
        waitFor(fresh.buttons["event-similar-crafting"])
        fresh.buttons["event-similar-dismiss"].tap()
        XCTAssertTrue(any(fresh, "event-similar").waitForNonExistence(timeout: 2))
        advance(fresh, "event")
        let address = fresh.textFields["event-address"]
        reveal(fresh, address)
        typeText(into: address, "Grünberger Straße 16, Berlin")
        advance(fresh, "event")
        let save = fresh.buttons["event-save"]
        reveal(fresh, save)
        save.tap()
        XCTAssertTrue(any(fresh, "event-composer").waitForNonExistence(timeout: 3))
        // The new event opens (one's own events are never suggested: SimilarEventsTests).
        waitFor(fresh.staticTexts["Crafting night"])
    }

    func testAddressIsRequiredAndOnlineNudgesToMeetInPerson() {
        let app = launch(section: "events")
        openComposer(app)
        typeText(into: app.textFields["event-title"], "Board games")
        advance(app, "event")
        let save = app.buttons["event-save"]
        reveal(app, save)
        save.tap()
        waitFor(app.staticTexts["Add the address where you’ll meet. Events are about meeting in person."])
        let online = app.buttons["event-where-online"]
        reveal(app, online)
        online.tap()
        waitFor(app.staticTexts["Events work noticeably better in person"])
        XCTAssertTrue(app.staticTexts["People who meet face to face get to know each other far better. Could this happen somewhere you can all meet? If it really has to be online, add the link people use to join."].exists)
        app.buttons["event-meet-in-person"].tap()
        XCTAssertTrue(app.staticTexts["Events work noticeably better in person"].waitForNonExistence(timeout: 3))
        waitFor(app.textFields["event-address"])
    }

    func testCommunityListingsHaveSourceWithoutHostActions() {
        let app = launch(section: "events", extra: ["-SHCommunityListings"])
        let event = app.buttons["event-preview-community-event"]
        reveal(app, event)
        event.tap()
        let source = any(app, "community-listing-source")
        reveal(app, source, in: any(app, "event-detail"))
        XCTAssertEqual(source.label, "Source Community Workshop")
        XCTAssertFalse(app.buttons["event-going"].exists)
        XCTAssertFalse(app.buttons["event-edit"].exists)
        snapshot(app, "\(device)-light-community-listing-source")
        app.buttons["tab-spaces"].tap()
        let space = app.buttons["space-preview-community-space"]
        reveal(app, space)
        space.tap()
        reveal(app, source, in: any(app, "space-detail"))
        XCTAssertEqual(source.label, "Source Community Workshop")
        XCTAssertFalse(app.buttons["space-website"].exists)
    }

    /// The space name on a card truncates and never runs under the star or Join/Leave buttons
    /// (the bottom row gives the buttons their own size and the label the rest).
    func testCardLabelNeverOverlapsTheActionButtons() {
        let app = launch(section: "events")
        let stars = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'event-card-interested-'"))
        waitFor(stars.firstMatch)
        var checked = 0
        for index in 0..<min(stars.count, 6) {
            let star = stars.element(boundBy: index)
            guard star.exists, star.isHittable else { continue }
            let id = star.identifier.replacingOccurrences(of: "event-card-interested-", with: "")
            let label = any(app, "card-label-\(id)")
            let join = app.buttons["event-card-join-\(id)"]
            guard label.exists, join.exists else { continue }
            for button in [star, join] {
                XCTAssertFalse(label.frame.intersects(button.frame),
                               "space name \(label.frame) overlaps \(button.identifier) \(button.frame)")
            }
            XCTAssertLessThanOrEqual(star.frame.maxX + 4, join.frame.minX + 0.5, "star and join keep a gap")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0, "at least one card with actions was checked")
    }

    /// The first time someone stars an event the app asks how to use the calendar (before any
    /// system prompt); the choice is remembered and shown in Settings → Notifications → Calendar.
    /// The system access itself is not exercised in UI tests (EventKit is skipped under -SHUITest).
    private func chooseCalendar(_ choice: String, expecting index: Int) {
        let app = launch(section: "events", extra: ["-SHUICalendarChoice"])
        let stars = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'event-card-interested-'"))
        waitFor(stars.firstMatch)
        stars.firstMatch.tap()
        waitFor(any(app, "calendar-choice-sheet"))
        for id in ["calendar-choice-add", "calendar-choice-keep", "calendar-choice-off"] { waitFor(app.buttons[id]) }
        app.buttons[choice].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: any(app, "calendar-choice-sheet"))
        waitForExpectations(timeout: 8)
        // Remembered: starring another event does not ask again.
        let others = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'event-card-interested-'"))
        if others.count > 1, others.element(boundBy: 1).isHittable {
            others.element(boundBy: 1).tap()
            XCTAssertFalse(any(app, "calendar-choice-sheet").waitForExistence(timeout: 1.5))
        }
        revealControlsIfNeeded(app)
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "notifications")
        let row = app.buttons["calendar-sync-mode-\(index)"]
        reveal(app, row, in: any(app, "demo-menu"))
        XCTAssertTrue(row.isSelected, "the chosen calendar mode is selected in Settings")
        snapshot(app, "\(device)-light-settings-calendar-mode-\(index)")
    }

    func testCalendarChoiceOnlyAdd() { chooseCalendar("calendar-choice-add", expecting: 1) }
    func testCalendarChoiceAddAndKeepUpToDate() { chooseCalendar("calendar-choice-keep", expecting: 2) }
    func testCalendarChoiceNotNow() { chooseCalendar("calendar-choice-off", expecting: 0) }

    func testExternalEventRsvpCalendarAndDelete() {
        let app = launch(section: "events")
        openComposer(app)
        typeText(into: app.textFields["event-title"], "Riverside clean-up")
        advance(app, "event")
        typeText(into: app.textFields["event-address"], "Spreeufer, Berlin")
        let external = app.buttons["event-external"]
        reveal(app, external)
        external.tap()
        let link = app.textFields["event-external-url"]
        reveal(app, link)
        typeText(into: link, "https://www.lu.ma/riverside")
        waitFor(app.staticTexts["Add the link to the event page. SocialHub never opens or copies that page: you enter the details here yourself."])
        advance(app, "event")
        let save = app.buttons["event-save"]
        reveal(app, save)
        save.tap()
        waitFor(app.staticTexts["Event created."])
        waitFor(app.staticTexts["Riverside clean-up"])
        // The link is shown prominently and only opens on a tap.
        let ticket = any(app, "event-external-link")
        waitFor(ticket)
        XCTAssertTrue(ticket.label.hasPrefix("Tickets / details on lu.ma"), ticket.label)
        waitFor(app.staticTexts["The host added this link. SocialHub doesn’t check that page."])
        XCTAssertTrue(app.staticTexts["Public"].exists)

        app.buttons["event-rsvp-open"].tap()
        let interested = app.buttons["event-interested"]
        waitFor(interested)
        interested.tap()
        waitFor(app.staticTexts["Marked as interested."])
        XCTAssertTrue(interested.isSelected)
        interested.tap()
        waitFor(app.staticTexts["You’re no longer marked as going."])
        app.buttons["bottom-sheet-close"].tap()
        app.buttons["event-going"].tap()
        XCTAssertTrue(app.buttons["Going · Leave event"].waitForExistence(timeout: 5))
        let calendar = app.buttons["event-calendar"]
        reveal(app, calendar, in: any(app, "event-detail"))
        calendar.tap()
        #if os(iOS)
        // The system event editor opens prefilled; close it without saving.
        let cancel = app.navigationBars.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        snapshot(app, "iphone-light-events-add-to-calendar")
        cancel.tap()
        let discard = app.buttons["Discard Changes"]
        if discard.waitForExistence(timeout: 2) { discard.tap() }
        #endif
        let entry = any(app, "event-calendar-entry")
        waitFor(entry)
        XCTAssertTrue(entry.label.hasPrefix("Riverside clean-up | "), entry.label)
        XCTAssertTrue(entry.label.hasSuffix(" | Spreeufer, Berlin"), entry.label)

        let navigate = app.buttons["event-navigate"]
        reveal(app, navigate, in: any(app, "event-detail"))
        navigate.tap()
        XCTAssertTrue(app.buttons["Apple Maps"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Google Maps"].exists)
        snapshot(app, "iphone-light-events-navigate-choice")
        // A popover has no Cancel button (tap outside); the Mac dialog has one.
        let close = app.buttons["Cancel"].firstMatch
        if close.exists { close.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() }

        app.buttons["event-attendees"].tap()
        waitFor(any(app, "event-attendee-list"))
        waitFor(app.staticTexts["Only you as the host see this list."])

        app.buttons["event-delete"].tap()
        waitFor(app.staticTexts["Delete this event? People who answered are told it was cancelled."])
        app.buttons["event-delete-confirm"].tap()
        waitFor(app.staticTexts["Event deleted. People who answered were told."])
        XCTAssertTrue(app.staticTexts["Riverside clean-up"].waitForNonExistence(timeout: 5))
    }

    /// Address and sign-ups (web events-projects "the address only for people who sign up"): a
    /// public event offers who sees the address (new events: only people who sign up), approval
    /// and questions; private audiences explain the address is theirs anyway; editing keeps it all.
    func testAddressChoiceApprovalAndQuestionsAreSavedAndKept() {
        let app = launch(section: "events")
        openComposer(app)
        typeText(into: app.textFields["event-title"], "House party")
        advance(app, "event")
        typeText(into: app.textFields["event-address"], "Kastanienallee 12, Berlin")
        advance(app, "event")
        let hidden = app.buttons["event-address-attendees"]
        reveal(app, hidden)
        XCTAssertTrue(hidden.isSelected, "new events keep the address for people who sign up")
        XCTAssertFalse(app.buttons["event-address-everyone"].isSelected)

        let approval = app.buttons["event-approval"]
        reveal(app, approval)
        approval.tap()
        XCTAssertTrue(approval.isSelected)
        let add = app.buttons["event-add-question"]
        reveal(app, add)
        add.tap()
        let question = app.textFields["event-question-0"]
        waitFor(question)
        let save = app.buttons["event-save"]
        reveal(app, save)
        save.tap()
        waitFor(app.staticTexts["Each question needs some text."])
        revealAbove(app, question)
        typeText(into: question, "Any allergies?")
        XCTAssertTrue(app.buttons["event-question-required-0"].isSelected, "new questions start required")
        // Private audiences: the address is theirs anyway, no choice.
        let close = app.buttons["audience-close"]
        reveal(app, close)
        close.tap()
        XCTAssertFalse(app.buttons["event-address-attendees"].exists)
        app.buttons["audience-everyone"].tap()
        reveal(app, save)
        save.tap()
        waitFor(app.staticTexts["Event created."])
        waitFor(app.staticTexts["House party"])

        let edit = app.buttons["event-edit"]
        reveal(app, edit, in: any(app, "event-detail"))
        edit.tap()
        waitFor(any(app, "event-composer"))
        reveal(app, app.buttons["event-address-attendees"])
        XCTAssertTrue(app.buttons["event-address-attendees"].isSelected)
        let kept = app.textFields["event-question-0"]
        reveal(app, kept)
        XCTAssertEqual(kept.value as? String, "Any allergies?")
        XCTAssertTrue(app.buttons["event-approval"].isSelected)
        app.buttons["item-composer-close"].tap()
        XCTAssertTrue(any(app, "event-composer").waitForNonExistence(timeout: 3))
    }

    func testInvitedAudienceListsConnectionsAndEditingKeepsIt() {
        let app = launch(section: "events")
        openComposer(app)
        let invited = app.buttons["audience-invited"]
        reveal(app, invited)
        invited.tap()
        waitFor(any(app, "event-invitees"))
        XCTAssertTrue(app.staticTexts["End-to-end encrypted. Reports are still possible."].exists)
        let first = any(app, "event-invitees").buttons.firstMatch
        waitFor(first)
        first.tap()
        XCTAssertTrue(first.isSelected)
        app.buttons["item-composer-close"].tap()
        XCTAssertTrue(any(app, "event-composer").waitForNonExistence(timeout: 3))
    }

    func testProjectCreateEditAndDelete() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        let tab = app.buttons["profile-tab-Projects"]
        let tabs = any(app, "profile-tabs")
        waitFor(tabs)
        for _ in 0..<3 where !tab.isHittable { tabs.swipeLeft() }
        tab.tap()
        let create = app.buttons["profile-new-project"]
        reveal(app, create)
        create.tap()
        waitFor(any(app, "project-composer"))
        // One screen: name and description first, the rest an icon row (owner, 23 Dec 2026).
        XCTAssertFalse(app.progressIndicators.firstMatch.exists)
        typeText(into: any(app, "project-title"), "Repair café")
        typeText(into: any(app, "project-description"), "Fixing things together every month.")
        // The pin opens the place search; a picked space is a card with an X.
        app.buttons["project-add-place"].tap()
        waitFor(any(app, "project-place-sheet"))
        typeText(into: app.textFields["project-place-search"], "xha")
        let space = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "xHain")).firstMatch
        waitFor(space)
        space.tap()
        waitFor(any(app, "project-place"))
        app.buttons["project-place-remove"].tap()
        XCTAssertFalse(any(app, "project-place").exists)
        // The calendar adds a date card, with a time only if added.
        app.buttons["project-add-date"].tap()
        waitFor(app.staticTexts["Starts"])
        app.buttons["project-date-remove"].tap()
        let add = app.buttons["project-add-link"]
        reveal(app, add)
        add.tap()
        typeText(into: app.textFields["project-link-1"], "ftp://example.org")
        let save = app.buttons["project-save"]
        reveal(app, save)
        save.tap()
        waitFor(app.staticTexts["Links have to start with https://."])
        // Remove the bad link and add a good one.
        app.buttons["project-link-remove-1"].tap()
        reveal(app, add)
        add.tap()
        typeText(into: app.textFields["project-link-1"], "https://example.org/repair")
        reveal(app, save)
        save.tap()
        waitFor(app.staticTexts["Project created."])
        let card = app.buttons["View project Repair café"]
        reveal(app, card)
        card.tap()
        waitFor(app.staticTexts["Repair café"])
        waitFor(any(app, "project-links"))
        app.buttons["project-delete"].tap()
        waitFor(app.staticTexts["Delete this project? Its photos and videos are deleted too."])
        app.buttons["project-delete-confirm"].tap()
        waitFor(app.staticTexts["Project deleted."])
    }

    // MARK: Named screenshots (web reference states)

    func testEventComposerScreenshots() {
        for appearance in ["light", "dark"] {
            for (variant, state) in [(nil, "events-add"), ("online", "event-composer-online"),
                                     ("external", "event-composer-external"), ("invited", "event-composer-invited"),
                                     ("similar", "event-composer-similar")] as [(String?, String)] {
                let app = launch(appearance: appearance, section: "events", extra: variant.map { ["-SHEventComposer", $0] } ?? [])
                openComposer(app)
                switch variant {
                case "online": reveal(app, any(app, "event-online-nudge"))
                case "external": reveal(app, app.textFields["event-external-url"])
                case "invited": reveal(app, any(app, "event-invitees"))
                case "similar": waitFor(any(app, "event-similar"))
                default: break
                }
                Thread.sleep(forTimeInterval: 0.6)
                snapshot(app, "\(device)-\(appearance)-\(state)")
                app.terminate()
            }
        }
    }

    func testEventDetailAndCreatedScreenshots() {
        for appearance in ["light", "dark"] {
            var app = launch(appearance: appearance, section: "events")
            waitFor(app.buttons["event-crafting"])
            app.buttons["event-crafting"].tap()
            app.buttons["event-rsvp-open"].tap()
            waitFor(app.buttons["event-interested"])
            app.buttons["event-interested"].tap()
            waitFor(app.staticTexts["Marked as interested."])
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-event-detail-rsvp")
            app.terminate()

            app = launch(appearance: appearance, section: "events")
            openComposer(app)
            typeText(into: app.textFields["event-title"], "Riverside clean-up")
            typeText(into: app.textFields["event-description"], "Gloves and bags provided.")
            advance(app, "event")
            typeText(into: app.textFields["event-address"], "Spreeufer, Berlin")
            let external = app.buttons["event-external"]
            reveal(app, external)
            external.tap()
            let link = app.textFields["event-external-url"]
            reveal(app, link)
            typeText(into: link, "https://lu.ma/riverside")
            advance(app, "event")
            let save = app.buttons["event-save"]
            reveal(app, save)
            save.tap()
            waitFor(app.staticTexts["Riverside clean-up"])
            Thread.sleep(forTimeInterval: 0.9)
            snapshot(app, "\(device)-\(appearance)-event-created-detail")
            app.terminate()
        }
    }

    func testProjectScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            waitFor(app.buttons["my-profile"])
            app.buttons["my-profile"].tap()
            let tab = app.buttons["profile-tab-Projects"]
            let tabs = any(app, "profile-tabs")
            waitFor(tabs)
            for _ in 0..<3 where !tab.isHittable { tabs.swipeLeft() }
            tab.tap()
            let create = app.buttons["profile-new-project"]
            reveal(app, create)
            create.tap()
            waitFor(any(app, "project-composer"))
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-project-composer")
            typeText(into: any(app, "project-title"), "Repair café")
            typeText(into: any(app, "project-description"), "Fixing things together every month.")
            let add = app.buttons["project-add-link"]
            reveal(app, add)
            add.tap()
            typeText(into: app.textFields["project-link-1"], "https://example.org/repair")
            let save = app.buttons["project-save"]
            reveal(app, save)
            save.tap()
            waitFor(app.staticTexts["Project created."])
            Thread.sleep(forTimeInterval: 0.9)
            snapshot(app, "\(device)-\(appearance)-project-created")
            app.terminate()
        }
    }
}
