// The plan page's model and wording (web billing.ts and tests/flows/plans.spec.ts): parsing
// `billing_status`, the status line and the limit texts.
import XCTest
@testable import SocialHubKit

final class BillingTests: XCTestCase {
    func testStatusParsesThePlanSubscriptionAndCatalog() throws {
        let json = try JSONValue.parse("""
        {"available":true,"plan":"plus","own_plan":"plus","promo_until":null,
         "subscription":{"plan":"plus","interval":"year","status":"active","entitled":true,
           "current_period_end":"2027-12-14T10:30:00Z","cancel_at_period_end":false,"payment_failed":false},
         "quota_month_ends_at":"2027-01-14T10:30:00Z","manage":true,"offer":null,
         "catalog":{"available":true,"currency":"eur","plans":[
           {"id":"free","price":{"month":0,"year":0},"limits":{"public_posts":{"month":100,"day":10},"private_posts":{"month":300,"day":null}}},
           {"id":"plus","price":{"month":200,"year":2000},"limits":{"public_posts":{"month":300,"day":20}}}]}}
        """)
        let status = try XCTUnwrap(BillingStatus(json))
        XCTAssertEqual(status.plan, "plus")
        XCTAssertEqual(status.subscription?.interval, "year")
        XCTAssertEqual(status.plans.map(\.id), ["free", "plus"])
        XCTAssertEqual(status.plans[0].limits[.privatePosts], BillingLimit(month: 300, day: nil))
        XCTAssertEqual(BillingCopy.statusLine(status) { _ in "14 Dec 2027" }, "Renews yearly on 14 Dec 2027")
        XCTAssertNil(BillingStatus(.null))
    }

    func testStatusLinesAndLimitTextsMatchTheWeb() {
        var status = BillingStatus.fixture()
        XCTAssertNil(BillingCopy.statusLine(status) { _ in "x" })
        status.promoUntil = Date()
        XCTAssertEqual(BillingCopy.statusLine(status) { _ in "1 Jan" }, "Launch gift until 1 Jan")
        status.subscription = BillingSubscription(plan: "pro", interval: "month", status: "past_due", entitled: true,
                                                  currentPeriodEnd: Date(), cancelAtPeriodEnd: false, paymentFailed: true)
        XCTAssertEqual(BillingCopy.statusLine(status) { _ in "x" }, L10n.Settings.plansPaymentFailed)
        status.subscription?.status = "active"
        status.subscription?.cancelAtPeriodEnd = true
        XCTAssertEqual(BillingCopy.statusLine(status) { _ in "2 Feb" }, "Ends on 2 Feb. You keep it until then.")

        XCTAssertEqual(BillingCopy.limitText(BillingLimit(month: 1000, day: 50)), "1,000 a month (50 a day)")
        XCTAssertEqual(BillingCopy.limitText(BillingLimit(month: 300, day: nil)), "300 a month")
        XCTAssertEqual(BillingCopy.limitText(BillingLimit(month: 50 * 1_073_741_824, day: nil), gib: true), "50 GB a month")
        XCTAssertEqual(BillingCopy.limitText(BillingLimit(month: nil, day: nil)), "No limit")
        XCTAssertEqual(BillingStatus.fixture().plans.map(\.id), ["free", "plus", "pro", "max"])
    }
}
