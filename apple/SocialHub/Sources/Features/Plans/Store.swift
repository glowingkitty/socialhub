// Paid plans in the app (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026", sections 5
// and 7 "Apple In-App Purchase" and "Clients"): the account's billing status, the App Store
// products (StoreKit 2, one subscription group), purchases and restores, and the in-context
// upgrade sheet and launch-promo welcome note it presents.
//
// A purchase passes the signed-in account id as `appAccountToken`; every verified transaction's
// JWS goes to the server (`billing_apple_transaction`), which checks it against Apple's root and
// updates the one entitlement it keeps for Stripe and Apple. A transaction is finished only once
// the server has it (or refused it for another account), so an interrupted one comes back through
// `Transaction.updates` at the next launch. Someone paying on the web (`source == "stripe"`) is
// never offered a purchase here. Demo and fixture mode are on Plus and buy nothing.
//
// Launch arguments (UI tests and screenshots, with -SHUITest):
//   -SHPlanFree                  the demo account is on Free (creation flows open the upgrade sheet)
//   -SHPlanPromoEnding           the launch promo ends in 5 days (the reminder on the billing page)
//   -SHPlanSource stripe|apple   the plan was bought on the web or in the App Store (a Plus subscription)
//   -SHUpgradeSheet post|event|project|community|horizon[,yearly][,plus|pro|max]   open the upgrade sheet at launch (with a plan picked)
//   -SHBillingWelcome            the launch promo's welcome note at launch
//   -SHBillingStoreUnavailable   keep StoreKit unavailable for billing UI coverage
//
// Web counterparts: frontend/src/lib/billing.ts (status, checkout), frontend/src/lib/components/
// UpgradeSheet.tsx (`openUpgrade`), frontend/src/lib/components/PlansSettings.tsx
import Foundation
import StoreKit

import SocialHubKit

@MainActor
@Observable
final class PlanStore {
    static let shared = PlanStore()

