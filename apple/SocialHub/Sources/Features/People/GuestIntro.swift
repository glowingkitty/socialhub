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
            Text("SocialHub")
                .font(.lexend(38, .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Meet friends in person &\nstay connected.\nNo ads, no bots, privacy first.")
                .font(.lexend(16, .semibold))
            Button(action: onSignup) {
                Text(hasGuestData ? "Sign up to sync" : "Sign up")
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
                    StrokeGlyph(path: "M4 5.5h16v10H4zM2.5 18.5h19M12 8.5v3.5M12 14.2h.01", size: 20, lineWidth: 1.8)
                        .foregroundStyle(theme.accent)
                        .padding(.top, 1)
                    Text("Saved only on this device: deleting the app removes your guest contacts and chats. Sign up to sync across devices.")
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
                .accessibilityLabel("Guest data: saved only on this device. Deleting the app removes your guest contacts and chats. Sign up to sync across devices.")
                .accessibilityIdentifier("guest-sync-note")
            }
            Button(expanded ? "Show less" : "Or learn more") { expanded.toggle() }
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.muted)
                .buttonStyle(.pressable)
            if expanded {
                Text("Browse public profiles and posts as a guest. Create a free account to sync your contacts and chats across devices.")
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
    let onClose: () -> Void

    init(initialTab: String = "Sign up", onClose: @escaping () -> Void) {
        _tab = State(initialValue: initialTab)
        self.onClose = onClose
    }

    private let tabs = ["Sign up", "Log in", "Link device"]

    var body: some View {
        AccountDialogOverlay(label: "SocialHub account", close: onClose) { content }
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(tab).font(.lexend(22, .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .frame(width: 44, height: 44)
                            .background(theme.surfaceSoft, in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Close")
                }
                HStack(spacing: 3) {
                    ForEach(tabs, id: \.self) { label in
                        Button {
                            tab = label
                        } label: {
                            Text(label)
                                .font(.lexend(12.8, tab == label ? .semibold : .regular))
                                .foregroundStyle(tab == label ? theme.ink : theme.muted)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(tab == label ? theme.surface : .clear,
                                            in: RoundedRectangle(cornerRadius: 11.2))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(tab == label ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel("Account options")
                if model.guest.isLive {
                    switch tab {
                    case "Log in": LiveLoginForm(done: onClose)
                    case "Link device": LiveLinkDeviceForm(done: onClose)
                    default: LiveSignupForm(done: onClose)
                    }
                } else {
                    if tab == "Sign up" {
                        SignupUsernameField(name: $name, check: $check)
                            .onAppear { if name.isEmpty { name = model.guest.username } }
                    }
                    Text("Account setup is available in the web preview.")
                        .font(.lexend(14))
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("guest-signup-web-only")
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

    var body: some View {
        GeometryReader { proxy in
            let padding = min(24, max(16, proxy.size.width * 0.04))
            let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
            ZStack {
                Color(red: 15 / 255, green: 18 / 255, blue: 16 / 255).opacity(0.52)
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                ViewThatFits(in: .vertical) {
                    content().padding(padding)
                    ScrollView { content().padding(padding) }
                }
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
                .accessibilityLabel("Available usernames")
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
        return check.available ? "\(name) is available." : "\(name) is already taken."
    }
}


struct GuestPreviewLabel: View {
    /// Fixture guest mode (`-SHGuestPreview`).
    static let fixtureGuest = ProcessInfo.processInfo.arguments.contains("-SHGuestPreview")
    /// Fixture content is labelled "Dummy": in the fixture guest preview, and always in live mode
    /// (events and spaces are not live yet; an account's posts are, and carry no label).
    static let enabled = fixtureGuest || DataMode.live
    @Environment(\.theme) private var theme
    var overlay = false

    var body: some View {
        Text("Dummy")
            .font(.lexendFixed(12, .semibold))
            .foregroundStyle(overlay ? Color.white : theme.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(overlay ? Color.black.opacity(0.52) : theme.surfaceStrong, in: Capsule())
    }
}
