// Connect flow (Marco, 28 Nov 2026): the plus opens the scanner (no QR from a photo, no "show
// my QR"); one back button labelled with its destination and no Close; scanner ↔ form follow
// the drag both ways (one progress value, read from the test-only `reveal-progress` probe;
// `-SHRevealHold` keeps a released drag where it is so intermediate positions can be checked);
// swipe down from the form's top band returns to the scanner; a SocialHub search result
// continues in the prefilled contact form, "Save and send request" saves and sends the request;
// About me as messenger circles that open their links, the plus adds a locked private one.
// Named screenshots match the web reference states (frontend/scripts/apple-reference.mjs):
// contact-form-prefilled, add-contact-transition, person-about-messengers.
//
// Launched with -SHNoLocation so the place picker never shows the location permission alert.
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/flows/connect-flow.spec.ts
import XCTest

final class ConnectFlowUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func labelled(_ app: XCUIApplication, beginningWith text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    func testScanDestinationOpensAboutAndMessageOpensSocialHubChat() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "people", extra: ["-SHOpenScannedPerson", "lena"])
            let about = app.buttons["profile-tab-About me"]
            waitFor(about)
            XCTAssertTrue(about.isSelected)
            let heading = app.descendants(matching: .any).matching(identifier: "private-messengers").firstMatch // the heading pill is gone: the buttons lead
            let bio = app.staticTexts["A little about Lena"]
            waitFor(heading)
            waitFor(bio)
            XCTAssertLessThan(heading.frame.minY, bio.frame.minY)
            XCTAssertFalse(any(app, "message-composer").exists)
            snapshot(app, "\(device)-\(appearance)-profile-contact-methods")
            let signal = app.buttons["messenger-signal"]
            waitFor(signal)
            XCTAssertTrue(signal.label.hasPrefix("Copy Signal username"))
            signal.tap()
            app.buttons["profile-message"].tap()
            waitFor(any(app, "message-composer"))
            app.terminate()
        }
    }

    /// The scanner ↔ form progress (0 scanner … 1 form).
    private func progress(_ app: XCUIApplication) -> Double {
        let probe = app.staticTexts["reveal-progress"]
        waitFor(probe)
        return Double(probe.label) ?? -1
    }

    private func waitForProgress(_ app: XCUIApplication, _ value: String, timeout: TimeInterval = 5,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", value),
                                                    object: app.staticTexts["reveal-progress"])
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "the progress never reached \(value)", file: file, line: line)
    }

    /// A slow vertical drag from `start` by `dy` points.
    private func drag(_ start: XCUICoordinate, dy: CGFloat) {
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    private func sheetPoint(_ app: XCUIApplication) -> XCUICoordinate {
        app.buttons["manual-entry"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    /// A point in the form's top band (above the photo circle), clear of the back button.
    private func formBandPoint(_ app: XCUIApplication) -> XCUICoordinate {
        let back = app.buttons["task-back"].frame
        return app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: back.maxY + 12))
    }

    // MARK: Scanner and navigation

    func testThePlusOpensTheScannerWithoutPhotoScanOrShowQRAndOneBackButton() {
        let app = launch(extra: ["-SHNoLocation"])
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(any(app, "add-contact-scanner-title"))
        XCTAssertFalse(labelled(app, beginningWith: "Scan QR from a photo").exists)
        XCTAssertFalse(labelled(app, beginningWith: "Show my QR").exists)
        XCTAssertFalse(app.buttons["add-contact-close"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close'")).firstMatch.exists)
        let back = app.buttons["task-back"]
        waitFor(back)
        XCTAssertEqual(back.label, "Back to people")
        let sheet = any(app, "add-contact")
        waitFor(sheet)
        XCTAssertLessThan(back.frame.minX - sheet.frame.minX, sheet.frame.width / 3,
                          "the one control sits at the top left of the sheet")

        app.buttons["manual-entry"].tap()
        waitFor(app.textFields["contact-name"])
        XCTAssertEqual(app.buttons["task-back"].label, "Back to scanner")
        XCTAssertFalse(app.buttons["contact-form-close"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Close'")).firstMatch.exists)
        XCTAssertEqual(app.buttons["contact-save"].label, "Save contact")

        app.buttons["task-back"].tap()
        waitFor(any(app, "add-contact-scanner-title"))
        XCTAssertEqual(app.buttons["manual-entry"].label, "Back to editing contact")
        app.buttons["task-back"].tap()
        waitFor(app.buttons["tab-people"])
    }

    func testEditingAContactHasOnlyTheBackButtonNamedAfterIt() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation"])
        app.buttons["manual-entry"].tap()
        let name = app.textFields["contact-name"]
        waitFor(name)
        typeText(into: name, "Robin Example\n")
        app.buttons["contact-save"].tap()
        waitFor(app.buttons["contact-edit"])
        app.buttons["contact-edit"].tap()
        waitFor(app.textFields["contact-name"])
        XCTAssertEqual(app.buttons["task-back"].label, "Back to Robin Example")
        XCTAssertFalse(app.buttons["contact-form-close"].exists)
        app.buttons["task-back"].tap()
        waitFor(app.buttons["contact-edit"])
    }

    // MARK: Transition

    func testTheTransitionFollowsTheDragBothWaysAtIntermediatePositions() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHRevealHold"], reduceMotion: false)
        waitFor(app.buttons["manual-entry"])
        let title = any(app, "add-contact-scanner-title")
        waitFor(title)
        XCTAssertEqual(progress(app), 0)
        let titleTop = title.frame.minY

        drag(sheetPoint(app), dy: -120)
        let quarter = progress(app)
        XCTAssertGreaterThan(quarter, 0.1)
        XCTAssertLessThan(quarter, 0.5)
        // Both views are on screen: the form rises from below, the scanner lifts.
        let name = app.textFields["contact-name"]
        waitFor(name)
        let formQuarter = name.frame.minY
        let titleQuarter = title.frame.minY
        XCTAssertLessThan(titleQuarter, titleTop)

        // The drag continues from where the views are.
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        drag(middle, dy: -100)
        let half = progress(app)
        XCTAssertGreaterThan(half, quarter)
        XCTAssertLessThan(half, 0.9)
        XCTAssertLessThan(name.frame.minY, formQuarter, "the form rises with the drag")
        XCTAssertLessThan(title.frame.minY, titleQuarter, "the scanner lifts with the drag")

        // Back down: everything reverses continuously.
        drag(middle, dy: 120)
        let back = progress(app)
        XCTAssertLessThan(back, half)
        XCTAssertGreaterThan(back, 0)
        XCTAssertGreaterThan(name.frame.minY, formQuarter - 1)
    }

    func testReleaseSettlesAndSwipingDownFromTheFormReturnsToTheScanner() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation"], reduceMotion: false)
        waitFor(app.buttons["manual-entry"])
        drag(sheetPoint(app), dy: -420)
        waitForProgress(app, "1.00")
        let name = app.textFields["contact-name"]
        waitFor(name)
        XCTAssertTrue(any(app, "add-contact-scanner-title").waitForNonExistence(timeout: 3), "the scanner leaves at the end")
        XCTAssertEqual(app.buttons["task-back"].label, "Back to scanner")
        typeText(into: name, "Robin")

        // Released below the middle: back to where it was.
        drag(formBandPoint(app), dy: 120)
        waitForProgress(app, "1.00")

        // Swipe down from the top band: the scanner again, the form state kept.
        drag(formBandPoint(app), dy: 520)
        waitForProgress(app, "0.00")
        waitFor(any(app, "add-contact-scanner-title"))
        XCTAssertFalse(app.textFields["contact-name"].exists)
        XCTAssertEqual(app.buttons["manual-entry"].label, "Back to editing contact")
        app.buttons["manual-entry"].tap()
        waitForProgress(app, "1.00")
        XCTAssertEqual(app.textFields["contact-name"].value as? String, "Robin")
    }

    func testReduceMotionOnlyFades() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHRevealHold"], reduceMotion: true)
        let title = any(app, "add-contact-scanner-title")
        waitFor(title)
        let titleTop = title.frame.minY
        let sheetTop = app.buttons["manual-entry"].frame.minY
        drag(sheetPoint(app), dy: -160)
        let value = progress(app)
        XCTAssertGreaterThan(value, 0.1)
        XCTAssertLessThan(value, 0.9)
        XCTAssertEqual(title.frame.minY, titleTop, accuracy: 0.5, "no lift with Reduce Motion")
        XCTAssertEqual(app.buttons["manual-entry"].frame.minY, sheetTop, accuracy: 0.5, "the circle does not travel")
    }

    // MARK: Prefilled form

    func testASearchResultContinuesInThePrefilledFormAndSaveSendsTheRequest() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation"])
        let search = app.textFields["contact-search"]
        waitFor(search)
        typeText(into: search, "marco")
        let result = app.buttons["result-marco"]
        waitFor(result)
        result.tap()

        let name = app.textFields["contact-name"]
        waitFor(name)
        XCTAssertEqual(name.value as? String, "Marco")
        XCTAssertFalse(any(app, "confirm-connection").exists, "no separate confirmation screen")
        // What Marco shares comes prefilled: Signal, email (another link) and his home city.
        waitFor(labelled(app, beginningWith: "Signal linked: marco.01"))
        waitFor(labelled(app, beginningWith: "Link linked: marco@example.test"))
        waitFor(labelled(app, beginningWith: "Remove Berlin"))
        XCTAssertEqual(app.buttons["task-back"].label, "Back to scanner")
        let save = app.buttons["contact-save"]
        XCTAssertEqual(save.label, "Save and send request")
        save.tap()

        waitFor(any(app, "connection-requested"))
        waitFor(app.staticTexts["Connection request sent."])
        app.buttons["Back to people"].tap()
        // The private record shows on Marco, not as its own card.
        waitFor(app.buttons["tab-people"])
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-contact:'")).firstMatch.exists)
    }

    // MARK: About me

    func testAboutCirclesOpenTheirLinksAndThePlusAddsALockedPrivateMessenger() {
        let app = launch()
        let card = app.buttons["person-lena"]
        let list = app.scrollViews["people-list"]
        waitFor(list)
        for _ in 0..<14 where !(card.exists && card.isHittable) { list.swipeUp() }
        card.tap()
        waitFor(app.buttons["profile-tab-About me"])
        app.buttons["profile-tab-About me"].tap()
        let circles = any(app, "private-messengers")
        let scroll = app.scrollViews["person-profile"]
        for _ in 0..<6 where !(circles.exists && circles.isHittable) { scroll.swipeUp() }
        waitFor(circles)
        // Shared by Lena (no lock): Signal and email, only the filled ones and the plus.
        let email = app.buttons["messenger-email"]
        waitFor(email)
        XCTAssertEqual(email.label, "Email lena@example.test")
        XCTAssertEqual(email.value as? String, "shared")
        XCTAssertEqual(any(app, "messenger-signal").value as? String, "shared")
        XCTAssertFalse(any(app, "messenger-whatsapp").exists)
        XCTAssertFalse(app.buttons["private-edit-toggle"].exists, "nothing of yours to edit yet")
        // Simple rows, no map cards.
        waitFor(any(app, "about-rows"))
        waitFor(app.staticTexts["We met here"])

        // The plus adds a private WhatsApp: it gets the lock.
        app.buttons["private-add"].tap()
        app.buttons["private-type-whatsapp"].tap()
        typeText(into: app.textFields["private-input"], "+49 151 5550102")
        app.buttons["private-save"].tap()
        let whatsapp = app.buttons["messenger-whatsapp"]
        waitFor(whatsapp)
        XCTAssertEqual(whatsapp.label, "Open WhatsApp +491515550102, only visible to you")
        XCTAssertEqual(whatsapp.value as? String, "private")
        XCTAssertFalse(app.buttons["private-edit-toggle"].exists, "Edit is a long press now, no link")

        // A tile opens its deep link (wa.me opens in Safari).
        whatsapp.tap()
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8), "the link left the app")
        app.activate()
        waitFor(app.buttons["messenger-whatsapp"])
    }

    // MARK: Screenshots

    /// Named screenshots for the web comparison: the prefilled form, the transition halfway and
    /// the new About me, light and dark.
    func testConnectFlowScreenshots() {
        for appearance in ["light", "dark"] {
            var app = launch(appearance: appearance, section: "add_contact", extra: ["-SHNoLocation"])
            let search = app.textFields["contact-search"]
            waitFor(search)
            typeText(into: search, "marco")
            waitFor(app.buttons["result-marco"])
            app.buttons["result-marco"].tap()
            waitFor(app.textFields["contact-name"])
            Thread.sleep(forTimeInterval: 1.2)
            snapshot(app, "\(device)-\(appearance)-contact-form-prefilled")
            app.terminate()

            app = launch(appearance: appearance, section: "add_contact", extra: ["-SHNoLocation", "-SHRevealHold"], reduceMotion: false)
            waitFor(app.buttons["manual-entry"])
            Thread.sleep(forTimeInterval: 0.6)
            drag(sheetPoint(app), dy: -240)
            Thread.sleep(forTimeInterval: 0.4)
            snapshot(app, "\(device)-\(appearance)-add-contact-transition")
            app.terminate()

            app = launch(appearance: appearance)
            let card = app.buttons["person-lena"]
            let list = app.scrollViews["people-list"]
            waitFor(list)
            for _ in 0..<14 where !(card.exists && card.isHittable) { list.swipeUp() }
            card.tap()
            waitFor(app.buttons["profile-tab-About me"])
            app.buttons["profile-tab-About me"].tap()
            let circles = any(app, "private-messengers")
            let scroll = app.scrollViews["person-profile"]
            for _ in 0..<6 where !(circles.exists && circles.isHittable) { scroll.swipeUp() }
            waitFor(circles)
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-person-about-messengers")
            app.terminate()
        }
    }
}
