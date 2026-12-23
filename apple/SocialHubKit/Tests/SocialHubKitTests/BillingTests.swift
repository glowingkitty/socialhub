// The plan page's model and wording (web billing.ts and tests/flows/plans.spec.ts): parsing
// `billing_status`, the status line and the limit texts; the App Store products, where a plan
// may be bought, and the upgrade sheet's reasons (docs/specs/subscriptions.md section 7).
import Foundation
import XCTest
@testable import SocialHubKit

final class BillingTests: XCTestCase {
    func testBillingDemoUsageUsesTheCurrentPlansLimits() throws {
        let plan = try XCTUnwrap(BillingStatus.fixture().catalogPlan("plus"))
        let quota = PostQuota.fixture(posts: [], meId: "", billingPlan: plan) { _ in true }
        XCTAssertEqual(quota.plan, "plus")
        // Owner decisions, 23 Dec 2026: 10 new posts a day, 400 public replies, 45 photo units.
        XCTAssertEqual(quota.quotas[.posts]?.day?.limit, 10)
        XCTAssertNil(quota.quotas[.posts]?.month)
        XCTAssertEqual(quota.quotas[.publicPosts]?.month?.limit, 400)
        XCTAssertEqual(quota.quotas[.publicMedia]?.month?.limit, 45)
        XCTAssertEqual(quota.quotas[.publicMedia]?.day?.limit, 15)
    }

    func testGiftPriceUsesLocalizedReferenceWhenEitherStoreProductIsMissing() {
        let prices = BillingCopy.giftPrices(monthly: "$2.99", yearly: nil, locale: Locale(identifier: "de_DE"))
        XCTAssertTrue(prices.reference)
        XCTAssertTrue(prices.monthly.contains("2,99"))
        XCTAssertTrue(prices.yearly.contains("29,99"))
        XCTAssertTrue(prices.monthly.contains("€"))
        XCTAssertTrue(prices.yearly.contains("€"))
        let live = BillingCopy.giftPrices(monthly: "$2.99", yearly: "$29.99")
        XCTAssertFalse(live.reference)
        XCTAssertEqual(live.monthly, "$2.99")
        XCTAssertEqual(live.yearly, "$29.99")
    }

    func testStatusParsesThePlanSubscriptionAndCatalog() throws {
        let json = try JSONValue.parse("""
        {"available":true,"plan":"plus","own_plan":"plus","promo_until":null,
         "subscription":{"plan":"plus","interval":"year","status":"active","entitled":true,
           "current_period_end":"2027-12-14T10:30:00Z","cancel_at_period_end":false,"payment_failed":false},
         "quota_month_ends_at":"2027-01-14T10:30:00Z","manage":true,"offer":null,
         "catalog":{"available":true,"currency":"eur","plans":[
           {"id":"free","price":{"month":0,"year":0},"limits":{"public_posts":{"month":100,"day":10},"private_posts":{"month":300,"day":null}}},
           {"id":"plus","price":{"month":200,"year":2000},"limits":{"posts":{"month":null,"day":10},"public_posts":{"month":400,"day":15}}}],
           "units":{"photo":1,"video":5}}}
        """)
        let status = try XCTUnwrap(BillingStatus(json))
        XCTAssertEqual(status.plan, "plus")
        XCTAssertEqual(status.subscription?.interval, "year")
        XCTAssertEqual(status.plans.map(\.id), ["free", "plus"])
        XCTAssertEqual(status.plans[0].limits[.privatePosts], BillingLimit(month: 300, day: nil))
        XCTAssertEqual(status.plans[1].limits[.posts], BillingLimit(month: nil, day: 10))
        XCTAssertEqual(status.plans[1].videoUnits, 5)
        XCTAssertEqual(BillingCopy.statusLine(status) { _ in "14 Dec 2027" }, "Renews yearly on 14 Dec 2027")
        XCTAssertNil(BillingStatus(.null))
    }

