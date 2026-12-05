// Live profile picture check (5 Dec 2026, staging's photo checks): log in with the device-check
// test account, open the own profile > "Change profile pictures", then
//   1. Public: choose a picture from the photo library > "Use this photo" > saved on the first try;
//   2. Private: choose the same picture > "Use this photo" > the check answers (the picture is a
//      drawing, so a refusal such as "AI-generated pictures can't be your private photo…" or
//      "We couldn't clearly see a face…"), never "Pictures can't be checked right now" or
//      "Photo checks are paused".
// The picture is put into the Simulator's library beforehand (`xcrun simctl addmedia`): a drawing
// made by our own code (coloured circles on a flat background), never stock or AI media. The
// test taps the newest photo in the system picker. Screenshots of the sheet after each answer are
// attached and, with SH_SHOT_DIR set, also written there as PNGs.
//
// Off unless the test runner's environment has SH_DEVICE_PICTURE_CHECK=1 (xcodebuild:
// `TEST_RUNNER_SH_DEVICE_PICTURE_CHECK=1`), with TEST_RUNNER_SH_DEVICE_EMAIL, _PASSWORD and
// _TOTP_SECRET of a throwaway test account on the server the build points at
// (`SOCIALHUB_API_URL`). Simulator only (owner rule, 5 Dec 2026). Live mode (no `-SHFixtures`).
//
// Web counterpart: frontend/scripts/proof-steps/profile-picture-staging.mjs.
import XCTest

