// The upgrade sheet, in context only (docs/specs/subscriptions.md "Clients"): when a Free account
// taps Post, Create event, Create project or Create community (or the server answers 402
// `plan_required`), a bottom sheet over the blurred app says what Plus includes and why it costs
// money, with a monthly/yearly choice and Continue, which starts the StoreKit purchase at Apple's
// localized price. 402 `plan_horizon` shows the horizon variant offering Pro. No banners and no
// nagging elsewhere. Also the launch promo's one-time welcome note (section 5).
//
// Paid on the web (`source == "stripe"`): no prices and no purchase, only "Manage on the web"
// (App Review guideline 3.1.3).
//
// Web counterparts: frontend/src/lib/components/UpgradeSheet.tsx, UpgradeSheet.css,
// frontend/src/lib/components/BillingWelcome.tsx, frontend/tests/flows/upgrade.spec.ts
import SwiftUI
import SocialHubKit

/// Over the whole app (SocialHubApp): the upgrade sheet and the welcome note.
struct PlanSheetsLayer: View {
    private var store: PlanStore { PlanStore.shared }

    var body: some View {
        ZStack {
            if let reason = store.upgrade {
                UpgradeSheet(reason: reason, close: { withAnimation(Motion.fade) { PlanStore.shared.upgrade = nil } })
                    .id(reason.title)
                    .transition(.opacity)
            } else if store.showsWelcome {
                BillingWelcomeNote(close: { withAnimation(Motion.fade) { PlanStore.shared.dismissWelcome() } })
                    .transition(.opacity)
            }
        }
        .animation(Motion.fade, value: store.upgrade == nil)
    }
}

struct UpgradeSheet: View {
    @Environment(\.theme) private var theme
    let reason: UpgradeReason
    let close: () -> Void

    private var store: PlanStore { PlanStore.shared }
    private var status: BillingStatus? { store.status }
    private var plan: String { reason.plan }
    private var interval: String { store.upgradeInterval }
    private var offered: CatalogPlan? {
        status?.catalogPlan(plan) ?? BillingStatus.catalogFixture.first { $0.id == plan }
    }

    var body: some View {
        BottomSheet(title: reason.title, closeIdentifier: "upgrade-close", titleIdentifier: "upgrade-title", close: close) {
            VStack(alignment: .leading, spacing: 16) {
                if case .horizon(let days) = reason {
                    paragraph(L10n.Billing.horizonBody(days: days)).accessibilityIdentifier("upgrade-horizon")
                } else {
                    paragraph(L10n.Billing.upgradeLead).accessibilityIdentifier("upgrade-lead")
                    includes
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
                    include("bubble.left.and.bubble.right", L10n.Billing.upgradeFreeStays)
                        .accessibilityIdentifier("upgrade-free-stays")
                }
                if status?.paidOnWeb == true {
                    // Bought on the web: text only, no link, no price, no purchase.
                    paragraph(L10n.Billing.manageOnWeb(plan: BillingCopy.planName(status?.subscription?.plan ?? status?.plan ?? plan)))
                        .accessibilityIdentifier("upgrade-manage-web")
                } else {
                    intervalChoice
                    continueButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("upgrade-sheet")
        .task { if store.products.isEmpty { await store.loadProducts() } }
    }

    private func paragraph(_ text: String, muted: Bool = false) -> some View {
        Text(text).font(.lexend(14.4)).foregroundStyle(muted ? theme.muted : theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// What Plus includes, from the server's catalog (web `includes`).
    private var includes: some View {
        let limits = offered?.limits ?? [:]
        let posts = limits[.publicPosts]?.month ?? 0
        let photos = limits[.publicMedia]?.month ?? 0
        let videos = limits[.videos]?.month ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            include("photo", L10n.Billing.upgradeIncludesPosts(posts: posts, photos: photos))
            if videos > 0 { include("video", L10n.Billing.upgradeIncludesVideos(videos: videos)) }
            include("calendar", L10n.Billing.upgradeIncludesEvents)
            include("person.3", L10n.Billing.upgradeIncludesCommunities)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("upgrade-includes")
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

    /// Monthly or yearly, each with StoreKit's price (web `.upgrade-interval`).
    private var intervalChoice: some View {
        HStack(spacing: 10) {
            option("month", symbol: "calendar", title: L10n.Billing.intervalMonth, badge: nil)
            option("year", symbol: "calendar.badge.clock", title: L10n.Billing.intervalYear, badge: L10n.Billing.yearlySaving)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("upgrade-interval")
    }

    private func option(_ value: String, symbol: String, title: String, badge: String?) -> some View {
        let selected = interval == value
        return Button {
            withAnimation(Motion.fade) { PlanStore.shared.upgradeInterval = value }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.accent)
                        .accessibilityHidden(true)
                    Text(title).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                }
                if let price = store.priceText(plan: plan, interval: value) {
                    Text(price).font(.lexend(13)).foregroundStyle(theme.ink).monospacedDigit()
                }
                if let badge {
                    Text(badge).font(.lexend(11.2, .semibold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(theme.accent.opacity(0.14)))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? theme.accent : theme.line, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("upgrade-interval-\(value)")
    }

    private var continueButton: some View {
        let busy = store.busy != nil
        return Button {
            Task { await PlanStore.shared.purchase(plan: plan, interval: interval) }
        } label: {
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small).tint(theme.inverse)
                } else {
                    Image(systemName: "arrow.right.circle.fill").font(.system(size: 18, weight: .medium))
                        .accessibilityHidden(true)
                }
                Text(L10n.Billing.upgradeContinue).font(.lexend(15, .semibold))
            }
            .foregroundStyle(theme.inverse)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityLabel(L10n.Billing.upgradeContinue)
        .accessibilityIdentifier("upgrade-continue")
    }
}

/// The launch promo's one-time welcome note (docs/specs/subscriptions.md section 5): the App
/// Store price of Plus after the free month, and that nothing is charged (web PlanWelcomeSheet).
struct BillingWelcomeNote: View {
    @Environment(\.theme) private var theme
    let close: () -> Void

    private var price: String {
        // StoreKit's localized price; the server's catalog never names App Store prices.
        PlanStore.shared.price(plan: "plus", interval: "month") ?? "…" // i18n-ignore: price placeholder until StoreKit answers
    }

    var body: some View {
        BottomSheet(title: L10n.Billing.welcomeTitle, closeIdentifier: "billing-welcome-close",
                    titleIdentifier: "billing-welcome-title", close: close) {
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.Billing.welcomeBody(price: price)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "creditcard").font(.system(size: 16, weight: .medium)).foregroundStyle(theme.accent)
                        .frame(width: 22).accessibilityHidden(true)
                    Text(L10n.Billing.welcomeNoCharge).font(.lexend(13)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Button(action: close) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.system(size: 16, weight: .semibold)).accessibilityHidden(true)
                        Text(L10n.Billing.welcomeOk).font(.lexend(15, .semibold))
                    }
                    .foregroundStyle(theme.inverse)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("billing-welcome-ok")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("billing-welcome")
        .task { if PlanStore.shared.products.isEmpty { await PlanStore.shared.loadProducts() } }
    }
}
