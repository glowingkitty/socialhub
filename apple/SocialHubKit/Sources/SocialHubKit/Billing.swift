// Paid plans (`billing_status`, `GET /me/billing`; docs/specs/subscriptions.md "Owner decisions,
// 14 Dec 2026", sections 3, 5 and 7): the account's plan, its subscription, the tier limits, the
// launch promo's welcome and reminder, and the App Store products. The apps sell Plus, Pro and Max
// through StoreKit 2 (one subscription group); a purchase's signed transaction goes to the server
// (`billing_apple_transaction`), which verifies it and keeps one entitlement for Stripe and Apple.
// Someone paying on the web is offered no purchase in the app (`paidOnWeb`). Same keys and wording
// as the web.
//
// Web counterparts: frontend/src/lib/billing.ts, frontend/src/lib/components/PlansSettings.tsx,
// frontend/src/lib/components/UpgradeSheet.tsx
import Foundation

public struct BillingLimit: Equatable, Sendable {
    public var month: Int?
    public var day: Int?
    public init(month: Int?, day: Int?) { self.month = month; self.day = day }
}

public struct CatalogPlan: Equatable, Sendable, Identifiable {
    /// "free" | "plus" | "pro" | "max"
    public var id: String
    public var limits: [QuotaName: BillingLimit]
    /// Everything stored at once (post media, profile images, chat attachments), in bytes.
    public var storageBytes: Int?
    /// How far ahead events may be planned (0: creates none).
    public var eventDays: Int?
    /// Public photo units a video takes (the catalog's `units.video`; 5 by default).
    public var videoUnits: Int
    public init(id: String, limits: [QuotaName: BillingLimit], storageBytes: Int? = nil, eventDays: Int? = nil, videoUnits: Int = 5) {
        self.id = id; self.limits = limits; self.storageBytes = storageBytes; self.eventDays = eventDays
        self.videoUnits = videoUnits
    }

    /// Paid plans publish (posts, events, projects) and host communities; Free reads, chats and joins.
    public var publishes: Bool { id != "free" }
}

public struct BillingSubscription: Equatable, Sendable {
    /// "stripe" (the web) | "apple" (In-App Purchase); nil from an older server.
    public var source: String?
    public var plan: String
    /// "month" | "year"
    public var interval: String
    public var status: String
    public var entitled: Bool
    public var currentPeriodEnd: Date
    public var cancelAtPeriodEnd: Bool
    public var paymentFailed: Bool

    public init(source: String? = nil, plan: String, interval: String, status: String, entitled: Bool,
                currentPeriodEnd: Date, cancelAtPeriodEnd: Bool, paymentFailed: Bool) {
        self.source = source; self.plan = plan; self.interval = interval; self.status = status; self.entitled = entitled
        self.currentPeriodEnd = currentPeriodEnd; self.cancelAtPeriodEnd = cancelAtPeriodEnd; self.paymentFailed = paymentFailed
    }
}

public struct BillingStatus: Equatable, Sendable {
    /// Paid plans are open on this server (the sandbox keys are set).
    public var available: Bool
    public var plan: String
    /// The plan in force may publish (posts, events, projects, communities); false opens the
    /// upgrade sheet instead of those creation flows.
    public var publishes: Bool
    public var ownPlan: String
    public var promoUntil: Date?
    /// The launch promo's one-time welcome note is still to be shown (`billing_welcome_seen`).
    public var welcome: Bool
    /// The launch promo ends within 7 days (the note on the billing page).
    public var promoEnding: Bool
    /// Where the paying subscription was bought: "stripe", "apple" or nil (none).
    public var source: String?
    /// The App Store product ids the server accepts (`dev.socialhub.app.<plan>.<interval>`).
    public var appleProducts: [String]
    /// The random per-account UUID a purchase passes to Apple as `appAccountToken` (never the
    /// account id); nil from an older server or for a guest, and then nothing is sold.
    public var appleAccountToken: UUID?
    /// The server lets this app (iOS/iPadOS or macOS) sell plans (`apple.purchases`). Off by
    /// default and from an older server: no buy button, no price, no StoreKit purchase, only
    /// `L10n.Billing.appSalesClosed` (owner decision, 23 Dec 2026).
    public var appSalesOpen: Bool
    /// A Stripe customer exists (the web's portal); the apps never link to it.
    public var manage: Bool
    public var subscription: BillingSubscription?
    public var quotaMonthEndsAt: Date
    public var plans: [CatalogPlan]

