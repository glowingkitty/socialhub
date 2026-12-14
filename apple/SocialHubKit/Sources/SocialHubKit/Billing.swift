// Paid plans (`billing_status`, `GET /me/billing`; docs/specs/subscriptions.md "Payments"): the
// account's plan, its subscription and the tier limits, shown read-only in Settings → Plan.
// The app sells nothing and links to no purchase until the owner decides on Apple's payment rules
// (docs/reports/apple-payments.md); the core refuses `billing_checkout` and `billing_portal` on
// this platform (`billing_not_in_app`). Same keys and wording as the web.
//
// Web counterparts: frontend/src/lib/billing.ts, frontend/src/lib/components/PlansSettings.tsx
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
    public init(id: String, limits: [QuotaName: BillingLimit]) { self.id = id; self.limits = limits }
}

public struct BillingSubscription: Equatable, Sendable {
    public var plan: String
    /// "month" | "year"
    public var interval: String
    public var status: String
    public var entitled: Bool
    public var currentPeriodEnd: Date
    public var cancelAtPeriodEnd: Bool
    public var paymentFailed: Bool
}

public struct BillingStatus: Equatable, Sendable {
    public var plan: String
    public var ownPlan: String
    public var promoUntil: Date?
    public var subscription: BillingSubscription?
    public var quotaMonthEndsAt: Date
    public var plans: [CatalogPlan]

    public init(plan: String, ownPlan: String, promoUntil: Date?, subscription: BillingSubscription?, quotaMonthEndsAt: Date, plans: [CatalogPlan]) {
        self.plan = plan; self.ownPlan = ownPlan; self.promoUntil = promoUntil; self.subscription = subscription
        self.quotaMonthEndsAt = quotaMonthEndsAt; self.plans = plans
    }

    public init?(_ json: JSONValue) {
        guard json.object != nil, let plan = json["plan"].string else { return nil }
        self.plan = plan
        ownPlan = json["own_plan"].string ?? plan
        promoUntil = json["promo_until"].string.flatMap(LivePosts.date)
        let sub = json["subscription"]
        if sub.object != nil, let subPlan = sub["plan"].string {
            subscription = BillingSubscription(
                plan: subPlan, interval: sub["interval"].string ?? "month", status: sub["status"].string ?? "",
                entitled: sub["entitled"].bool ?? false,
                currentPeriodEnd: sub["current_period_end"].string.flatMap(LivePosts.date) ?? .distantFuture,
                cancelAtPeriodEnd: sub["cancel_at_period_end"].bool ?? false,
                paymentFailed: sub["payment_failed"].bool ?? false)
        } else {
            subscription = nil
        }
        quotaMonthEndsAt = json["quota_month_ends_at"].string.flatMap(LivePosts.date) ?? .distantFuture
        plans = (json["catalog"]["plans"].array ?? []).compactMap { item in
            guard let id = item["id"].string else { return nil }
            var limits: [QuotaName: BillingLimit] = [:]
            for name in QuotaName.allCases {
                limits[name] = BillingLimit(month: item["limits"][name.rawValue]["month"].int, day: item["limits"][name.rawValue]["day"].int)
            }
            return CatalogPlan(id: id, limits: limits)
        }
    }

    /// The demo's page: Free, with the server's default limits (`limits.rs`).
    public static func fixture(now: Date = Date()) -> BillingStatus {
        let gib = 1_073_741_824
        func plan(_ id: String, _ p: (Int, Int), _ m: (Int, Int), _ priv: Int, _ items: (Int, Int), _ v: (Int, Int), _ min: Int, _ up: Int) -> CatalogPlan {
            CatalogPlan(id: id, limits: [
                .publicPosts: .init(month: p.0, day: p.1), .publicMedia: .init(month: m.0, day: m.1),
                .privatePosts: .init(month: priv, day: nil), .privateMedia: .init(month: items.0, day: items.1),
                .videos: .init(month: v.0, day: v.1), .videoMinutes: .init(month: min, day: nil), .uploadBytes: .init(month: up * gib, day: nil),
            ])
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let monthStart = utc.date(from: utc.dateComponents([.year, .month], from: now)) ?? now
        return BillingStatus(
            plan: "free", ownPlan: "free", promoUntil: nil, subscription: nil,
            quotaMonthEndsAt: utc.date(byAdding: .month, value: 1, to: monthStart) ?? now,
            plans: [
                plan("free", (100, 10), (20, 5), 300, (150, 30), (2, 1), 10, 1),
                plan("plus", (300, 20), (50, 10), 1000, (600, 60), (5, 2), 30, 5),
                plan("pro", (1000, 50), (120, 25), 3000, (2000, 150), (15, 3), 120, 20),
                plan("max", (2000, 100), (250, 50), 6000, (5000, 300), (40, 5), 300, 50),
            ])
    }
}

public enum BillingCopy {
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
        case .publicPosts: L10n.Settings.plansLimitPublicPosts
        case .publicMedia: L10n.Settings.plansLimitPublicMedia
        case .privatePosts: L10n.Settings.plansLimitPrivatePosts
        case .privateMedia: L10n.Settings.plansLimitPrivateMedia
        case .videos: L10n.Settings.plansLimitVideos
        case .videoMinutes: L10n.Settings.plansLimitVideoMinutes
        case .uploadBytes: L10n.Settings.plansLimitUploadBytes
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
}
