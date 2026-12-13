// Real-device posting check (owner request, 4 Dec 2026, after the TestFlight posting crash in
// PostingBackground.begin): on a cable-connected iPhone or iPad, log in with a test account
// (password + authenticator code made here from the setup key), post a photo generated on the
// device (`-SHTestPostPhoto`) to the "Met" audience (no public moderation), check that it uploads
// and renders, then delete it and check that it is gone (the runner also checks the server).
// Screenshots of every step are attached.
//
// Off unless the test runner's environment has SH_DEVICE_POST_CHECK=1 (xcodebuild:
// `TEST_RUNNER_SH_DEVICE_POST_CHECK=1`), with TEST_RUNNER_SH_DEVICE_EMAIL, _PASSWORD and
// _TOTP_SECRET (base32 authenticator setup key) for a throwaway test account on the server the
// build points at (`SOCIALHUB_API_URL`). Never a real person's account. Live mode (no
// `-SHFixtures`); `-SHUITest` keeps the journal in a temporary folder and the key in memory.
//
// Web counterpart: frontend/tests/real/posting.spec.ts (post, render, delete).
import CryptoKit
import XCTest

final class PhysicalDevicePostUITests: SocialHubUITestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(env["SH_DEVICE_POST_CHECK"] == "1", "Real-device posting check is off (SH_DEVICE_POST_CHECK=1).")
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func step(_ app: XCUIApplication, _ name: String) {
        snapshot(app, "\(device)-device-post-\(name)")
    }

    /// RFC 6238 TOTP (SHA-1, 30 s, 6 digits) from a base32 setup key.
    static func totp(_ secret: String, at date: Date = Date()) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = ""
        for character in secret.uppercased() where character != "=" && character != " " {
            guard let index = alphabet.firstIndex(of: character) else { continue }
            let binary = String(index, radix: 2)
            bits += String(repeating: "0", count: 5 - binary.count) + binary
        }
        var key = [UInt8]()
        var cursor = bits.startIndex
        while bits.distance(from: cursor, to: bits.endIndex) >= 8 {
            let next = bits.index(cursor, offsetBy: 8)
            key.append(UInt8(bits[cursor..<next], radix: 2)!)
            cursor = next
        }
        var counter = UInt64(date.timeIntervalSince1970 / 30).bigEndian
        let message = Data(bytes: &counter, count: 8)
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key)))
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let value = (UInt32(mac[offset] & 0x7f) << 24) | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8) | UInt32(mac[offset + 3])
        return String(format: "%06u", value % 1_000_000)
    }

    func testTotpMatchesTheRfcVector() {
        // RFC 6238 appendix B, SHA-1, T = 59 s: 94287082 → last 6 digits.
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ" // "12345678901234567890"
        XCTAssertEqual(Self.totp(secret, at: Date(timeIntervalSince1970: 59)), "287082")
    }

    func testPostAPhotoToMetThenDeleteIt() throws {
        let email = try XCTUnwrap(env["SH_DEVICE_EMAIL"]), password = try XCTUnwrap(env["SH_DEVICE_PASSWORD"])
        let secret = try XCTUnwrap(env["SH_DEVICE_TOTP_SECRET"])
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHTestPostPhoto", "-SHAppearance", "light", "-SHSection", "posts"]
        app.launch()

        // Log in: ••• → Log in → email, password, authenticator code.
        let menu = app.buttons["open-menu"].firstMatch
        waitFor(menu, timeout: 30)
        menu.tap()
        tapMenuItem(app, "menu-log-in")
        let emailField = app.textFields["login-email"]
        waitFor(emailField)
        typeText(into: emailField, email)
        let passwordField = app.secureTextFields["login-password"]
        waitFor(passwordField)
        typeText(into: passwordField, password)
        // A fresh 30 s window so the code doesn't expire while it is typed.
        let left = 30 - Int(Date().timeIntervalSince1970) % 30
        if left < 8 { Thread.sleep(forTimeInterval: TimeInterval(left + 1)) }
        typeText(into: app.textFields["login-code"], Self.totp(secret))
        step(app, "1-login")
        app.buttons["login-submit"].tap()
        XCTAssertTrue(app.buttons["login-submit"].waitForNonExistence(timeout: 60), "login did not finish")

        // Compose: text, the generated photo, audience Met, Post.
        // The identifier is on the field and on its (zero-size) container; type into the field.
        let field = app.textFields["post-text-input"], view = app.textViews["post-text-input"]
        if !field.waitForExistence(timeout: 20) && !view.exists {
            // Back on the posts section after the account sheet closed.
            if app.buttons["section-posts"].exists { app.buttons["section-posts"].tap() }
        }
        let input = view.exists ? view : field
        waitFor(input, timeout: 20)
        let token = "Device check " + String(UUID().uuidString.prefix(8)).lowercased()
        typeText(into: input, token)
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(app.buttons["Remove photo"].firstMatch, timeout: 60)
        app.buttons["post-audience"].tap()
        let met = app.buttons["audience-met"]
        waitFor(met)
        met.tap()
        XCTAssertTrue(app.buttons["post-audience"].label.contains("Met"), app.buttons["post-audience"].label)
        step(app, "2-composer")
        let share = app.buttons["share-post"]
        XCTAssertTrue(share.isEnabled)
        share.tap()
        // The app is still running (the crash aborted here) and the post shows with its photo.
        XCTAssertEqual(app.state, .runningForeground)
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", token)).firstMatch
        waitFor(text, timeout: 120)
        let post = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'post-' AND NOT identifier BEGINSWITH 'post-media-'"))
            .containing(NSPredicate(format: "label CONTAINS %@", token)).firstMatch
        waitFor(post)
        let id = String(post.identifier.dropFirst("post-".count))
        let media = any(app, "post-media-\(id)")
        waitFor(media, timeout: 120)
        XCTAssertGreaterThan(media.frame.width, 40)
        XCTAssertEqual(app.state, .runningForeground)
        if !media.isHittable { app.swipeUp(velocity: .slow) }
        step(app, "3-posted")

        // Delete it again.
        let options = app.buttons["post-options-\(id)"]
        waitFor(options)
        options.tap()
        let delete = app.buttons["post-menu-delete"]
        waitFor(delete)
        delete.tap()
        let confirm = app.buttons["post-delete-confirm"]
        waitFor(confirm)
        step(app, "4-delete-dialog")
        confirm.tap()
        waitFor(app.staticTexts["Post deleted."], timeout: 30)
        XCTAssertTrue(any(app, "post-\(id)").waitForNonExistence(timeout: 30))
        XCTAssertFalse(text.exists)
        step(app, "5-deleted")
    }
}