    public init(available: Bool = true, plan: String, publishes: Bool? = nil, ownPlan: String, promoUntil: Date?,
                welcome: Bool = false, promoEnding: Bool = false, source: String? = nil, appleProducts: [String] = ApplePlans.defaultProducts,
                appleAccountToken: UUID? = nil, appSalesOpen: Bool = false, manage: Bool = false, subscription: BillingSubscription?, quotaMonthEndsAt: Date, plans: [CatalogPlan]) {
        self.available = available; self.plan = plan; self.publishes = publishes ?? (plan != "free")
        self.ownPlan = ownPlan; self.promoUntil = promoUntil; self.welcome = welcome; self.promoEnding = promoEnding
        self.source = source; self.appleProducts = appleProducts; self.appleAccountToken = appleAccountToken
        self.appSalesOpen = appSalesOpen
        self.manage = manage; self.subscription = subscription
        self.quotaMonthEndsAt = quotaMonthEndsAt; self.plans = plans
    }

    public init?(_ json: JSONValue) {
        guard json.object != nil, let plan = json["plan"].string else { return nil }
        self.plan = plan
        available = json["available"].bool ?? true
        publishes = json["publishes"].bool ?? true
        ownPlan = json["own_plan"].string ?? plan
        promoUntil = json["promo_until"].string.flatMap(LivePosts.date)
        welcome = json["welcome"].bool ?? false
        promoEnding = json["promo_ending"].bool ?? false
        source = json["source"].text
        let products = (json["apple"]["products"].array ?? []).compactMap(\.text)
        appleProducts = products.isEmpty ? ApplePlans.defaultProducts : products
        appleAccountToken = json["apple"]["account_token"].string.flatMap(UUID.init(uuidString:))
        appSalesOpen = json["apple"]["purchases"][Self.platform].bool ?? false
        manage = json["manage"].bool ?? false
        let sub = json["subscription"]
        if sub.object != nil, let subPlan = sub["plan"].string {
            subscription = BillingSubscription(
                source: sub["source"].text,
                plan: subPlan, interval: sub["interval"].string ?? "month", status: sub["status"].string ?? "",
                entitled: sub["entitled"].bool ?? false,
                currentPeriodEnd: sub["current_period_end"].string.flatMap(LivePosts.date) ?? .distantFuture,
                cancelAtPeriodEnd: sub["cancel_at_period_end"].bool ?? false,
                paymentFailed: sub["payment_failed"].bool ?? false)
        } else {
            subscription = nil
        }
        quotaMonthEndsAt = json["quota_month_ends_at"].string.flatMap(LivePosts.date) ?? .distantFuture
        let videoUnits = json["catalog"]["units"]["video"].int ?? 5
        plans = (json["catalog"]["plans"].array ?? []).compactMap { item in
            guard let id = item["id"].string else { return nil }
            var limits: [QuotaName: BillingLimit] = [:]
            for name in QuotaName.allCases {
                limits[name] = BillingLimit(month: item["limits"][name.rawValue]["month"].int, day: item["limits"][name.rawValue]["day"].int)
            }
            return CatalogPlan(id: id, limits: limits,
                               storageBytes: item["storage_bytes"].int ?? item["limits"]["storage"]["month"].int ?? item["storage"].int,
                               eventDays: item["event_days"].int ?? item["limits"]["event_days"].int,
                               videoUnits: videoUnits)
        }
    }

