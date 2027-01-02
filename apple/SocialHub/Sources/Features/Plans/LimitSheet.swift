// A guest reached a real limit: the free way first, then Plus (Guest and Plus). One look for all of
// them; the words and numbers come from where the limit is. Behind `GuestPlus`.
//
// Web counterparts: frontend/src/lib/components/LimitSheet.tsx, GroupLimitSheet.tsx
import SwiftUI
import SocialHubKit

struct LimitSheet: View {
    struct Way { let icon: LucideIcon; let title: String; let note: String }

    @Environment(\.theme) private var theme
    let title: String
    let note: String
    /// What works without paying; it really has to.
    let free: Way
    let plus: Way
    /// The App Store's; without one the line is missing.
    let price: String?
    var leave = L10n.Onboarding.notNow
    let goFree: () -> Void
    let signUp: () -> Void
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: title, note: note, tint: .hex(0x6b3a28), closeIdentifier: "limit-close", identifier: "limit", close: close) {
            VStack(spacing: 10) {
                Button(action: goFree) { row(free, leads: true) }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("limit-free")
                row(plus, leads: false)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("limit-plus-way")
                RefinedMainButton(title: L10n.Billing.plusSignUp, icon: .sparkles, maxWidth: .infinity, height: 56,
                                  identifier: "limit-plus", action: signUp)
                if let price {
                    Text(price).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82)).multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                        .accessibilityIdentifier("limit-price")
                }
                Button(action: close) {
                    Text(leave).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("limit-later")
            }
        }
    }

    private func row(_ way: Way, leads: Bool) -> some View {
        HStack(spacing: 14) {
            RefinedIcon(way.icon, size: 22)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.ink.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(way.title).font(.lexend(16, .semibold))
                Text(way.note).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if leads { RefinedIcon(.chevronRight, size: 20) }
        }
        .foregroundStyle(theme.ink)
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 10)
        .frame(minHeight: 68)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(theme.isDark ? Color.hex(0x100e0e).opacity(0.45) : theme.surface.opacity(0.72)))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// "Six people is a big group": whoever has no Plus wants one more than their group may hold.
struct GroupLimit: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var shown: Bool

    func body(content: Content) -> some View {
        let limits = model.planLimits
        let size = limits.groupMembers ?? 5
        content.refinedSheet(isPresented: $shown) {
            LimitSheet(title: L10n.Groups.limitTitle, note: L10n.Groups.limitNote(count: size),
                       free: .init(icon: .usersRound, title: L10n.Groups.limitFree(count: size), note: L10n.Groups.limitFreeNote),
                       plus: .init(icon: .sparkles, title: L10n.Groups.limitPlus(count: limits.plusGroupMembers ?? 50), note: L10n.Groups.limitPlusNote),
                       price: PlanStore.shared.plusPrices.map { L10n.Billing.keepSafePrice(price: $0.month) },
                       goFree: { shown = false },
                       signUp: {
                           shown = false
                           if model.guest.active { model.guest.openPlusSignup() } else { PlanStore.shared.startSignup() }
                       },
                       close: { shown = false })
        }
    }
}
