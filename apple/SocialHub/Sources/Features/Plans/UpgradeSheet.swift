// The upgrade sheet, in context only (docs/specs/subscriptions.md "Clients"): when a Free account
// taps Post, Create event, Create project or Create community (or the server answers 402
// `plan_required`), a bottom sheet over the blurred app says that publishing is part of every plan
// and why it costs money, with a monthly/yearly choice, a plan picker (Plus pre-selected and
// "Recommended", Pro and Max for higher usage, each with who it's for, its key limits and Apple's
// localized price) and Continue, which buys the selected plan. 402 `plan_horizon` shows the horizon
// variant offering Pro (pre-selected) and Max. No banners and no nagging elsewhere. Also the launch promo's one-time welcome note (section 5).
//
// Paid on the web (`source == "stripe"`): no prices and no purchase, only "Manage on the web"
// (App Review guideline 3.1.3).
//
// Web counterparts: frontend/src/lib/components/UpgradeSheet.tsx, UpgradeSheet.css,
// frontend/src/lib/components/PlanWelcomeSheet.tsx, frontend/tests/flows/upgrade-sheet.spec.ts
import SwiftUI
import SocialHubKit

/// Over the whole app (SocialHubApp): the upgrade sheet and the welcome note.
struct PlanSheetsLayer: View {
    @Environment(AppModel.self) private var model
    let signupInProgress: Bool
    private var store: PlanStore { PlanStore.shared }

    var body: some View {
        ZStack {
            if let reason = store.upgrade {
                UpgradeSheet(reason: reason, close: { withAnimation(Motion.fade) { PlanStore.shared.upgrade = nil } })
                    .id(reason.title)
                    .transition(.opacity)
            } else if store.showsWelcome, !signupInProgress, let until = store.status?.promoUntil {
                BillingWelcomeNote(until: until, close: dismissWelcome, seePlans: {
                    dismissWelcome()
                    model.overlay = .menu
                    model.settingsGroup = .plan
                })
                .transition(.opacity)
            }
        }
        .animation(Motion.fade, value: store.upgrade == nil)
    }

    private func dismissWelcome() {
        withAnimation(Motion.fade) { store.dismissWelcome() }
    }
}

struct UpgradeSheet: View {
    @Environment(\.theme) private var theme
    let reason: UpgradeReason
    let close: () -> Void

    private var store: PlanStore { PlanStore.shared }
    private var status: BillingStatus? { store.status }
    /// The plan choice: Plus pre-selected (Pro for the horizon), the store's interval, and the
    /// App Store product Continue buys (`PlanPick.productId`).
    private var pick: PlanPick { PlanPick(reason: reason, plan: store.upgradePlan, interval: store.upgradeInterval) }
    private var interval: String { pick.interval }
    /// The offered plans from the server's catalog (the fixture's until it loads).
    private var offered: [CatalogPlan] {
        pick.options.compactMap { id in status?.catalogPlan(id) ?? BillingStatus.catalogFixture.first { $0.id == id } }
    }

