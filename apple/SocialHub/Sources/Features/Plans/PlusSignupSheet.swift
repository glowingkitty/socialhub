// Signing up for Plus, after the account is there: the App Store's payment and "You have Plus".
// Behind `GuestPlus`; `PlanStore.signup` holds the page that shows.
//
// Web counterparts: frontend/src/lib/components/PlusSignupSheet.tsx, PlusSignupSheet.css
import SwiftUI
import SocialHubKit

struct PlusSignupSheet: View {
    @Environment(\.theme) private var theme
    let view: PlusSignup.View
    let kept: PlusSignup.Kept
    let price: String?
    /// To payment again, or ask again whether it arrived.
    let retry: () -> Void
    let close: () -> Void

    private var title: String {
        switch view {
        case .opening: L10n.Billing.plusOpening
        case .stopped: L10n.Billing.plusStopped
        case .unconfirmed: L10n.Billing.plusUnconfirmed
        case .error: L10n.Billing.plusErrorTitle
        case .done: L10n.Billing.plusDone
        }
    }
    private var note: String? {
        switch view {
        case .opening: nil
        case .stopped: L10n.Billing.plusStoppedNote
        case .unconfirmed: L10n.Billing.plusUnconfirmedNote
        case .error(let message): message
        case .done: L10n.Billing.plusDoneNote
        }
    }

    var body: some View {
        RefinedSheet(title: title, note: note, tint: .hex(0x6b3a28), closeDisabled: view == .opening,
                     closeIdentifier: "plus-signup-close", identifier: "plus-signup", close: close) {
            VStack(spacing: 10) {
                switch view {
                case .opening:
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity, minHeight: 72)
                        .accessibilityLabel(L10n.Billing.plusOpening)
                case .done:
                    rows
                    if let price {
                        Text(price).font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82)).multilineTextAlignment(.center)
                            .padding(.vertical, 4)
                            .accessibilityIdentifier("plus-signup-price")
                    }
                    button(L10n.Common.done, .check, "plus-signup-done", close)
                case .stopped, .error:
                    button(L10n.Billing.plusPay, .creditCard, "plus-signup-pay", retry)
                    later
                case .unconfirmed:
                    button(L10n.Billing.plusCheckAgain, .refreshCw, "plus-signup-check", retry)
                    later
                }
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 8) {
            if kept.people > 0 { row(.usersRound, L10n.Billing.plusKeptPeople(count: kept.people)) }
            if kept.chats > 0 { row(.messageCircle, L10n.Billing.plusKeptChats(count: kept.chats)) }
            if kept.notes > 0 { row(.pencil, L10n.Billing.plusKeptNotes(count: kept.notes)) }
            row(.monitorSmartphone, L10n.Billing.plusDevices)
        }
    }

    private func row(_ icon: LucideIcon, _ text: String) -> some View {
        HStack(spacing: 14) {
            RefinedIcon(icon, size: 20)
            Text(text).font(.lexend(16)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 18).padding(.vertical, 8)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(theme.isDark ? Color.hex(0x100e0e).opacity(0.45) : theme.surface.opacity(0.72)))
        .accessibilityElement(children: .combine)
    }

    private func button(_ title: String, _ icon: LucideIcon, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        RefinedMainButton(title: title, icon: icon, maxWidth: .infinity, height: 56, identifier: identifier, action: action)
    }

    private var later: some View {
        Button(action: close) {
            Text(L10n.Onboarding.notNow).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("plus-signup-later")
    }
}

/// Shows the pages while a sign-up for Plus is under way.
struct PlusSignupHost: ViewModifier {
    @Environment(AppModel.self) private var model
    private var store: PlanStore { PlanStore.shared }
    /// The last page stays while the sheet slides away.
    @State private var last = PlusSignup.View.opening

    func body(content: Content) -> some View {
        content
            .onChange(of: store.signup, initial: true) { _, view in if let view { last = view } }
            .refinedSheet(isPresented: Binding(get: { store.signup != nil }, set: { if !$0 { store.endSignup() } })) {
                PlusSignupSheet(view: store.signup ?? last, kept: PlusSignup.Kept(model.state, live: model.guest.isLive),
                                price: PlusSignup.price(store.status, month: store.plusPrices?.month) { date in
                                    date.formatted(Date.FormatStyle(locale: L10n.locale).day().month(.wide).year())
                                },
                                retry: store.retrySignup, close: store.endSignup)
            }
    }
}