    /// Paid on the web (Stripe): the app offers no purchase and shows only "Manage on the web"
    /// (App Review guideline 3.1.3; docs/specs/subscriptions.md "Apple In-App Purchase").
    public var paidOnWeb: Bool {
        source == "stripe" || (source == nil && subscription?.entitled == true && subscription?.source == "stripe")
    }

    /// This app's key in `apple.purchases`.
    public static var platform: String {
        #if os(macOS)
        "macos" // i18n-ignore: server key
        #else
        "ios" // i18n-ignore: server key
        #endif
    }

    /// The app may sell plans (StoreKit) to this account: the server opened sales for this
    /// platform and the plan was not bought on the web.
    public var offersPurchase: Bool { appSalesOpen && !paidOnWeb }

    /// Sales are closed in this app: show `L10n.Billing.appSalesClosed` instead of prices and
    /// buttons (not for someone paying on the web, who sees their plan as usual).
    public var salesClosed: Bool { !appSalesOpen && !paidOnWeb }

    /// The App Store subscription to manage in Apple's sheet.
    public var paidInApp: Bool {
        source == "apple" || (source == nil && subscription?.entitled == true && subscription?.source == "apple")
    }

    public func catalogPlan(_ id: String) -> CatalogPlan? { plans.first { $0.id == id } }

    /// The demo's page, like the web's `fixtureBilling` (frontend/src/lib/billing.ts): "promo" (the
    /// default: Plus from the launch promo for 20 more days, so the demo user publishes),
    /// "promo-ending" (5 days left, the reminder) or "free" (publishing opens the upgrade sheet).
    public static func fixture(demo: String = "promo", now: Date = Date()) -> BillingStatus {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let monthStart = utc.date(from: utc.dateComponents([.year, .month], from: now)) ?? now
        let promo: Date? = demo == "free" ? nil : now.addingTimeInterval(Double(demo == "promo-ending" ? 5 : 20) * 86_400)
        return BillingStatus(
            available: false, plan: promo == nil ? "free" : "plus", ownPlan: "free", promoUntil: promo,
            promoEnding: demo == "promo-ending", subscription: nil,
            quotaMonthEndsAt: utc.date(byAdding: .month, value: 1, to: monthStart) ?? now,
            plans: catalogFixture)
    }

    /// The four tiers as the server ships them (`limits.rs` `Quotas::default`, owner decisions
    /// 23 Dec 2026): new posts per day, public replies (month, day), public photo units (month,
    /// day; a video is 5), Met + close replies per month, private items (month, day), GB uploaded
    /// per month, GB stored, event planning days.
    public static var catalogFixture: [CatalogPlan] {
        let gib = 1_073_741_824
        func plan(_ id: String, _ posts: Int?, _ r: (Int, Int), _ m: (Int, Int), _ priv: Int, _ items: (Int, Int),
                  _ up: Int, _ stored: Int, _ days: Int) -> CatalogPlan {
            CatalogPlan(id: id, limits: [
                .posts: .init(month: nil, day: posts),
                .publicPosts: .init(month: r.0, day: r.1), .publicMedia: .init(month: m.0, day: m.1),
                .privatePosts: .init(month: priv, day: nil), .privateMedia: .init(month: items.0, day: items.1),
                .uploadBytes: .init(month: up * gib, day: nil),
                .profileChecks: .init(month: 4, day: 2),
            ], storageBytes: stored * gib, eventDays: days)
        }
        return [
            plan("free", nil, (100, 10), (0, 0), 300, (0, 0), 1, 2, 0),
            plan("plus", 10, (400, 15), (45, 15), 1000, (600, 60), 3, 10, 92),
            plan("pro", 15, (750, 25), (75, 25), 3000, (2000, 150), 6, 20, 366),
            plan("max", 20, (1000, 40), (160, 50), 6000, (5000, 300), 15, 40, 366),
        ]
    }
}

