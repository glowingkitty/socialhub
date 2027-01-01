// "Keep Lena, Ravi and Elif safe": the sheet a guest sees after the third person they met. Behind
// `GuestPlus`. The price is the App Store's; without one the line is missing.
//
// Web counterparts: frontend/src/lib/components/KeepSafeSheet.tsx, KeepSafeHost.tsx
import SwiftUI
import SocialHubKit

struct KeepSafeSheet: View {
    @Environment(\.theme) private var theme
    /// The latest three people met.
    let people: [Person]
    /// Plus by the month.
    let price: String?
    let signUp: () -> Void
    /// Saving a copy oneself; the row is missing until guests can really do it.
    var copy: (() -> Void)? = nil
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: L10n.Billing.keepSafeTitle(names: KeepSafe.names(people)), note: L10n.Billing.keepSafeBody,
                     picture: AnyView(faces), pictureHeight: 146, pictureFades: false, tint: .hex(0x6b3a28),
                     closeIdentifier: "keep-safe-close", identifier: "keep-safe", close: close) {
            VStack(spacing: 10) {
                RefinedMainButton(title: L10n.Billing.plusSignUp, icon: .sparkles, maxWidth: .infinity, height: 56,
                                  identifier: "keep-safe-plus", action: signUp)
                if let price {
                    Text(L10n.Billing.keepSafePrice(price: price))
                        .font(.lexend(14)).foregroundStyle(theme.ink.opacity(0.82)).multilineTextAlignment(.center)
                        .padding(.bottom, 6)
                        .accessibilityIdentifier("keep-safe-price")
                }
                if let copy {
                    row(L10n.Billing.keepSafeCopy, icon: .hardDrive, identifier: "keep-safe-copy", action: copy)
                }
                row(L10n.Onboarding.notNow, icon: nil, identifier: "keep-safe-later", action: close)
            }
        }
    }

    private var faces: some View {
        HStack(spacing: -14) {
            ForEach(people) { person in
                Avatar(path: person.avatar, size: 76, ring: 4, id: person.id, name: person.name)
            }
        }
        .padding(.top, 44).padding(.bottom, 26)
        .accessibilityHidden(true)
    }

    private func row(_ title: String, icon: LucideIcon?, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { RefinedIcon(icon, size: 20) }
                Text(title).font(.lexend(16, .semibold)).multilineTextAlignment(.center)
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 20).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Capsule().fill(icon == nil ? Color.clear : theme.isDark ? Color.hex(0x100e0e).opacity(0.45) : theme.surface.opacity(0.72)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(identifier)
    }
}

/// Shows the sheet to a guest when it is due and nothing else is open.
struct KeepSafeHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var shown = false
    @State private var people: [Person] = []

    private var met: [Person] { KeepSafe.metPeople(model.shownPeople) }
    private var waiting: Bool { GuestPlus.isOn() && model.guest.active && !shown && met.count >= KeepSafe.from }
    private var free: Bool {
        model.overlay == .none && !model.guest.signupOpen && !model.guest.profileLoginOpen && model.guest.legalDoc == nil
            && model.guest.privacySheet == nil && !model.appLock.locked && scenePhase == .active && !SystemSheets.anyOpen
    }

    func body(content: Content) -> some View {
        content
            .task(id: waiting) {
                while waiting, KeepSafe.due(met: met.count, askedAt: UserDefaults.standard.double(forKey: KeepSafe.askedKey)) {
                    try? await Task.sleep(for: .seconds(1.5))
                    if Task.isCancelled { return }
                    guard free else { continue }
                    UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: KeepSafe.askedKey)
                    people = Array(met.prefix(KeepSafe.from))
                    shown = true
                }
            }
            .refinedSheet(isPresented: $shown) {
                KeepSafeSheet(people: people, price: PlanStore.shared.plusPrices?.month, signUp: {
                    shown = false
                    model.guest.signupTab = "Sign up" // i18n-ignore: tab id
                    model.guest.signupOpen = true
                }, close: { shown = false })
            }
    }
}
