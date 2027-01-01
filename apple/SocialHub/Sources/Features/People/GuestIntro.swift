// Web counterpart: frontend/src/lib/components/GuestIntro.tsx and GuestIntro.css,
// frontend/src/lib/backend/AccountGate.tsx (UsernameField).
import SwiftUI
import SocialHubKit

struct GuestIntro: View {
    @Environment(\.theme) private var theme
    @State private var expanded = false
    var hasGuestData = false
    let onSignup: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(verbatim: "SocialHub") // i18n-ignore: brand
                .font(.lexend(38, .bold))
                .accessibilityAddTraits(.isHeader)
            Text(L10n.People.guestTagline)
                .font(.lexend(16, .semibold))
            Button(action: onSignup) {
                Text(hasGuestData ? L10n.People.guestSignUpSync : L10n.People.guestSignUp)
                    .font(.lexend(16, .bold))
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 48)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 20))
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("guest-signup")
            if hasGuestData {
                // Its own card (owner request 30 Nov 2026; web `.guest-sync-note`): the guest's data
                // lives only on this device.
                HStack(alignment: .top, spacing: 10) {
                    StrokeGlyph(path: "M4 5.5h16v10H4zM2.5 18.5h19M12 8.5v3.5M12 14.2h.01", size: 20, lineWidth: 1.8) // i18n-ignore: SVG path
                        .foregroundStyle(theme.accent)
                        .padding(.top, 1)
                    Text(L10n.People.guestDataNote)
                        .font(.lexend(13))
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: 416)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceStrong.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.People.a11yGuestDataNote)
                .accessibilityIdentifier("guest-sync-note")
            }
            Button(expanded ? L10n.Common.showLess : L10n.People.guestLearnMore) { expanded.toggle() }
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.muted)
                .buttonStyle(.pressable)
            if expanded {
                Text(L10n.People.guestMore)
                    .font(.lexend(16))
                    .frame(maxWidth: 464)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 16)
        .padding(.top, 96)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            GeometryReader { geometry in
                Ellipse()
                    .fill(theme.surfaceStrong)
                    .frame(width: max(geometry.size.width * 1.2, 768), height: 576)
                    .position(x: geometry.size.width / 2, y: -4)
            }
            .clipped()
            .accessibilityHidden(true)
        }
    }
}


/// The compact account sheet. Live mode: the real Sign up and Log in forms on the shared core
/// (LiveAccountForms.swift). Fixture mode: a visual preview of the web's account dialog whose
/// Sign up starts from the local profile's username and checks it against fixture names,
/// offering up to three free alternatives when it is taken.
struct GuestSignupPreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var tab: String
    @State private var name = ""
    @State private var check: UsernameCheck?
    let fromProfile: Bool
    /// On the way to Plus: no tabs, and payment follows.
    let plus: Bool
    let onClose: () -> Void

    init(initialTab: String = "Sign up", fromProfile: Bool = false, plus: Bool = false, onClose: @escaping () -> Void) { // i18n-ignore: tab id
        _tab = State(initialValue: initialTab)
        self.fromProfile = fromProfile
        self.plus = plus
        self.onClose = onClose
    }

    /// Tab ids (English, also used by `guest.signupTab`); shown through `tabLabel`.
    private let tabs = ["Sign up", "Log in", "Link device"] // i18n-ignore: tab ids

    private var forPlus: Bool { plus && tab == "Sign up" } // i18n-ignore: tab id

    private func tabLabel(_ id: String) -> String {
        switch id {
        case "Log in": L10n.People.guestLogIn // i18n-ignore: tab id
        case "Link device": L10n.People.guestLinkDevice // i18n-ignore: tab id
        default: L10n.People.guestSignUp
        }
    }

    var body: some View {
        AccountDialogOverlay(label: L10n.People.guestAccountDialog, close: onClose) { content }
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(forPlus ? L10n.Billing.plusSignUp : tabLabel(tab)).font(.lexend(22, .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if fromProfile {
                        ProfileButton(title: L10n.Common.back, kind: .outline, identifier: "profile-login-back", action: onClose)
                    } else {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .frame(width: 44, height: 44)
                                .background(theme.surfaceSoft, in: Circle())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Common.close)
                    }
                }
                if !forPlus {
                    HStack(spacing: 3) {
                        ForEach(tabs, id: \.self) { label in
                            Button {
                                tab = label
                            } label: {
                                Text(tabLabel(label))
                                    .font(.lexend(12.8, tab == label ? .semibold : .regular))
                                    .foregroundStyle(tab == label ? theme.ink : theme.muted)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(tab == label ? theme.surface : .clear,
                                                in: RoundedRectangle(cornerRadius: 11.2))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(tab == label ? .isSelected : [])
                            .accessibilityIdentifier(label == "Log in" ? "account-login-tab" : "") // i18n-ignore: tab id
                        }
                    }
                    .padding(3)
                    .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel(L10n.People.guestAccountOptions)
                }
                if tab == "Sign up", !fromProfile, let reason = model.guest.signupReason { // i18n-ignore: tab id
                    Text(reason).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("signup-reason")
                }
                if model.guest.isLive || forPlus {
                    switch tab {
                    case "Log in": LiveLoginForm(done: onClose) // i18n-ignore: tab id
                    case "Link device": LiveLinkDeviceForm(done: onClose) // i18n-ignore: tab id
                    default: LiveSignupForm(plus: plus, done: onClose)
                    }
                } else {
                    if tab == "Sign up" { // i18n-ignore: tab id
                        SignupUsernameField(name: $name, check: $check)
                            .onAppear { if name.isEmpty { name = model.guest.username } }
                    }
                    Text(L10n.People.guestWebOnly)
                        .font(.lexend(14))
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("guest-signup-web-only")
                }
                if forPlus {
                    TextLink(title: L10n.Billing.plusHaveAccount) { tab = "Log in" } // i18n-ignore: tab id
                        .accessibilityIdentifier("plus-have-account")
                }
            }
    }
}