/// The App Store side of the plans (docs/specs/subscriptions.md "Apple In-App Purchase"): one
/// subscription group, product ids `<bundle id>.<plan>.<interval>`.
public enum ApplePlans {
    public static let paidPlans = ["plus", "pro", "max"]
    public static let intervals = ["month", "year"]
    public static let bundlePrefix = "dev.socialhub.app"
    public static var defaultProducts: [String] {
        paidPlans.flatMap { plan in intervals.map { "\(bundlePrefix).\(plan).\($0)" } }
    }

    /// The product for a plan and interval among the server's list (falls back to the default id).
    public static func productId(plan: String, interval: String, products: [String] = defaultProducts) -> String {
        products.first { $0.hasSuffix(".\(plan).\(interval)") } ?? "\(bundlePrefix).\(plan).\(interval)" // i18n-ignore: product id
    }

    /// (plan, interval) of a product id; nil for anything else.
    public static func parse(_ productId: String) -> (plan: String, interval: String)? {
        let parts = productId.split(separator: ".").map(String.init)
        guard parts.count >= 2, paidPlans.contains(parts[parts.count - 2]), intervals.contains(parts[parts.count - 1]) else { return nil }
        return (parts[parts.count - 2], parts[parts.count - 1])
    }
}

/// The upgrade sheet's plan choice: which plans it offers, which starts selected and which App
/// Store product Continue buys (the selected plan and interval, not always Plus).
public struct PlanPick: Equatable, Sendable {
    public let reason: UpgradeReason
    public var plan: String
    public var interval: String

    public init(reason: UpgradeReason, plan: String? = nil, interval: String = "month") {
        self.reason = reason
        self.plan = plan.flatMap { reason.plans.contains($0) ? $0 : nil } ?? reason.plan
        self.interval = ApplePlans.intervals.contains(interval) ? interval : "month"
    }

    public var options: [String] { reason.plans }

    /// Selects a plan the sheet offers; others are ignored.
    public mutating func select(_ plan: String) {
        if options.contains(plan) { self.plan = plan }
    }

    public func productId(products: [String] = ApplePlans.defaultProducts) -> String {
        ApplePlans.productId(plan: plan, interval: interval, products: products)
    }
}

/// Why the upgrade sheet opened (web UpgradeSheet.tsx `reason`): the title and the plans it offers
/// and the one it pre-selects.
public enum UpgradeReason: Equatable, Sendable {
    case post, event, project, community, general
    /// 402 `plan_horizon`: the event starts later than the plan allows; Pro plans 12 months ahead.
    case horizon(days: Int)

    /// Plus's planning horizon (`limits.rs`: 92 days), for a `plan_horizon` without its days.
    public static let plusHorizonDays = 92

    public var title: String {
        switch self {
        case .post: L10n.Billing.upgradeReasonPost
        case .event: L10n.Billing.upgradeReasonEvent
        case .project: L10n.Billing.upgradeReasonProject
        case .community: L10n.Billing.upgradeReasonCommunity
        case .general: L10n.Billing.upgradeTitle
        case .horizon: L10n.Billing.horizonTitle
        }
    }

    /// The plan Continue buys.
    /// The plan the sheet pre-selects: Plus, or Pro for the planning horizon (Plus can't reach it).
    public var plan: String {
        if case .horizon = self { return "pro" }
        return "plus"
    }

    /// The plans the sheet offers, cheapest first: every paid plan publishes, so all three; the
    /// horizon variant only Pro and Max (web `UpgradeSheet.tsx`).
    public var plans: [String] {
        isHorizon ? ["pro", "max"] : ApplePlans.paidPlans
    }

    public var isHorizon: Bool {
        if case .horizon = self { return true }
        return false
    }

