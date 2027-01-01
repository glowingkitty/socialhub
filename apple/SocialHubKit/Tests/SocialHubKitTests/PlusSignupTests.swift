import XCTest
@testable import SocialHubKit

final class PlusSignupTests: XCTestCase {
    func testWhoeverHasPlusNeverPaysAndCheckingNeverPaysTwice() {
        XCTAssertEqual(PlusSignup.view(plan: "plus", checking: false), .done)
        XCTAssertEqual(PlusSignup.view(plan: "plus", checking: true), .done)
        XCTAssertNil(PlusSignup.view(plan: "free", checking: false))
        XCTAssertEqual(PlusSignup.view(plan: "free", checking: true), .unconfirmed)
    }

    func testEveryAnswerOfTheAppStoreHasItsPage() {
        XCTAssertEqual(PlusSignup.view(after: .applied), .done)
        XCTAssertEqual(PlusSignup.view(after: .cancelled), .stopped)
        XCTAssertEqual(PlusSignup.view(after: .pending), .unconfirmed)
        XCTAssertEqual(PlusSignup.view(after: .unsent(nil)), .unconfirmed)
        XCTAssertEqual(PlusSignup.view(after: .failed("x")), .error("x"))
    }

    func testThePriceOnlyOnceItIsPaid() {
        var status = BillingStatus.fixture(demo: "promo")
        XCTAssertEqual(PlusSignup.price(status, month: "€3", date: { _ in "1 May" }), L10n.Settings.plansGiftUntil(date: "1 May"))
        status.subscription = BillingSubscription(source: "apple", plan: "plus", interval: "month", status: "active", entitled: true,
                                                  currentPeriodEnd: .now, cancelAtPeriodEnd: false, paymentFailed: false)
        XCTAssertEqual(PlusSignup.price(status, month: "€3", date: { _ in "" }), L10n.Billing.keepSafePrice(price: "€3"))
        XCTAssertNil(PlusSignup.price(nil, month: "€3", date: { _ in "" }))
    }
}
