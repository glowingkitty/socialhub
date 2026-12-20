// Removal requests, priority report reasons and the nude image blur policy (docs/specs/removal-requests.md).
//
// Web counterparts: frontend/tests/flows/removal-request.spec.ts, frontend/src/lib/report-reasons.ts
import XCTest
@testable import SocialHubKit

final class RemovalRequestsTests: XCTestCase {
    func testReasonsAndWordingMatchTheWeb() {
        // The general form's reasons; place listings add their own (RemovalReason.listingReasons).
        XCTAssertEqual(RemovalReason.generalReasons.map(\.rawValue),
                       ["intimate_image", "sextortion", "fake_image", "impersonation", "child_safety", "illegal_content"])
        XCTAssertEqual(RemovalReason.listingReasons.map(\.rawValue),
                       ["place_owner", "wrong_information", "privacy", "image_copyright", "other"])
        XCTAssertEqual(RemovalReason.generalReasons.map(\.label), [
            "Intimate image shared without consent", "Threatening to share intimate images (sextortion)", "Fake or AI image of me",
            "Impersonation", "Child safety", "Other illegal content",
        ])
        XCTAssertEqual(RemovalRequestCopy.goodFaith,
                       "I believe in good faith that the information in this request is accurate and complete.")
        XCTAssertEqual(RemovalRequestCopy.emailHint, "We use it only to confirm we received your request and to answer you.")
        XCTAssertEqual(RemovalRequestCopy.publicNote(origin: "https://socialhub.example"),
                       "Anyone can also use this form without an account at socialhub.example/removal-request.")
        XCTAssertEqual(RemovalRequestCopy.reference("abc"), "Reference: abc")
        XCTAssertEqual(ReportCategory.allCases.filter(\.isPriority).map(\.rawValue),
                       ["intimate_image", "sextortion", "fake_image", "child_safety"])
    }

    func testARequestIsReadyOnlyWithEveryFieldAndGoodFaith() {
        var request = RemovalRequest(about: " https://socialhub.example/p/1 ", reason: .fakeImage,
                                     explanation: " Not me. ", email: " me@example.org ", goodFaith: false)
        XCTAssertFalse(request.isReady)
        request.goodFaith = true
        XCTAssertTrue(request.isReady)
        XCTAssertEqual(request.args, [
            "about": "https://socialhub.example/p/1", "reason": "fake_image", "explanation": "Not me.",
            "email": "me@example.org", "good_faith": true,
        ])
        request.email = "not an address"
        XCTAssertFalse(request.isReady)
        request.email = "me@example.org"
        request.reason = nil
        XCTAssertFalse(request.isReady)
        request.reason = .illegalContent
        request.explanation = "   "
        XCTAssertFalse(request.isReady)
    }

    func testReceiptAndFailures() {
        XCTAssertEqual(RemovalReceipt(["id": "n1", "status": "received", "message": "Thanks."]), RemovalReceipt(id: "n1"))
        XCTAssertNil(RemovalReceipt(["id": "n1"]))
        XCTAssertEqual(RemovalRequestCopy.failure(CoreError("429: notice_rate_limited")), "You sent many requests recently. Try again later.")
        XCTAssertEqual(RemovalRequestCopy.failure(CoreError("400: invalid_email")), "Enter a valid email address.")
        XCTAssertEqual(RemovalRequestCopy.failure(CoreError("503: unavailable")), "Couldn’t send the request. Try again.")
    }

    func testPriorityReportsAreNeverDismissedByTheDemoCheck() {
        var store = DemoModerationStore()
        let first = store.report(id: "drawing", text: "Make something", revision: nil, category: .intimateImage, reportId: "r1")
        XCTAssertEqual(first.result, .review)
        // The same version reported again opens the stored receipt of its first report (priority: a person decides),
        // whatever the reason this time.
        XCTAssertEqual(store.report(id: "drawing", text: "Make something", revision: nil, category: .harassment).result, .review)
        XCTAssertEqual(store.report(id: "drawing", text: "Make something", revision: nil, category: .childSafety).result, .review)
        // A version first reported for a plain reason keeps the check's answer, and a priority reason is a person's call.
        XCTAssertEqual(store.report(id: "poem", text: "Make something", revision: nil, category: .harassment).result, .allowed)
        XCTAssertEqual(store.report(id: "poem", text: "Make something", revision: 2, category: .childSafety).result, .review)
    }

    func testOnlyImagesFromPeopleWhoAreNotCloseFriendsAreAnalysedAndOnlyWhenTheSystemSettingIsOn() {
        XCTAssertTrue(SensitiveContentPolicy.shouldAnalyze(systemEnabled: true, own: false, closeFriend: false))
        XCTAssertFalse(SensitiveContentPolicy.shouldAnalyze(systemEnabled: false, own: false, closeFriend: false))
        XCTAssertFalse(SensitiveContentPolicy.shouldAnalyze(systemEnabled: true, own: true, closeFriend: false))
        XCTAssertFalse(SensitiveContentPolicy.shouldAnalyze(systemEnabled: true, own: false, closeFriend: true))
        XCTAssertEqual(SensitiveContentPolicy.settingsNote,
                       "To blur nude images you receive, turn on Sensitive Content Warning in iPhone Settings > Privacy & Security.")
    }
}