    /// The sheet for a server answer: 402 `plan_required` → `fallback`, 402 `plan_horizon`
    /// (its `days` when the message carries them) → `.horizon`; nil for any other error.
    public static func from(_ error: Error, fallback: UpgradeReason) -> UpgradeReason? {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if let range = raw.range(of: "plan_horizon") {
            let digits = raw[range.upperBound...].drop { !$0.isNumber }.prefix { $0.isNumber }
            return .horizon(days: Int(digits) ?? plusHorizonDays)
        }
        if raw.contains("plan_required") { return fallback }
        return nil
    }
}

public enum BillingCopy {
    /// StoreKit display prices are storefront-specific. The complete EUR pair is a labeled
    /// reference if either product is missing, so one comparison never mixes currencies.
    public static func giftPrices(monthly: String?, yearly: String?, locale: Locale = L10n.locale) -> (monthly: String, yearly: String, reference: Bool) {
        if let monthly, !monthly.isEmpty, let yearly, !yearly.isEmpty {
            return (monthly, yearly, false)
        }
        let format = Decimal.FormatStyle.Currency(code: "EUR", locale: locale)
        return ((Decimal(299) / 100).formatted(format),
                (Decimal(2999) / 100).formatted(format), true)
    }

    public static func planName(_ plan: String) -> String {
        switch plan {
        case "plus": L10n.Settings.planPlus
        case "pro": L10n.Settings.planPro
        case "max": L10n.Settings.planMax
        default: L10n.Settings.planFree
        }
    }

    public static func limitLabel(_ name: QuotaName) -> String {
        switch name {
        case .posts: L10n.Settings.plansLimitPosts
        case .publicPosts: L10n.Settings.plansLimitPublicPosts
        case .publicMedia: L10n.Settings.plansLimitPublicMedia
        case .privatePosts: L10n.Settings.plansLimitPrivatePosts
        case .privateMedia: L10n.Settings.plansLimitPrivateMedia
        case .uploadBytes: L10n.Settings.plansLimitUploadBytes
        case .profileChecks: L10n.Billing.limitProfileChecks
        }
    }

    /// "300 a month (20 a day)", "5 GB a month" or "No limit" (web `limitText`).
    public static func limitText(_ limit: BillingLimit?, gib: Bool = false) -> String {
        func n(_ v: Int) -> String { gib ? L10nFormat.number(v / 1_073_741_824) : L10nFormat.number(v) }
        guard let limit, limit.month != nil || limit.day != nil else { return L10n.Settings.plansNoLimit }
        guard let month = limit.month else { return L10n.Settings.plansPerDay(amount: n(limit.day ?? 0)) }
        let monthText = gib ? L10n.Settings.plansGibPerMonth(amount: n(month)) : L10n.Settings.plansPerMonth(amount: n(month))
        guard let day = limit.day else { return monthText }
        return L10n.Settings.plansMonthAndDay(month: monthText, day: n(day))
    }

    /// "–" for an allowance of nothing (Free's photos and videos), else `limitText`.
    public static func tierLimitText(_ name: QuotaName, _ limit: BillingLimit?) -> String {
        if let limit, limit.month == 0 { return "–" } // i18n-ignore: a dash for none
        return limitText(limit, gib: name == .uploadBytes)
    }

    /// The comparison's videos row (web `tierLimits`): "Each counts as 5 photos", "–" for Free.
    public static func videosText(_ plan: CatalogPlan) -> String {
        plan.limits[.publicMedia]?.month == 0 || !plan.publishes
            ? "–" // i18n-ignore: a dash for none
            : L10n.Billing.limitVideosValue(units: plan.videoUnits)
    }

    /// "10 GB" (storage cap).
    public static func storageText(_ bytes: Int?) -> String {
        guard let bytes else { return L10n.Settings.plansNoLimit }
        return QuotaCopy.bytes(bytes)
    }

    /// Events and projects: "Unlimited, up to 3 months ahead" or "Join" for Free.
    /// The events horizon in months (92 days → 3, 366 → 12); nil without one.
    public static func eventMonths(_ plan: CatalogPlan) -> Int? {
        guard plan.publishes, let days = plan.eventDays, days > 0 else { return nil }
        return max(1, Int((Double(days) / 30.5).rounded()))
    }