    /// The account's billing status (the demo's fixture without an account).
    private(set) var status: BillingStatus?
    /// App Store products by id (empty until loaded, or when the App Store can't be reached).
    private(set) var products: [String: Product] = [:]
    private(set) var productsFailed = false
    /// The product being bought or restored ("restore" while restoring).
    private(set) var busy: String?
    /// The open upgrade sheet, the interval it starts on and the plan picked in it (nil: the
    /// reason's pre-selected plan, Plus or Pro for the horizon).
    var upgrade: UpgradeReason?
    var upgradeInterval = "month"
    var upgradePlan: String?
    /// The welcome note was answered on this launch (the server stores it for the account).
    private(set) var welcomeDismissed = false

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var updates: Task<Void, Never>?

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    private static var testing: Bool { arguments.contains("-SHUITest") }
    private static func argument(_ name: String) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// Starts the transaction listener (renewals, purchases finished elsewhere, Ask to Buy,
    /// purchases interrupted on an earlier launch); later calls only update the model.
    func start(_ model: AppModel) {
        self.model = model
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.handle(result, announce: true)
            }
        }
        if Self.testing, let value = Self.argument("-SHUpgradeSheet") {
            let parts = value.split(separator: ",").map(String.init)
            upgradeInterval = parts.contains("yearly") ? "year" : "month"
            upgradePlan = parts.first { ApplePlans.paidPlans.contains($0) }
            let reason: UpgradeReason = switch parts.first ?? "" {
            case "event": .event
            case "project": .project
            case "community": .community
            case "message": .message
            case "horizon": .horizon(days: UpgradeReason.plusHorizonDays)
            case "general": .general
            default: .post
            }
            upgrade = reason
        }
    }

    // MARK: Status

    /// The live session when the account's own billing applies (signed in, live data).
    private var live: LiveSession? {
        guard let model, model.livePostsActive, let live = model.guest.live, live.isSignedIn else { return nil }
        return live
    }

    /// Demo, fixtures and UI tests: Plus unless a test asks for Free (or a plan bought elsewhere).
    private var fixtureStatus: BillingStatus {
        let demo = !Self.testing ? "promo"
            : Self.arguments.contains("-SHPlanFree") ? "free"
            : Self.arguments.contains("-SHPlanPromoEnding") ? "promo-ending" : "promo"
        var status = BillingStatus.fixture(demo: demo)
        if Self.testing {
            status.welcome = Self.arguments.contains("-SHBillingWelcome")
            if status.welcome {
                status.promoUntil = DateComponents(calendar: Calendar(identifier: .gregorian),
                                                  timeZone: TimeZone(secondsFromGMT: 0),
                                                  year: 2027, month: 1, day: 13, hour: 12).date
            }
            if let source = Self.argument("-SHPlanSource") {
                status.source = source
                status.plan = "plus"
                status.publishes = true
                status.subscription = BillingSubscription(source: source, plan: "plus", interval: "month", status: "active",
                                                          entitled: true, currentPeriodEnd: Date(timeIntervalSinceNow: 20 * 86_400),
                                                          cancelAtPeriodEnd: false, paymentFailed: false)
            }
        }
        return status
    }

    /// Loads the status (and the products the server sells); throws when the account's could not load.
    func refresh() async throws {
        if let live {
            if let fresh = try await live.billingStatus() { status = fresh }
        } else {
            status = fixtureStatus
        }
        if products.isEmpty { await loadProducts() }
    }

    func refreshQuietly() async { try? await refresh() }

    /// Publishing (posts, events, projects, communities) needs a subscription (any plan).
    var blocksPublishing: Bool { status?.publishes == false }

    /// The launch promo's welcome note is due (once; `billing_welcome_seen`).
    var showsWelcome: Bool { status?.welcome == true && !welcomeDismissed && upgrade == nil }

    func dismissWelcome() {
        welcomeDismissed = true
        status?.welcome = false
        guard let live else { return }
        Task { try? await live.billingWelcomeSeen() }
    }

    // MARK: Upgrade sheet

    func offer(_ reason: UpgradeReason) {
        upgradeInterval = "month"
        upgradePlan = nil
        upgrade = reason
    }

    /// A create call answered 402 `plan_required` / `plan_horizon`: opens the sheet for it and
    /// returns the sentence to show; nil for any other error.
    func handle(_ error: Error, reason: UpgradeReason) -> String? {
        guard let opened = UpgradeReason.from(error, fallback: reason) else { return nil }
        offer(opened)
        Task { await refreshQuietly() }
        return CoreErrors.message(error)
    }

    // MARK: Products

    func loadProducts() async {
        if Self.testing, Self.arguments.contains("-SHBillingStoreUnavailable") {
            products = [:]
            productsFailed = true
            return
        }
        let ids = status?.appleProducts ?? ApplePlans.defaultProducts
        do {
            let loaded = try await Product.products(for: ids)
            products = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            productsFailed = loaded.isEmpty
        } catch {
            productsFailed = true
        }
    }

    func product(plan: String, interval: String) -> Product? {
        products[ApplePlans.productId(plan: plan, interval: interval, products: status?.appleProducts ?? ApplePlans.defaultProducts)]
    }

    /// StoreKit's localized price ("2,99 €"); nil until the products load.
    func price(plan: String, interval: String) -> String? {
        product(plan: plan, interval: interval)?.displayPrice
    }

    /// "2,99 € a month" / "29,99 € a year".
    func priceText(plan: String, interval: String) -> String? {
        price(plan: plan, interval: interval).map { interval == "year" ? L10n.Billing.priceYear(price: $0) : L10n.Billing.priceMonth(price: $0) }
    }

    /// Plus by the month and by the year for the overview, both or none. Screenshots get the web's prices.
    var plusPrices: (month: String, year: String)? {
        if Self.testing, Self.arguments.contains("-SHGuestPlusPrices") { return ("€3", "€30") }
        guard let month = price(plan: "plus", interval: "month"), let year = price(plan: "plus", interval: "year") else { return nil }
        return (month, year)
    }

    // MARK: Purchase

    /// Buys (or switches to; the same subscription group) a plan. Returns true once the plan applies.
    @discardableResult
    func purchase(plan: String, interval: String) async -> Bool {
        guard busy == nil else { return false }
        guard status?.offersPurchase != false else { return false }
        guard let live, let account = live.status?.accountId, let token = UUID(uuidString: account) else {
            model?.notify(L10n.Billing.appStoreUnavailable)
            return false
        }
        if products.isEmpty { await loadProducts() }
        guard let product = product(plan: plan, interval: interval) else {
            model?.notify(L10n.Billing.appStoreUnavailable)
            return false
        }
        busy = product.id
        defer { busy = nil }
        do {
            switch try await product.purchase(options: [.appAccountToken(token)]) {
            case .success(let result):
                return await handle(result, announce: true)
            case .pending:
                // Ask to Buy or a payment that needs action: the transaction arrives through `updates`.
                model?.notify(L10n.Billing.purchasePending)
            case .userCancelled:
                break
            @unknown default:
                model?.notify(L10n.Billing.purchaseFailed)
            }
        } catch {
            model?.notify(L10n.Billing.purchaseFailed)
        }
        return false
    }

    /// Restore purchases: syncs with the App Store, then hands every current entitlement to the server.
    func restore() async {
        guard busy == nil else { return }
        guard live != nil else {
            model?.notify(L10n.Billing.appStoreUnavailable)
            return
        }
        busy = "restore"
        defer { busy = nil }
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            model?.notify(L10n.Billing.appStoreUnavailable)
            return
        }
        var any = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if await handle(result, announce: false) { any = true }
        }
        await refreshQuietly()
        if any, let plan = status?.plan, plan != "free" {
            model?.notify(L10n.Billing.purchaseDone(plan: BillingCopy.planName(plan)))
        }
    }

    /// One transaction from a purchase, the updates listener or a restore: unverified ones are
    /// refused; verified ones go to the server, then are finished. True when the server took it.
    @discardableResult
    private func handle(_ result: VerificationResult<StoreKit.Transaction>, announce: Bool) async -> Bool {
        guard case .verified(let transaction) = result else {
            if announce { model?.notify(L10n.Billing.purchaseFailed) }
            return false
        }
        guard let live else {
            // Not signed in on this launch yet: the transaction stays unfinished and comes back.
            return false
        }
        do {
            if let fresh = try await live.submitAppleTransaction(result.jwsRepresentation) { status = fresh }
            await transaction.finish()
            if announce, transaction.revocationDate == nil, let plan = status?.plan, plan != "free" {
                upgrade = nil
                model?.notify(L10n.Billing.purchaseDone(plan: BillingCopy.planName(plan)))
            }
            return true
        } catch {
            let code = CoreErrors.code(error)
            if code.contains("subscription_of_another_account") {
                // The App Store subscription belongs to another SocialHub account: final, so finish it.
                await transaction.finish()
            }
            if announce { model?.notify(CoreErrors.message(error, fallback: L10n.Billing.purchaseFailed)) }
            return false
        }
    }
}

extension AppModel {
    /// False (and the upgrade sheet opens) when the account may not publish this: posts, events,
    /// projects and communities need a subscription, any plan (docs/specs/subscriptions.md). Replies,
    /// chats and joining stay free.
    func mayPublish(_ reason: UpgradeReason) -> Bool {
        guard PlanStore.shared.blocksPublishing else { return true }
        PlanStore.shared.offer(reason)
        return false
    }
}