    func testStatusLinesAndLimitTextsMatchTheWeb() {
        var status = BillingStatus.fixture(demo: "free")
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

    func testStatusParsesPublishingThePromoAndTheSource() throws {
        let json = try JSONValue.parse("""
        {"available":true,"plan":"plus","publishes":true,"own_plan":"free","promo_until":"2027-01-03T10:00:00Z",
         "welcome":true,"promo_ending":true,"source":"apple",
         "apple":{"products":["dev.socialhub.app.plus.month","dev.socialhub.app.plus.year"],"account_token":"6f9619ff-8b86-4011-b42d-00c04fc964ff",
                  "purchases":{"ios":true,"macos":true}},
         "subscription":{"source":"apple","plan":"pro","interval":"month","status":"active","entitled":true,
           "current_period_end":"2027-01-14T10:30:00Z","cancel_at_period_end":false,"payment_failed":false},
         "quota_month_ends_at":"2027-01-14T10:30:00Z","manage":false,"offer":null,
         "catalog":{"available":true,"currency":"eur","plans":[
           {"id":"free","price":{"month":0,"year":0},"storage_bytes":2147483648,"event_days":null,
            "limits":{"public_posts":{"month":100,"day":10},"profile_checks":{"month":4,"day":2}}},
           {"id":"plus","price":{"month":300,"year":3000},"storage_bytes":10737418240,"event_days":92,
            "limits":{"public_posts":{"month":300,"day":20}}}]}}
        """)
        let status = try XCTUnwrap(BillingStatus(json))
        XCTAssertTrue(status.publishes)
        XCTAssertTrue(status.welcome)
        XCTAssertTrue(status.promoEnding)
        XCTAssertEqual(status.source, "apple")
        XCTAssertEqual(status.subscription?.source, "apple")
        XCTAssertEqual(status.appleProducts, ["dev.socialhub.app.plus.month", "dev.socialhub.app.plus.year"])
        XCTAssertEqual(status.appleAccountToken, UUID(uuidString: "6F9619FF-8B86-4011-B42D-00C04FC964FF"))
        XCTAssertTrue(status.paidInApp)
        XCTAssertFalse(status.paidOnWeb)
        XCTAssertTrue(status.offersPurchase)
        XCTAssertEqual(status.plans[0].limits[.profileChecks], BillingLimit(month: 4, day: 2))
        XCTAssertEqual(status.plans[0].storageBytes, 2 * 1_073_741_824)
        XCTAssertNil(status.plans[0].eventDays)
        XCTAssertEqual(status.plans[1].eventDays, 92)
        XCTAssertEqual(BillingCopy.eventsText(status.plans[1]), "Unlimited, up to 3 months ahead")
        XCTAssertEqual(BillingCopy.eventsText(status.plans[0]), "Join")
        XCTAssertEqual(BillingCopy.communitiesText(status.plans[1]), "Create and host")
        XCTAssertEqual(BillingCopy.storageText(status.plans[1].storageBytes), "10 GB")

        // An older server without the new fields: posting stays open, the default products.
        let old = try XCTUnwrap(BillingStatus(try JSONValue.parse(#"{"plan":"free"}"#)))
        XCTAssertTrue(old.publishes)
        XCTAssertNil(old.source)
        XCTAssertEqual(old.appleProducts, ApplePlans.defaultProducts)
        XCTAssertNil(old.appleAccountToken, "an older server: no token, so nothing is sold")
        XCTAssertFalse(old.appSalesOpen)
        XCTAssertFalse(old.offersPurchase)
        XCTAssertFalse(old.welcome)
    }

    /// Owner decision, 23 Dec 2026: the apps sell nothing until the server opens sales for the
    /// platform. Closed: no purchase, one neutral line; a plan bought on the web still counts.
    func testSalesClosedOfferNothingAndKeepAWebPlan() throws {
        let closed = try XCTUnwrap(BillingStatus(try JSONValue.parse(
            #"{"plan":"free","publishes":false,"apple":{"purchases":{"ios":false,"macos":false}}}"#)))
        XCTAssertFalse(closed.appSalesOpen)
        XCTAssertFalse(closed.offersPurchase)
        XCTAssertTrue(closed.salesClosed)
        XCTAssertEqual(L10n.Billing.appSalesClosed, "Subscriptions aren't available in this app yet. They're coming soon.")
        // Open for the other platform only: still closed here.
        let other = BillingStatus.platform == "ios" ? "macos" : "ios"
        let elsewhere = try XCTUnwrap(BillingStatus(try JSONValue.parse(
            #"{"plan":"free","apple":{"purchases":{"\#(other)":true}}}"#)))
        XCTAssertFalse(elsewhere.offersPurchase)
        let open = try XCTUnwrap(BillingStatus(try JSONValue.parse(
            #"{"plan":"free","apple":{"purchases":{"\#(BillingStatus.platform)":true}}}"#)))
        XCTAssertTrue(open.offersPurchase)
        // Bought on the web: the plan applies in the app, without the closed line.
        let web = try XCTUnwrap(BillingStatus(try JSONValue.parse(
            #"{"plan":"pro","publishes":true,"source":"stripe","apple":{"purchases":{"ios":false,"macos":false}}}"#)))
        XCTAssertEqual(web.plan, "pro")
        XCTAssertTrue(web.publishes)
        XCTAssertTrue(web.paidOnWeb)
        XCTAssertFalse(web.salesClosed)
        XCTAssertFalse(web.offersPurchase)
    }

    func testPaidOnTheWebOffersNoPurchaseInTheApp() {
        var status = BillingStatus.fixture(demo: "free")
        status.appSalesOpen = true
        XCTAssertFalse(status.publishes)
        XCTAssertTrue(status.offersPurchase)
        status.source = "stripe"
        XCTAssertTrue(status.paidOnWeb)
        XCTAssertFalse(status.offersPurchase)
        XCTAssertFalse(status.paidInApp)
        // Only the subscription names its source (no top-level `source`).
        status.source = nil
        status.subscription = BillingSubscription(source: "stripe", plan: "plus", interval: "year", status: "active", entitled: true,
                                                  currentPeriodEnd: Date(), cancelAtPeriodEnd: false, paymentFailed: false)
        XCTAssertFalse(status.offersPurchase)
        XCTAssertEqual(L10n.Billing.manageOnWeb(plan: BillingCopy.planName("plus")), "You pay for Plus on the web. Manage it there.")
        status.subscription?.source = "apple"
        XCTAssertTrue(status.offersPurchase)
        XCTAssertTrue(status.paidInApp)
    }

    func testTheDemoPublishesLikeTheWebPromo() {
        let promo = BillingStatus.fixture()
        XCTAssertEqual(promo.plan, "plus")
        XCTAssertTrue(promo.publishes)
        XCTAssertNotNil(promo.promoUntil)
        XCTAssertFalse(promo.promoEnding)
        XCTAssertTrue(BillingStatus.fixture(demo: "promo-ending").promoEnding)
        XCTAssertEqual(BillingStatus.fixture(demo: "free").plan, "free")
        XCTAssertEqual(BillingStatus.catalogFixture.map(\.eventDays), [0, 92, 366, 366])
    }

    func testAppleProductIds() {
        XCTAssertEqual(ApplePlans.defaultProducts, [
            "dev.socialhub.app.plus.month", "dev.socialhub.app.plus.year", "dev.socialhub.app.pro.month",
            "dev.socialhub.app.pro.year", "dev.socialhub.app.max.month", "dev.socialhub.app.max.year",
        ])
        XCTAssertEqual(ApplePlans.productId(plan: "pro", interval: "year"), "dev.socialhub.app.pro.year")
        XCTAssertEqual(ApplePlans.productId(plan: "plus", interval: "month", products: ["x.y.plus.month"]), "x.y.plus.month")
        XCTAssertEqual(ApplePlans.parse("dev.socialhub.app.max.year")?.plan, "max")
        XCTAssertEqual(ApplePlans.parse("dev.socialhub.app.max.year")?.interval, "year")
        XCTAssertNil(ApplePlans.parse("dev.socialhub.app.gold.year"))
        XCTAssertEqual(BillingCopy.chooseLabel("plus", current: "free"), "Choose Plus")
        XCTAssertEqual(BillingCopy.chooseLabel("max", current: "plus"), "Switch to Max")
    }

    func testTheUpgradeSheetLetsYouChooseAPlan() {
        // Every plan publishes: Plus is pre-selected and recommended, Pro and Max are there too.
        var pick = PlanPick(reason: .post)
        XCTAssertEqual(pick.options, ["plus", "pro", "max"])
        XCTAssertEqual(pick.plan, "plus")
        XCTAssertEqual(BillingCopy.recommendedPlan, "plus")
        XCTAssertEqual(pick.productId(), "dev.socialhub.app.plus.month")
        // Picking Pro, then Continue, buys Pro (not Plus), in the chosen interval.
        pick.select("pro")
        XCTAssertEqual(pick.productId(), "dev.socialhub.app.pro.month")
        pick.interval = "year"
        XCTAssertEqual(pick.productId(), "dev.socialhub.app.pro.year")
        XCTAssertEqual(pick.productId(products: ["x.y.pro.year", "x.y.plus.year"]), "x.y.pro.year")
        // A plan the sheet doesn't offer is ignored.
        pick.select("free")
        XCTAssertEqual(pick.plan, "pro")
        // The horizon variant offers only Pro (pre-selected) and Max.
        let horizon = PlanPick(reason: .horizon(days: 92), plan: "plus", interval: "year")
        XCTAssertEqual(horizon.options, ["pro", "max"])
        XCTAssertEqual(horizon.plan, "pro")
        XCTAssertEqual(horizon.productId(), "dev.socialhub.app.pro.year")
        XCTAssertEqual(PlanPick(reason: .event, plan: "max").productId(), "dev.socialhub.app.max.month")
        XCTAssertEqual(PlanPick(reason: .event, interval: "week").interval, "month")
    }

    func testPlanPickerCopyComesFromTheCatalog() {
        let catalog = BillingStatus.catalogFixture
        func plan(_ id: String) -> CatalogPlan { catalog.first { $0.id == id }! }
        XCTAssertEqual(BillingCopy.planFor("plus"), "For regular posting")
        XCTAssertEqual(BillingCopy.planFor("pro"), "For lots of photos and video")
        XCTAssertEqual(BillingCopy.planFor("max"), "For creators and organisers")
        XCTAssertNil(BillingCopy.planFor("free"))
        XCTAssertEqual(BillingCopy.keyLimits(plan("plus")), "10 posts a day, 45 photo units a month (1 video counts as 5 photos)")
        XCTAssertEqual(BillingCopy.keyLimits(plan("pro")), "15 posts a day, 75 photo units a month (1 video counts as 5 photos)")
        XCTAssertEqual(BillingCopy.keyLimits(plan("max")), "20 posts a day, 160 photo units a month (1 video counts as 5 photos)")
        // The comparison's rows: new posts a day, photo units, what a video counts.
        XCTAssertEqual(BillingCopy.limitLabel(.posts), "New posts")
        XCTAssertEqual(BillingCopy.limitLabel(.publicPosts), "Public replies")
        XCTAssertEqual(BillingCopy.limitLabel(.publicMedia), "Public photo units")
        XCTAssertEqual(BillingCopy.limitLabel(.privatePosts), "Replies to Met and close friends")
        XCTAssertEqual(BillingCopy.tierLimitText(.posts, plan("plus").limits[.posts]), "10 a day")
        XCTAssertEqual(BillingCopy.tierLimitText(.publicMedia, plan("max").limits[.publicMedia]), "160 a month (50 a day)")
        XCTAssertEqual(BillingCopy.tierLimitText(.publicMedia, plan("free").limits[.publicMedia]), "–")
        XCTAssertEqual(BillingCopy.videosText(plan("pro")), "Each counts as 5 photos")
        XCTAssertEqual(BillingCopy.videosText(plan("free")), "–")
        XCTAssertEqual(BillingCopy.keyEvents(plan("plus")), "Events up to 3 months ahead")
        XCTAssertEqual(BillingCopy.keyEvents(plan("max")), "Events up to 12 months ahead")
        XCTAssertNil(BillingCopy.keyEvents(plan("free")))
        XCTAssertEqual(BillingCopy.planSymbol("plus"), "square.and.pencil")
        XCTAssertEqual(BillingCopy.planSymbol("pro"), "video")
        XCTAssertEqual(BillingCopy.planSymbol("max"), "person.3")
        XCTAssertEqual(L10n.Billing.upgradeContinuePlan(plan: BillingCopy.planName("pro")), "Continue with Pro")
    }

    func testPlanErrorsOpenTheUpgradeSheet() {
        XCTAssertEqual(UpgradeReason.from(CoreError("402: plan_required"), fallback: .event), .event)
        XCTAssertEqual(UpgradeReason.from(CoreError("402: plan_horizon"), fallback: .event), .horizon(days: 92))
        XCTAssertEqual(UpgradeReason.from(CoreError("402: plan_horizon days=366"), fallback: .event), .horizon(days: 366))
        XCTAssertNil(UpgradeReason.from(CoreError("429: quota_public_posts"), fallback: .post))
        XCTAssertEqual(UpgradeReason.horizon(days: 92).plan, "pro")
        XCTAssertEqual(UpgradeReason.post.plan, "plus")
        XCTAssertEqual(UpgradeReason.post.title, "Posting needs a subscription")
        XCTAssertEqual(UpgradeReason.community.title, "Hosting a community needs a subscription")
        XCTAssertEqual(CoreErrors.message(CoreError("402: plan_required")), L10n.Errors.planRequired)
        XCTAssertEqual(CoreErrors.message(CoreError("402: plan_horizon")), L10n.Errors.planHorizon(days: "92"))
        XCTAssertEqual(CoreErrors.message(CoreError("507: quota_storage")), L10n.Errors.quotaStorage)
        XCTAssertEqual(CoreErrors.message(CoreError("429: quota_profile_checks")), L10n.Errors.quotaProfileChecks)
        XCTAssertEqual(CoreErrors.message(CoreError("409: subscribed_in_app")), L10n.Errors.subscribedInApp)
        XCTAssertEqual(ItemCopy.error(CoreError("402: plan_required")), L10n.Errors.planRequired)
        XCTAssertEqual(ComposerCopy.failure(CoreError("402: plan_required")), L10n.Errors.planRequired)
    }

    func testQuotaParsesPublishingStorageAndEventDays() throws {
        let json = try JSONValue.parse("""
        {"plan":"free","publishes":false,"storage":{"limit":2147483648,"used":1073741824,"left":1073741824},
         "event_days":null,"quotas":{"profile_checks":{"month":{"limit":4,"used":1,"left":3,"resets_at":"2027-01-01T00:00:00Z"},"day":null}}}
        """)
        let quota = try XCTUnwrap(PostQuota(json))
        XCTAssertFalse(quota.publishes)
        XCTAssertEqual(quota.storage, StorageQuota(limit: 2_147_483_648, used: 1_073_741_824, left: 1_073_741_824))
        XCTAssertNil(quota.eventDays)
        XCTAssertEqual(quota.quotas[.profileChecks]?.month?.left, 3)
        XCTAssertEqual(QuotaCopy.limitMessage(.profileChecks, quota: quota), L10n.Errors.quotaProfileChecks)
        XCTAssertEqual(BillingCopy.limitLabel(.profileChecks), "Public profile photo checks")
    }
}