    public static func eventsText(_ plan: CatalogPlan) -> String {
        guard let months = eventMonths(plan) else { return L10n.Billing.limitCommunitiesJoin }
        return L10n.Billing.limitEventsValue(months: months)
    }

    /// Who a paid plan is for ("For regular posting"); nil for Free.
    public static func planFor(_ plan: String) -> String? {
        switch plan {
        case "plus": return L10n.Billing.planForPlus
        case "pro": return L10n.Billing.planForPro
        case "max": return L10n.Billing.planForMax
        default: return nil
        }
    }

    /// The plan the app recommends to a Free account (the "Recommended" badge).
    public static let recommendedPlan = "plus"

    /// The plan picker's glyph (SF Symbol) for a paid plan.
    public static func planSymbol(_ plan: String) -> String {
        switch plan {
        case "pro": "video"
        case "max": "person.3"
        default: "square.and.pencil"
        }
    }

    /// "10 posts a day, 45 photo units a month (1 video counts as 5 photos)" from the catalog.
    public static func keyLimits(_ plan: CatalogPlan) -> String {
        L10n.Billing.planKeyLimits(posts: L10nFormat.number(plan.limits[.posts]?.day ?? 0),
                                   photos: L10nFormat.number(plan.limits[.publicMedia]?.month ?? 0),
                                   units: L10nFormat.number(plan.videoUnits))
    }

    /// "Events up to 3 months ahead"; nil for a plan without events.
    public static func keyEvents(_ plan: CatalogPlan) -> String? {
        eventMonths(plan).map { L10n.Billing.planKeyEvents(months: $0) }
    }

    public static func communitiesText(_ plan: CatalogPlan) -> String {
        plan.publishes ? L10n.Billing.limitCommunitiesHost : L10n.Billing.limitCommunitiesJoin
    }

    /// The plan's purchase button: "Choose Plus" from Free, "Switch to Pro" from a paid plan.
    public static func chooseLabel(_ plan: String, current: String) -> String {
        current == "free" ? L10n.Settings.plansChoose(plan: planName(plan)) : L10n.Settings.plansSwitch(plan: planName(plan))
    }

    /// How the subscription stands, in one line (web `statusLine`).
    public static func statusLine(_ status: BillingStatus, date: (Date) -> String) -> String? {
        if let sub = status.subscription, sub.entitled {
            if sub.status == "past_due" { return L10n.Settings.plansPaymentFailed }
            if sub.cancelAtPeriodEnd { return L10n.Settings.plansEnds(date: date(sub.currentPeriodEnd)) }
            return sub.interval == "year"
                ? L10n.Settings.plansRenewsYearly(date: date(sub.currentPeriodEnd))
                : L10n.Settings.plansRenewsMonthly(date: date(sub.currentPeriodEnd))
        }
        if let until = status.promoUntil { return L10n.Settings.plansGiftUntil(date: date(until)) }
        return nil
    }
}

extension LiveSession {
    /// The plan, its subscription and every tier's limits; nil without an account.
    public func billingStatus() async throws -> BillingStatus? {
        guard phase == .signedIn else { return nil }
        return BillingStatus(try await call("billing_status"))
    }

    /// Hands an App Store purchase to the server (`billing_apple_transaction`): the transaction's
    /// JWS, which the server verifies against Apple's root and records; returns the new status.
    /// 409 `subscription_of_another_account`: the App Store subscription belongs to another account.
    public func submitAppleTransaction(_ jws: String) async throws -> BillingStatus? {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        return BillingStatus(try await call("billing_apple_transaction", ["signed_transaction": .string(jws)]))
    }

    /// The launch promo's welcome note was shown (`billing_welcome_seen`): once per account.
    public func billingWelcomeSeen() async throws {
        guard phase == .signedIn else { return }
        _ = try await call("billing_welcome_seen")
    }
}