/// The centred web account dialog used for sign-in, sign-up and device approval.
struct AccountDialogOverlay<Content: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var contentHeight: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            let padding = min(24, max(16, proxy.size.width * 0.04))
            let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
            ZStack {
                Color(red: 15 / 255, green: 18 / 255, blue: 16 / 255).opacity(0.52)
                    .background(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                // One scroll view that is only as tall as its form, as in DemoMenu. A ViewThatFits between the form and a
                // scrolling copy swapped copies when the keyboard took space, and the entries were lost with the first one.
                ScrollView {
                    content().padding(padding)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: contentHeight)
                .frame(width: min(432, max(0, proxy.size.width - 32)))
                .foregroundStyle(theme.ink)
                .background(theme.surface, in: shape)
                .clipShape(shape)
                .overlay(shape.strokeBorder(theme.line, lineWidth: 1).allowsHitTesting(false))
                .shadow(color: theme.shadow, radius: 3, y: 3)
                .padding(.vertical, 16)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, close)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

}

/// The signup Username field: checked 300 ms after typing (the server's `username_check` in
/// live mode, fixture names otherwise), with free alternatives to pick when it is taken.
struct SignupUsernameField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Binding var name: String
    @Binding var check: UsernameCheck?

    private var problem: String { name.isEmpty ? "" : LocalUsername.problem(name) }
    private var taken: Bool { check?.available == false }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LocalUsernameField(text: $name, invalid: !problem.isEmpty || taken, identifier: "signup-username")
            Text(status)
                .font(.lexend(13.6, problem.isEmpty && !taken ? .regular : .semibold))
                .foregroundStyle(problem.isEmpty && !taken ? theme.muted : theme.accent)
                .accessibilityIdentifier("signup-username-status")
            if let check, !check.available, !check.suggestions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(check.suggestions, id: \.self) { suggestion in
                        ProfileButton(title: suggestion, kind: .outline, identifier: "signup-suggestion-\(suggestion)") {
                            name = suggestion
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.People.guestUsernames)
                .accessibilityIdentifier("signup-suggestions")
            }
        }
        .task(id: name) {
            check = nil
            guard !name.isEmpty, LocalUsername.problem(name).isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            if let live = model.guest.live {
                let result = try? await live.checkUsername(name)
                if !Task.isCancelled { check = result }
            } else {
                check = UsernameCheck.fixture(name, taken: model.guest.takenUsernames(model.fixtures.people + [model.state.me]))
            }
        }
    }

    private var status: String {
        if !problem.isEmpty { return problem }
        guard let check else { return "" }
        return check.available ? L10n.People.usernameAvailable(name: name) : L10n.People.usernameTaken(name: name)
    }
}


struct GuestPreviewLabel: View {
    /// Fixture guest mode (`-SHGuestPreview`).
    static let fixtureGuest = ProcessInfo.processInfo.arguments.contains("-SHGuestPreview")
    /// Fixture content is labelled "Dummy" only in the fixture guest preview (UI tests). The live
    /// app has no sample content at all.
    static let enabled = fixtureGuest
    @Environment(\.theme) private var theme
    var overlay = false

    var body: some View {
        Text(L10n.People.dummyLabel)
            .font(.lexendFixed(12, .semibold))
            .foregroundStyle(overlay ? Color.white : theme.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(overlay ? Color.black.opacity(0.52) : theme.surfaceStrong, in: Capsule())
    }
}
