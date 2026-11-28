// The private name's field rule, copy and Edit profile change (web PrivateNameField.tsx and
// ProfileNamesForm.tsx; tests/flows/private-name.spec.ts covers the same cases).
import XCTest
@testable import SocialHubKit

final class PrivateNameTests: XCTestCase {
    func testFieldRuleAndCopyMatchTheWeb() {
        XCTAssertEqual(PrivateName.problem("  Christopher ", required: true), "")
        XCTAssertEqual(PrivateName.problem("   ", required: true), "Add the name you introduce yourself with.")
        XCTAssertEqual(PrivateName.problem("", required: false), "", "Edit profile may clear it")
        XCTAssertEqual(PrivateName.problem(String(repeating: "x", count: 80), required: true), "")
        XCTAssertEqual(PrivateName.problem(String(repeating: "x", count: 81), required: true), "Use at most 80 characters.")
        XCTAssertEqual(PrivateName.label, "Private name")
        XCTAssertEqual(PrivateName.placeholder, "e.g. Christopher")
        XCTAssertEqual(PrivateName.help, "How you introduce yourself. People you meet see it instead of your username. End-to-end encrypted.")
        XCTAssertEqual(PrivateName.stepTitle, "Introduce yourself")
        XCTAssertEqual(PrivateName.stepProgress, "Step 1 of 2 · photo optional")
    }

    func testEditProfileSavesOnlyWhatChanged() {
        // Account: the username is shown, not changed.
        XCTAssertEqual(PrivateName.change(username: "chris_k", savedUsername: "chris_k", usernameEditable: false,
                                          privateName: "  Chris ", savedPrivateName: "Christopher"),
                       .success(PrivateName.Change(privateName: "Chris")))
        XCTAssertEqual(PrivateName.change(username: "chris_k", savedUsername: "chris_k", usernameEditable: false,
                                          privateName: "", savedPrivateName: "Christopher"),
                       .success(PrivateName.Change(privateName: "")))
        XCTAssertEqual(PrivateName.change(username: "chris_k", savedUsername: "chris_k", usernameEditable: false,
                                          privateName: "Christopher", savedPrivateName: "Christopher"),
                       .success(PrivateName.Change()))
        // Guest: both, validated together.
        XCTAssertEqual(PrivateName.change(username: "mika_renamed", savedUsername: "mika_42", usernameEditable: true,
                                          privateName: "Mika K.", savedPrivateName: "Mika"),
                       .success(PrivateName.Change(username: "mika_renamed", privateName: "Mika K.")))
        XCTAssertEqual(PrivateName.change(username: "ab", savedUsername: "mika_42", usernameEditable: true,
                                          privateName: String(repeating: "x", count: 81), savedPrivateName: ""),
                       .failure(PrivateName.ChangeError(username: "Use at least 3 characters.", privateName: "Use at most 80 characters.")))
    }

    func testDisplayPrefersThePrivateName() {
        XCTAssertEqual(PrivateName.display(privateName: "Christopher", cardName: "river", username: "river_jo"), "Christopher")
        XCTAssertEqual(PrivateName.display(privateName: "", cardName: "river", username: "river_jo"), "river")
        XCTAssertEqual(PrivateName.display(privateName: nil, cardName: nil, username: "river_jo"), "river_jo")
        XCTAssertNil(PrivateName.display(privateName: nil, cardName: "", username: ""))
    }
}
