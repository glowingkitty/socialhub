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
    @Environment(\.reducedMotion) private var reducedMotion
    /// UI tests and previews: a fixed status (nil loads the account's or the demo's).
    var fixed: BillingStatus? = nil

    @State private var quota: PostQuota?
    @State private var failed = false
    @State private var interval = "month"
    @State private var managing = false
    @State private var expandedUsage = false
    @State private var loadingQuota = true
    @State private var retryingStore = false
    @State private var visibleTier: String?

    private var store: PlanStore { PlanStore.shared }
    private var status: BillingStatus? { fixed ?? store.status }

    var body: some View {
        Group {
            if let status {
                content(status)
            } else if failed {
                inlineNotice(L10n.Errors.fallback, id: "plans-load-failed") {
                    Task { await load() }
                }
            } else {
                Text(L10n.Settings.plansLoading)
                    .font(.lexend(15)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("plans-loading")
            }
        }
        .task { await load() }
        #if os(iOS)
        .manageSubscriptionsSheet(isPresented: $managing)
        .onChange(of: managing) { _, open in if !open { Task { await store.refreshQuietly() } } }
        #endif
    }

    private func load() async {
        failed = false
        if fixed == nil {
            do { try await store.refresh() } catch { if store.status == nil { failed = true } }
        }
        if let sub = status?.subscription, sub.entitled { interval = sub.interval }
        await loadQuota()
    }

    private func loadQuota() async {
        loadingQuota = true
        defer { loadingQuota = false }
        if model.livePostsActive, let live = model.guest.live {
            quota = (try? await live.postQuota()) ?? nil
        } else {
            let plan = status.flatMap { $0.catalogPlan($0.plan) }
            quota = PostQuota.fixture(posts: model.state.posts, meId: model.state.me.id, billingPlan: plan) {
                UUID(uuidString: $0.id) != nil
            }
        }
    }

    private func date(_ value: Date) -> String { L10nFormat.date(value, style: .long) }

    private func note(_ text: String) -> some View {
        Text(text).font(.lexend(12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }

    /// Label left, value right (web `.plans-limits`).
    private func row(_ label: String, _ value: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            glyph(symbol)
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
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(soft ? theme.surfaceSoft : theme.accent.opacity(0.10)))
    }

    @ViewBuilder
    private func content(_ status: BillingStatus) -> some View {
        let line = BillingCopy.statusLine(status, date: date)
        let pastDue = status.subscription?.entitled == true && status.subscription?.status == "past_due"
        VStack(alignment: .leading, spacing: 12) {
            card(soft: false) {
                HStack(spacing: 8) {
                    Text(BillingCopy.planName(status.plan))
                        .font(.lexend(17, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("plans-current")
                    Spacer()
                    badge(L10n.Settings.plansYourPlan)
                }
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

            Text(L10n.Settings.plansCompare).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            if status.salesClosed {
                note(L10n.Billing.appSalesClosed).accessibilityIdentifier("plans-sales-closed")
            }
            if status.offersPurchase {
                intervalToggle
                if store.productsFailed {
                    inlineNotice(L10n.Billing.appStoreUnavailable, id: "plans-store-unavailable") {
                        Task {
                            retryingStore = true
                            await store.loadProducts()
                            retryingStore = false
                        }
                    }
                }
            }
            if status.plans.isEmpty {
                note(L10n.Settings.plansNoCatalog)
            } else {
                tiers(status)
            }

            if status.offersPurchase {
                actions(status)
            }
        }
    }

    // MARK: Usage

    private struct Usage: Identifiable {
        let id: String
        let label: String
        let symbol: String
        let used: Int
        let limit: Int
        let bytes: Bool

        var summary: String {
            func format(_ value: Int) -> String { bytes ? QuotaCopy.bytes(value) : L10nFormat.number(value) }
            return L10n.Billing.usageOf(used: format(used), limit: format(limit))
        }
    }

    private func usage(_ status: BillingStatus) -> some View {
        let rows = usageRows
        let priority = [
            rows.first { $0.id == QuotaName.posts.rawValue },
            rows.first { $0.id == QuotaName.publicMedia.rawValue || $0.id == QuotaName.privateMedia.rawValue },
            rows.first { $0.id == QuotaName.publicPosts.rawValue || $0.id == QuotaName.privatePosts.rawValue },
            rows.first { $0.id == "storage" },
        ].compactMap { $0 }
        let rest = rows.filter { item in !priority.contains { $0.id == item.id } }
        let ordered = priority + rest
        return card {
            Text(L10n.Billing.usageTitle).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            ForEach(expandedUsage ? ordered : Array(ordered.prefix(4))) { item in
                VStack(spacing: 3) {
                    row(item.label, item.summary, symbol: item.symbol)
                    ProgressView(value: Double(min(item.used, item.limit)), total: Double(item.limit))
                        .tint(theme.accent).accessibilityHidden(true)
                }
                .accessibilityIdentifier("plans-usage-\(item.id)")
            }
            if rows.isEmpty {
                note(loadingQuota ? L10n.Billing.usageLoading : L10n.Settings.plansNoUsage)
            } else {
                if rows.count > 4 {
                    actionButton(expandedUsage ? L10n.Settings.plansLessUsage : L10n.Settings.plansAllUsage,
                                 symbol: expandedUsage ? "chevron.up" : "chevron.down", identifier: "plans-usage-expand") {
                        expandedUsage.toggle()
                    }
                }
                note(L10n.Settings.plansUsageUntil(date: date(status.quotaMonthEndsAt)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plans-usage")
    }

    private var usageRows: [Usage] {
        guard let quota else { return [] }
        // A metric without a monthly cap shows its day (new posts: "New posts today").
        var rows = QuotaName.allCases.compactMap { name -> Usage? in
            guard let period = quota.quotas[name]?.month ?? quota.quotas[name]?.day, period.limit > 0 else { return nil }
            let label = period.kind == .day && name == .posts ? L10n.Settings.plansLimitPostsToday : BillingCopy.limitLabel(name)
            return Usage(id: name.rawValue, label: label, symbol: symbol(for: name),
                         used: period.used, limit: period.limit, bytes: name == .uploadBytes)
        }
        if let storage = quota.storage, let limit = storage.limit, limit > 0 {
            rows.append(Usage(id: "storage", label: L10n.Billing.limitStorage, symbol: "internaldrive",
                              used: storage.used, limit: limit, bytes: true))
        }
        return rows
    }

    private func symbol(for name: QuotaName) -> String {
        switch name {
        case .posts: "square.and.pencil"
        case .publicPosts: "globe"
        case .privatePosts: "bubble.left"
        case .publicMedia, .privateMedia: "photo"
        case .uploadBytes: "internaldrive"
        case .profileChecks: "checkmark.shield"
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            .foregroundStyle(theme.accent).frame(width: 17).accessibilityHidden(true)
    }

    private func inlineNotice(_ text: String, id: String, retry: @escaping () -> Void) -> some View {
        card {
            HStack(alignment: .top, spacing: 8) {
                glyph("exclamationmark.circle")
                note(text)
            }
            actionButton(L10n.Billing.retry, symbol: "arrow.clockwise", identifier: "\(id)-retry", action: retry)
                .disabled(retryingStore)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    // MARK: Tiers

    private var intervalToggle: some View {
        HStack(spacing: 4) {
            intervalButton("month", title: L10n.Billing.intervalMonth)
            intervalButton("year", title: L10n.Billing.intervalYear)
        }
        .padding(4)
        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Settings.plansBilling)
        .accessibilityIdentifier("plans-interval")
    }

    private func intervalButton(_ value: String, title: String) -> some View {
        let selected = interval == value
        return Button {
            withAnimation(Motion.fade) { interval = value }
        } label: {
            VStack(spacing: 2) {
                Text(title).font(.lexend(13.6, .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                if value == "year" {
                    badge(L10n.Billing.yearlySaving).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background((selected ? theme.accent.opacity(0.14) : theme.surface), in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? theme.accent : theme.line))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("plans-interval-\(value)")
    }

    private func tiers(_ status: BillingStatus) -> some View {
        VStack(spacing: 2) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(status.plans) { plan in
                            tier(plan, status: status)
                                .containerRelativeFrame(.horizontal) { width, _ in min(max(1, width - 24), 356) }
                                .id(plan.id)
                        }
                    }
                    .scrollTargetLayout()
                    Color.clear.containerRelativeFrame(.horizontal) { width, _ in max(width - 366, 14) }
                        .frame(height: 1).accessibilityHidden(true)
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition(id: $visibleTier, anchor: .leading)
            .accessibilityIdentifier("plans-carousel")

            if status.plans.count > 1 {
                HStack(spacing: 0) {
                    ForEach(status.plans) { plan in
                        let selected = (visibleTier ?? status.plans.first?.id) == plan.id
                        Button {
                            withAnimation(reducedMotion ? nil : Motion.fade) { visibleTier = plan.id }
                        } label: {
                            Capsule().fill(selected ? theme.accent : theme.muted)
                                .frame(width: selected ? 20 : 8, height: 8)
                                .frame(width: 44, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Settings.plansShowTier(plan: BillingCopy.planName(plan.id)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("plans-dot-\(plan.id)")
                    }
                }
            }
        }
    }

    private func tier(_ plan: CatalogPlan, status: BillingStatus) -> some View {
        let current = status.plan == plan.id
        let recommended = plan.id == BillingCopy.recommendedPlan
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(BillingCopy.planName(plan.id)).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
                if current { badge(L10n.Settings.plansYourPlan) }
                if recommended {
                    badge(L10n.Billing.planRecommended).accessibilityIdentifier("plans-recommended-\(plan.id)")
                }
            }
            Text(BillingCopy.planFor(plan.id) ?? L10n.Settings.plansForFree)
                .font(.lexend(13.6)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("plans-for-\(plan.id)")
            if status.offersPurchase {
                if plan.id == "free" {
                    Text(Decimal.zero.formatted(.currency(code: "EUR").precision(.fractionLength(0)).locale(L10n.locale)))
                        .font(.lexend(17, .bold)).foregroundStyle(theme.ink)
                } else if let price = store.priceText(plan: plan.id, interval: interval) {
                    Text(price).font(.lexend(17, .bold)).foregroundStyle(theme.ink).monospacedDigit()
                        .accessibilityIdentifier("plans-price-\(plan.id)")
                }
            }
            ForEach([QuotaName.posts, .publicMedia], id: \.self) { name in
                let value = name == .posts && plan.id == "free"
                    ? L10n.Billing.limitPublishNone : BillingCopy.tierLimitText(name, plan.limits[name])
                row(BillingCopy.limitLabel(name), value, symbol: symbol(for: name))
            }
            row(L10n.Billing.limitVideos, BillingCopy.videosText(plan), symbol: "video")
            row(L10n.Billing.limitEvents, BillingCopy.eventsText(plan), symbol: "calendar")
            row(L10n.Billing.limitCommunities, BillingCopy.communitiesText(plan), symbol: "person.2")
            row(L10n.Billing.limitStorage, BillingCopy.storageText(plan.storageBytes), symbol: "internaldrive")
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
        .disabled(store.busy != nil || store.product(plan: plan, interval: interval) == nil)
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
