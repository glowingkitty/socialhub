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
        XCTAssertEqual(PrivateName.stepProgress, "Step 1 of 4 · photo optional")
    }

    func testEditProfileSavesOnlyWhatChanged() {
        // Account: the username is shown, not changed.
        // Account: the username is shown, not changed; the name may be cleared.
        XCTAssertEqual(PrivateName.change(privateName: "  Chris ", savedPrivateName: "Christopher"),
                       .success(PrivateName.Change(privateName: "Chris")))
        XCTAssertEqual(PrivateName.change(privateName: "", savedPrivateName: "Christopher"),
                       .success(PrivateName.Change(privateName: "")))
        XCTAssertEqual(PrivateName.change(privateName: "Christopher", savedPrivateName: "Christopher"),
                       .success(PrivateName.Change()))
        // Guest (no username since 30 Nov 2026): the name only, required.
        XCTAssertEqual(PrivateName.change(privateName: "Mika K.", savedPrivateName: "Mika", required: true),
                       .success(PrivateName.Change(privateName: "Mika K.")))
        XCTAssertEqual(PrivateName.change(privateName: " ", savedPrivateName: "Mika", required: true),
                       .failure(PrivateName.ChangeError(privateName: "Add the name you introduce yourself with.")))
        XCTAssertEqual(PrivateName.change(privateName: String(repeating: "x", count: 81), savedPrivateName: ""),
                       .failure(PrivateName.ChangeError(privateName: "Use at most 80 characters.")))
    }

    func testDisplayPrefersThePrivateName() {
        XCTAssertEqual(PrivateName.display(privateName: "Christopher", cardName: "river", username: "river_jo"), "Christopher")
        XCTAssertEqual(PrivateName.display(privateName: "", cardName: "river", username: "river_jo"), "river")
        XCTAssertEqual(PrivateName.display(privateName: nil, cardName: nil, username: "river_jo"), "river_jo")
        XCTAssertNil(PrivateName.display(privateName: nil, cardName: "", username: ""))
    }
}