final class LiveProfilePictureUITests: SocialHubUITestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(env["SH_DEVICE_PICTURE_CHECK"] == "1", "Live profile picture check is off (SH_DEVICE_PICTURE_CHECK=1).")
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func step(_ app: XCUIApplication, _ name: String) {
        snapshot(app, "\(device)-live-picture-\(name)")
        if let dir = env["SH_SHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(device)-live-picture-\(name).png")
            try? app.screenshot().pngRepresentation.write(to: url)
        }
    }

    private func note(_ text: String) {
        print("[live-picture] \(text)")
        XCTContext.runActivity(named: text) { _ in }
    }

    private func logIn(_ app: XCUIApplication) throws {
        let email = try XCTUnwrap(env["SH_DEVICE_EMAIL"]), password = try XCTUnwrap(env["SH_DEVICE_PASSWORD"])
        let secret = try XCTUnwrap(env["SH_DEVICE_TOTP_SECRET"])
        let menu = app.buttons["open-menu"].firstMatch
        waitFor(menu, timeout: 30)
        menu.tap()
        tapMenuItem(app, "menu-log-in")
        let emailField = app.textFields["login-email"]
        waitFor(emailField)
        // On iPhone the sheet grows once the address has an "@" (password and code appear) and
        // the rest of the typing can go astray: type the address up to the "@", wait for the
        // form to settle, then finish it and check what the field holds.
        let at = email.firstIndex(of: "@").map { email.index(after: $0) } ?? email.endIndex
        typeText(into: emailField, String(email[..<at]))
        let passwordField = app.secureTextFields["login-password"]
        waitFor(passwordField, timeout: 15)
        Thread.sleep(forTimeInterval: 0.8)
        for _ in 0..<3 {
            let now = (emailField.value as? String) ?? ""
            if now == email { break }
            emailField.tap()
            Thread.sleep(forTimeInterval: 0.4)
            if email.hasPrefix(now), !now.isEmpty {
                emailField.typeText(String(email.dropFirst(now.count)))
            } else {
                emailField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: now.count) + email)
            }
        }
        XCTAssertEqual(emailField.value as? String, email, "the email was typed completely")
        typeText(into: passwordField, password)
        // A fresh 30 s window so the code doesn't expire while it is typed.
        let left = 30 - Int(Date().timeIntervalSince1970) % 30
        if left < 8 { Thread.sleep(forTimeInterval: TimeInterval(left + 1)) }
        typeText(into: app.textFields["login-code"], PhysicalDevicePostUITests.totp(secret))
        step(app, "1-login")
        app.buttons["login-submit"].tap()
        XCTAssertTrue(app.buttons["login-submit"].waitForNonExistence(timeout: 60), "login did not finish")
    }

    /// The newest photo in the system picker (PhotosPicker runs out of process; its grid is
    /// reachable through the app on current iOS). Labels look like "Photo, 5 December, 11:20";
    /// the Simulator's sample photos carry an older year, so a label without a year wins.
    private func pickNewestPhoto(_ app: XCUIApplication) {
        let year = try! NSRegularExpression(pattern: "\\b(19|20)[0-9]{2}\\b")
        let photos = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 30), "no photo in the picker:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 1)
        let all = photos.allElementsBoundByIndex
        let labels = all.map(\.label)
        note("picker photos: \(labels)")
        let recent = all.filter { year.firstMatch(in: $0.label, range: NSRange($0.label.startIndex..., in: $0.label)) == nil }
        let photo = recent.last ?? all.last!
        note("tapping \(photo.label)")
        if !photo.isHittable { app.swipeUp() }
        photo.tap()
    }

    /// Waits until the slot answers (saved or refused) and returns its step.
    private func waitForAnswer(_ app: XCUIApplication, _ kind: String) -> String {
        let slot = any(app, "profile-media-picture-\(kind)")
        let answered = NSPredicate(format: "value == 'done' OR value == 'rejected'")
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: answered, object: slot)], timeout: 180)
        XCTAssertEqual(result, .completed, "\(kind): no answer, step \(slot.value as? String ?? "?")")
        return slot.value as? String ?? "?"
    }

    private func choose(_ app: XCUIApplication, _ kind: String) {
        let slot = any(app, "profile-media-picture-\(kind)")
        waitFor(slot, timeout: 20)
        note("\(kind) slot before: \(slot.value as? String ?? "?")")
        let chooseButton = app.buttons["profile-media-choose-\(kind)"].firstMatch
        waitFor(chooseButton, timeout: 20)
        chooseButton.tap()
        pickNewestPhoto(app)
        let use = app.buttons["profile-media-use-\(kind)"].firstMatch
        waitFor(use, timeout: 60)
        XCTAssertEqual(use.label, "Use this photo")
        step(app, "\(kind)-cropping")
        use.tap()
    }

    func testPublicSavesAndPrivateCheckAnswers() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHAppearance", "light"]
        app.launch()
        try logIn(app)

        // Own profile > "Change profile pictures" (the Profile pictures sheet).
        let me = app.buttons["my-profile"].firstMatch
        waitFor(me, timeout: 30)
        me.tap()
        let change = app.buttons["profile-change-pictures"].firstMatch
        waitFor(change, timeout: 30)
        XCTAssertEqual(change.label, "Change profile pictures")
        change.tap()
        let publicTab = app.buttons["profile-media-public"].firstMatch
        waitFor(publicTab, timeout: 20)
        step(app, "2-sheet")

        // 1. Public: saved on the first try.
        publicTab.tap()
        choose(app, "public")
        let publicStep = waitForAnswer(app, "public")
        let publicError = any(app, "profile-media-error-public")
        if publicError.exists { note("public error: \(publicError.label)") }
        step(app, "3-public-answer")
        XCTAssertEqual(publicStep, "done", "public picture not saved: \(publicError.exists ? publicError.label : "-")")
        XCTAssertFalse(publicError.exists)
        let status = any(app, "profile-media-status-public")
        if status.exists { note("public status: \(status.label)") }

        // 2. Private: the check answers (a drawing: refused), never "can't be checked" / "paused".
        app.buttons["profile-media-private"].firstMatch.tap()
        choose(app, "private")
        let privateStep = waitForAnswer(app, "private")
        let privateError = any(app, "profile-media-error-private")
        let answer = privateError.exists ? privateError.label : (any(app, "profile-media-status-private").exists
            ? any(app, "profile-media-status-private").label : "-")
        note("private step: \(privateStep); answer: \(answer)")
        step(app, "4-private-answer")
        XCTAssertFalse(answer.contains("can’t be checked right now"), answer)
        XCTAssertFalse(answer.contains("Photo checks are paused"), answer)
        XCTAssertFalse(answer.contains("couldn’t be saved"), answer)
        XCTAssertEqual(privateStep, "rejected", "a drawing should not pass the private check: \(answer)")
        if app.buttons["profile-media-cancel-private"].firstMatch.exists {
            app.buttons["profile-media-cancel-private"].firstMatch.tap()
        }
    }
}