    var body: some View {
        // Continue stays pinned under the scrolling plans (web: the sheet footer).
        BottomSheet(title: reason.title, closeIdentifier: "upgrade-close", titleIdentifier: "upgrade-title",
                    footer: status?.offersPurchase == true ? AnyView(continueButton) : nil, close: close) {
            VStack(alignment: .leading, spacing: 16) {
                if case .horizon(let days) = reason {
                    paragraph(L10n.Billing.horizonBody(days: days)).accessibilityIdentifier("upgrade-horizon")
                } else {
                    paragraph(L10n.Billing.upgradeLead).accessibilityIdentifier("upgrade-lead")
                    include("calendar", L10n.Billing.upgradeEveryPlan).accessibilityIdentifier("upgrade-every-plan")
                }
                if status?.offersPurchase == true {
                    intervalChoice
                    planChoice
                } else if status?.paidOnWeb != true {
                    // Sales closed in the app: one neutral line and what works without a plan.
                    paragraph(L10n.Billing.appSalesClosed).accessibilityIdentifier("upgrade-sales-closed")
                    include("bubble.left.and.bubble.right", L10n.Billing.upgradeWithoutPlan)
                        .accessibilityIdentifier("upgrade-without-plan")
                }
                if !reason.isHorizon {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.shield").font(.system(size: 16, weight: .medium))
                                .foregroundStyle(theme.accent).accessibilityHidden(true)
                            Text(L10n.Billing.upgradeWhyTitle).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                        }
                        .accessibilityAddTraits(.isHeader)
                        paragraph(L10n.Billing.upgradeWhy)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("upgrade-why")
                    if status?.offersPurchase == true {
                        include("bubble.left.and.bubble.right", L10n.Billing.upgradeFreeStays)
                            .accessibilityIdentifier("upgrade-free-stays")
                    }
                }
                if status?.paidOnWeb == true {
                    // Bought on the web: text only, no link, no price, no purchase.
                    paragraph(L10n.Billing.manageOnWeb(plan: BillingCopy.planName(status?.subscription?.plan ?? status?.plan ?? pick.plan)))
                        .accessibilityIdentifier("upgrade-manage-web")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("upgrade-sheet")
        .task { if store.products.isEmpty, status?.offersPurchase == true { await store.loadProducts() } }
    }

    private func paragraph(_ text: String, muted: Bool = false) -> some View {
        Text(text).font(.lexend(14.4)).foregroundStyle(muted ? theme.muted : theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func include(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(theme.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(text).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Monthly or yearly (web `.upgrade-intervals`); the prices are on the plans below.
    private var intervalChoice: some View {
        HStack(spacing: 10) {
            option("month", symbol: "calendar", title: L10n.Billing.intervalMonth, badge: nil)
            option("year", symbol: "calendar.badge.clock", title: L10n.Billing.intervalYear, badge: L10n.Billing.yearlySaving)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Settings.plansBilling)
        .accessibilityIdentifier("upgrade-interval")
    }

    private func option(_ value: String, symbol: String, title: String, badge: String?) -> some View {
        let selected = interval == value
        return Button {
            withAnimation(Motion.fade) { PlanStore.shared.upgradeInterval = value }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
                Text(title).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                if let badge {
                    Text(badge).font(.lexend(11.2, .semibold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(theme.accent.opacity(0.14)))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? theme.accent : theme.line, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("upgrade-interval-\(value)")
    }

    /// "Choose a plan": Plus (recommended), Pro and Max, or Pro and Max for the horizon (web
    /// `.upgrade-plans`, a radio group).
    private var planChoice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Billing.upgradeChoose).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(offered) { plan in
                planOption(plan)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Billing.upgradeChoose)
        .accessibilityIdentifier("upgrade-plans")
    }

    private func planOption(_ plan: CatalogPlan) -> some View {
        let selected = pick.plan == plan.id
        return Button {
            withAnimation(Motion.fade) { PlanStore.shared.upgradePlan = plan.id }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: BillingCopy.planSymbol(plan.id)).font(.system(size: 17, weight: .medium))
                    .foregroundStyle(theme.accent).frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(BillingCopy.planName(plan.id)).font(.lexend(15, .bold)).foregroundStyle(theme.ink)
                        if plan.id == BillingCopy.recommendedPlan {
                            Text(L10n.Billing.planRecommended).font(.lexend(11.2, .semibold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                        }
                        Spacer(minLength: 8)
                        if let price = store.priceText(plan: plan.id, interval: interval) {
                            Text(price).font(.lexend(13, .semibold)).foregroundStyle(theme.ink).monospacedDigit()
                        }
                    }
                    if let line = BillingCopy.planFor(plan.id) {
                        Text(line).font(.lexend(13.6)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(BillingCopy.keyLimits(plan)).font(.lexend(12.8)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let events = BillingCopy.keyEvents(plan) {
                        Text(events).font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? theme.accent : theme.line, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("upgrade-plan-\(plan.id)")
    }

    /// "Continue with Pro": buys the selected plan and interval.
    private var continueButton: some View {
        let busy = store.busy != nil
        let choice = self.pick
        let label = L10n.Billing.upgradeContinuePlan(plan: BillingCopy.planName(choice.plan))
        return Button {
            Task { await PlanStore.shared.purchase(plan: choice.plan, interval: choice.interval) }
        } label: {
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small).tint(theme.inverse)
                } else {
                    Image(systemName: "arrow.right.circle.fill").font(.system(size: 18, weight: .medium))
                        .accessibilityHidden(true)
                }
                Text(label).font(.lexend(15, .semibold))
            }
            .foregroundStyle(theme.inverse)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityLabel(label)
        .accessibilityIdentifier("upgrade-continue")
    }
}

/// The one-time launch gift, corresponding to the web PlanWelcomeSheet.
struct BillingWelcomeNote: View {
    @Environment(\.theme) private var theme
    let until: Date
    let close: () -> Void
    let seePlans: () -> Void

    private var store: PlanStore { PlanStore.shared }

    var body: some View {
        let prices = BillingCopy.giftPrices(monthly: store.price(plan: "plus", interval: "month"),
                                            yearly: store.price(plan: "plus", interval: "year"))
        BottomSheet(title: L10n.Billing.giftHeadline, closeIdentifier: "billing-welcome-close",
                    titleIdentifier: "billing-welcome-title", footer: AnyView(actions), close: close) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.Billing.welcomeTitle).font(.lexend(14)).foregroundStyle(theme.muted)
                giftRow(L10n.Billing.giftPost, symbol: "globe")
                giftRow(L10n.Billing.giftEvent, symbol: "calendar")
                giftRow(L10n.Billing.giftCommunity, symbol: "person.2")
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Billing.giftFreeUntil(date: L10nFormat.date(until, template: "yMMMd")))
                        .font(.lexend(14, .semibold))
                    if store.status?.offersPurchase == true {
                        Text(L10n.Billing.giftAfter(monthly: prices.monthly, yearly: prices.yearly))
                            .font(.lexend(14)).accessibilityIdentifier("billing-welcome-price")
                    } else {
                        Text(L10n.Billing.appSalesClosed).font(.lexend(14))
                            .accessibilityIdentifier("billing-welcome-sales-closed")
                    }
                    if prices.reference, store.status?.offersPurchase == true {
                        Text(L10n.Billing.giftEuroReference).font(.lexend(11)).foregroundStyle(theme.muted)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                giftRow(L10n.Billing.giftNoCard, symbol: "checkmark.shield")
            }
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("billing-welcome")
        .task { if store.products.isEmpty, store.status?.offersPurchase == true { await store.loadProducts() } }
    }

    private func giftRow(_ title: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                .foregroundStyle(theme.accent).frame(width: 34, height: 34)
                .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title).font(.lexend(14))
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: close) {
                Text(L10n.Billing.welcomeOk).font(.lexend(15, .semibold))
                    .foregroundStyle(theme.inverse)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("billing-welcome-ok")
            Button(action: seePlans) {
                Text(L10n.Billing.giftSeePlans).font(.lexend(15, .semibold))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().strokeBorder(theme.line))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("billing-welcome-plans")
        }
    }
}
