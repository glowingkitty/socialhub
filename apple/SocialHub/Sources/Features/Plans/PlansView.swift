// Settings → Plan, read-only (owner rule, 14 Dec 2026): the plan in force and how it stands, the
// four tiers' limits side by side, and what is left of this quota month. Unlike the web page it
// shows no prices, no monthly/yearly toggle, no launch-gift offer and no buttons to buy, switch
// or manage: digital subscriptions inside an Apple app fall under Apple's payment rules, and the
// owner has not yet chosen between In-App Purchase and a link-out (docs/reports/apple-payments.md).
// The plan itself (bought on the web) applies here as everywhere. Wording: SocialHubKit
// Billing.swift `BillingCopy`, the same keys as the web.
//
// Web counterparts: frontend/src/lib/components/PlansSettings.tsx, PlansSettings.css,
// frontend/src/lib/billing.ts, frontend/tests/flows/plans.spec.ts
import SwiftUI
import SocialHubKit

struct PlansView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// UI tests and previews: a fixed status (nil loads the account's or the demo's).
    var fixed: BillingStatus? = nil

    @State private var status: BillingStatus?
    @State private var quota: PostQuota?
    @State private var failed = false
    @State private var showLeft = false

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
        .accessibilityIdentifier("plans")
    }

    private func load() async {
        if let fixed { status = fixed; return }
        if model.livePostsActive, let live = model.guest.live {
            do { status = try await live.billingStatus() ?? BillingStatus.fixture() } catch { failed = true }
        } else {
            status = BillingStatus.fixture()
        }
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

    @ViewBuilder
    private func content(_ status: BillingStatus) -> some View {
        let line = BillingCopy.statusLine(status, date: date)
        let pastDue = status.subscription?.entitled == true && status.subscription?.status == "past_due"
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Settings.plansCurrent(plan: BillingCopy.planName(status.plan)))
                    .font(.lexend(16.8, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("plans-current")
                if let line {
                    Text(line).font(.lexend(12.8))
                        .foregroundStyle(pastDue ? Color.hex(0xB3261E) : theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                note(L10n.Settings.plansReadOnly)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))

            Text(L10n.Settings.plansCompare).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            ForEach(status.plans) { plan in
                let current = status.plan == plan.id
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(BillingCopy.planName(plan.id)).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        if current {
                            Text(L10n.Settings.plansYourPlan).font(.lexend(11.2, .semibold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                        }
                    }
                    ForEach(QuotaName.allCases, id: \.self) { name in
                        row(BillingCopy.limitLabel(name), BillingCopy.limitText(plan.limits[name], gib: name == .uploadBytes))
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

            note(L10n.Settings.plansPostingFree)

            Button {
                showLeft.toggle()
                if showLeft && quota == nil { Task { await loadQuota() } }
            } label: {
                Text(showLeft ? L10n.Settings.plansHideLeft : L10n.Settings.plansSeeLeft)
                    .font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                    .padding(.horizontal, 14).frame(minHeight: 40)
                    .background(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("plans-left-toggle")

            if showLeft {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Settings.plansLeftTitle(date: date(status.quotaMonthEndsAt)))
                        .font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                    if let quota {
                        ForEach(QuotaName.allCases, id: \.self) { name in
                            let gib = name == .uploadBytes
                            let n: (Int) -> String = { gib ? "\(L10nFormat.number(Double($0) / 1_073_741_824, fractionDigits: 1)) GB" : L10nFormat.number($0) } // i18n-ignore: number with unit
                            if let month = quota.quotas[name]?.month {
                                row(BillingCopy.limitLabel(name), L10n.Settings.plansLeftOf(left: n(month.left), limit: n(month.limit)))
                            } else {
                                row(BillingCopy.limitLabel(name), L10n.Settings.plansNoLimit)
                            }
                        }
                    } else {
                        note(L10n.Settings.plansLoading)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityIdentifier("plans-left")
            }
        }
    }
}
