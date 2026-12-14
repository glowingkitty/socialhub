// Settings → Billing (docs/specs/subscriptions.md "Clients"): the plan in force and how it
// stands, the launch promo's reminder, what was used this quota month against the limits, a
// monthly/yearly toggle, the four tiers with their App Store prices and limits (each paid tier
// says who it's for; Plus is "Recommended" while the account pays for nothing), Choose/Switch
// (a StoreKit purchase; switching inside the one subscription group is buying the other
// product), Manage subscription (Apple's sheet; on the Mac the App Store's subscriptions page)
// and Restore purchases. Paid on the web: only "Manage on the web" as text, with no link, no price
// and no purchase (App Review guideline 3.1.3). Wording: SocialHubKit Billing.swift
// `BillingCopy`, the same keys as the web.
//
// Web counterparts: frontend/src/lib/components/PlansSettings.tsx, PlansSettings.css,
// frontend/src/lib/billing.ts, frontend/tests/flows/plans.spec.ts
import SwiftUI
import StoreKit
import SocialHubKit

struct PlansView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    /// UI tests and previews: a fixed status (nil loads the account's or the demo's).
    var fixed: BillingStatus? = nil

    @State private var quota: PostQuota?
    @State private var failed = false
    @State private var interval = "month"
    @State private var managing = false

    private var store: PlanStore { PlanStore.shared }
    private var status: BillingStatus? { fixed ?? store.status }

    var body: some View {
        Group {
            if let status {
                content(status)
            } else {
                Text(failed ? L10n.Errors.fallback : L10n.Settings.plansLoading)
                    .font(.lexend(15)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("plans-loading")
            }
        }
        .task { await load() }
        #if os(iOS)
        .manageSubscriptionsSheet(isPresented: $managing)
        .onChange(of: managing) { _, open in if !open { Task { await store.refreshQuietly() } } }
        #endif
        .accessibilityIdentifier("plans")
    }

    private func load() async {
        if fixed == nil {
            do { try await store.refresh() } catch { if store.status == nil { failed = true } }
        }
        if let sub = status?.subscription, sub.entitled { interval = sub.interval }
        await loadQuota()
    }

    private func loadQuota() async {
        if model.livePostsActive, let live = model.guest.live {
            quota = (try? await live.postQuota()) ?? nil
        } else {
            quota = PostQuota.fixture(posts: model.state.posts, meId: model.state.me.id) { UUID(uuidString: $0.id) != nil }
        }
    }

    private func date(_ value: Date) -> String { L10nFormat.date(value, style: .long) }

    private func note(_ text: String) -> some View {
        Text(text).font(.lexend(12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }

    /// Label left, value right (web `.plans-limits`).
    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundStyle(theme.muted)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(theme.ink).multilineTextAlignment(.trailing).monospacedDigit()
        }
        .font(.lexend(12.5))
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(soft: Bool = true, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(soft ? theme.surfaceSoft : theme.surface))
    }

    @ViewBuilder
    private func content(_ status: BillingStatus) -> some View {
        let line = BillingCopy.statusLine(status, date: date)
        let pastDue = status.subscription?.entitled == true && status.subscription?.status == "past_due"
        VStack(alignment: .leading, spacing: 12) {
            card {
                Text(L10n.Settings.plansCurrent(plan: BillingCopy.planName(status.plan)))
                    .font(.lexend(16.8, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("plans-current")
                if let line {
                    Text(line).font(.lexend(12.8))
                        .foregroundStyle(pastDue ? Color.hex(0xB3261E) : theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("plans-status")
                }
                if status.promoEnding, let until = status.promoUntil {
                    Text(L10n.Billing.promoEnding(date: date(until))).font(.lexend(12.8)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("plans-promo-ending")
                }
                if status.paidOnWeb {
                    // Paid on the web: text only (no link, no price, no purchase).
                    Text(L10n.Billing.manageOnWeb(plan: BillingCopy.planName(status.subscription?.plan ?? status.plan)))
                        .font(.lexend(12.8)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("plans-manage-web")
                }
            }

            usage(status)

            if status.offersPurchase {
                intervalToggle
                if store.productsFailed {
                    note(L10n.Billing.appStoreUnavailable).accessibilityIdentifier("plans-store-unavailable")
                }
            }

            Text(L10n.Settings.plansCompare).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            ForEach(status.plans) { plan in
                tier(plan, status: status)
            }

            if status.offersPurchase {
                actions(status)
            }
        }
    }

    // MARK: Usage

    /// What was used this quota month against the plan's limits (web `.plans-usage`).
    private func usage(_ status: BillingStatus) -> some View {
        card {
            Text(L10n.Billing.usageTitle).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            note(L10n.Settings.plansLeftTitle(date: date(status.quotaMonthEndsAt)))
            if let quota {
                ForEach(QuotaName.allCases, id: \.self) { name in
                    if let month = quota.quotas[name]?.month, month.limit > 0 {
                        let n: (Int) -> String = { name == .uploadBytes ? QuotaCopy.bytes($0) : L10nFormat.number($0) }
                        row(BillingCopy.limitLabel(name), L10n.Billing.usageOf(used: n(month.used), limit: n(month.limit)))
                    }
                }
                if let storage = quota.storage, let limit = storage.limit {
                    row(L10n.Billing.limitStorage, L10n.Billing.usageOf(used: QuotaCopy.bytes(storage.used), limit: QuotaCopy.bytes(limit)))
                }
            } else {
                note(L10n.Settings.plansLoading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plans-usage")
    }

    // MARK: Tiers

    private var intervalToggle: some View {
        HStack(spacing: 8) {
            intervalButton("month", symbol: "calendar", title: L10n.Billing.intervalMonth)
            intervalButton("year", symbol: "calendar.badge.clock", title: L10n.Billing.intervalYear)
            Text(L10n.Billing.yearlySaving).font(.lexend(11.2, .semibold)).foregroundStyle(theme.accent)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(theme.accent.opacity(0.14)))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Settings.plansBilling)
        .accessibilityIdentifier("plans-interval")
    }

    private func intervalButton(_ value: String, symbol: String, title: String) -> some View {
        let selected = interval == value
        return Button {
            withAnimation(Motion.fade) { interval = value }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).accessibilityHidden(true)
                Text(title).font(.lexend(13.6, .semibold))
            }
            .foregroundStyle(selected ? theme.inverse : theme.ink)
            .padding(.horizontal, 14).frame(minHeight: 40)
            .background(Capsule().fill(selected ? theme.accent : theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("plans-interval-\(value)")
    }

    private func tier(_ plan: CatalogPlan, status: BillingStatus) -> some View {
        let current = status.plan == plan.id
        // "Recommended" on Plus while the account pays for nothing (Free or the launch promo).
        let recommended = plan.id == BillingCopy.recommendedPlan && !paysForAPlan(status)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(BillingCopy.planName(plan.id)).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                if recommended {
                    badge(L10n.Billing.planRecommended).accessibilityIdentifier("plans-recommended-\(plan.id)")
                }
                Spacer()
                if current {
                    badge(L10n.Settings.plansYourPlan)
                }
            }
            if let line = BillingCopy.planFor(plan.id) {
                Text(line).font(.lexend(13.6)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("plans-for-\(plan.id)")
            }
            if status.offersPurchase, plan.publishes, let price = store.priceText(plan: plan.id, interval: interval) {
                Text(price).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink).monospacedDigit()
                    .accessibilityIdentifier("plans-price-\(plan.id)")
            }
            ForEach(QuotaName.allCases, id: \.self) { name in
                row(BillingCopy.limitLabel(name), BillingCopy.tierLimitText(name, plan.limits[name]))
            }
            if plan.storageBytes != nil {
                row(L10n.Billing.limitStorage, BillingCopy.storageText(plan.storageBytes))
            }
            row(L10n.Billing.limitEvents, BillingCopy.eventsText(plan))
            row(L10n.Billing.limitCommunities, BillingCopy.communitiesText(plan))
            if status.offersPurchase, plan.publishes, !isCurrent(plan.id, status: status) {
                chooseButton(plan.id, status: status)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(current ? theme.accent : theme.line, lineWidth: current ? 2 : 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plans-tier-\(plan.id)")
    }

    /// The App Store subscription in force for this plan and interval (nothing to buy).
    private func badge(_ text: String) -> some View {
        Text(text).font(.lexend(11.2, .semibold)).foregroundStyle(theme.accent)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(theme.accent.opacity(0.14)))
    }

    /// A paid subscription in force (App Store or web), or a plan of the account's own.
    private func paysForAPlan(_ status: BillingStatus) -> Bool {
        status.subscription?.entitled == true || status.ownPlan != "free"
    }

    private func isCurrent(_ plan: String, status: BillingStatus) -> Bool {
        guard let sub = status.subscription, sub.entitled, sub.plan == plan else { return false }
        return sub.interval == interval
    }

    private func chooseButton(_ plan: String, status: BillingStatus) -> some View {
        let buying = store.busy == ApplePlans.productId(plan: plan, interval: interval, products: status.appleProducts)
        let paid = status.subscription?.entitled == true ? status.subscription?.plan ?? status.plan : status.ownPlan
        return Button {
            Task {
                if await store.purchase(plan: plan, interval: interval) { await loadQuota() }
            }
        } label: {
            HStack(spacing: 8) {
                if buying {
                    ProgressView().controlSize(.small).tint(theme.inverse)
                } else {
                    Image(systemName: paid == "free" ? "plus.circle" : "arrow.left.arrow.right.circle")
                        .font(.system(size: 16, weight: .medium)).accessibilityHidden(true)
                }
                Text(BillingCopy.chooseLabel(plan, current: paid)).font(.lexend(13.6, .semibold))
            }
            .foregroundStyle(theme.inverse)
            .padding(.horizontal, 16).frame(minHeight: 42)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .disabled(store.busy != nil)
        .accessibilityIdentifier("plans-choose-\(plan)")
    }

    // MARK: Manage and restore

    private func actions(_ status: BillingStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if status.paidInApp {
                actionButton(L10n.Billing.manageInApp, symbol: "creditcard", identifier: "plans-manage") {
                    #if os(iOS)
                    managing = true
                    #else
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                    #endif
                }
            }
            actionButton(L10n.Billing.restorePurchases, symbol: "arrow.clockwise", identifier: "plans-restore") {
                Task {
                    await store.restore()
                    await loadQuota()
                }
            }
            .disabled(store.busy != nil)
        }
    }

    private func actionButton(_ title: String, symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).accessibilityHidden(true)
                Text(title).font(.lexend(13.6, .semibold))
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 14).frame(minHeight: 40)
            .background(Capsule().strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(identifier)
    }
}
