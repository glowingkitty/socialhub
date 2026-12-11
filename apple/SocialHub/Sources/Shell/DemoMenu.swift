import SwiftUI
import SocialHubKit

// Settings behind ••• (owner request 28 Nov 2026): the groups with icons from
// `SettingsGroup` (kit), each on its own page with one "‹ Settings" back button and a close
// button; Delete account is the last row and opens its confirmation directly. The menu scrolls
// when it is taller than the screen. Account and profile → Moderation status is a page inside the
// group (strikes are private and listed only there; `?moderation=status` opens it at once).
//
// Web counterparts: frontend/src/lib/components/SettingsMenu.tsx (SettingsSubpage), AppShell.tsx
// (group contents), ConnectionSettings.tsx (Rejected requests, Email notifications),
// MessageRequestSettings.tsx (Message requests and People), StorageSettings.tsx (Storage & data),
// SecuritySettings.tsx (Security),
// frontend/tests/flows/settings-menu.spec.ts
struct DemoMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var group: SettingsGroup?
    /// Account and profile → Moderation status is open (its own state: leaving the group and
    /// coming back starts at the group page, web `SettingsSubpage`).
    @State private var moderation = false
    @AccessibilityFocusState private var backFocused: Bool
    /// The page's own height: the menu hugs it and scrolls only when it doesn't fit.
    @State private var contentHeight: CGFloat?
    let close: () -> Void

    var body: some View {
        let bound = Bindable(model)
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            // One scroll view that is only as tall as its page. (A ViewThatFits between the page and
            // a scrolling copy swapped copies when the keyboard took space, which rebuilt a focused
            // field such as the Buffer key and closed the keyboard at once.)
            ScrollView {
                content(bound)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight)
            .frame(width: 340)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: Color.hex(0x182719, alpha: 0x29), radius: 35, x: 0, y: 18)
            .padding(.leading, 15)
            .padding(.top, 75)
            .padding(.trailing, 15)
            .padding(.bottom, 15)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("demo-menu")
            #if os(macOS)
            .onExitCommand { if group != nil { show(nil) } else { close() } }
            #endif
        }
        .onAppear(perform: takeModerationRequest)
        .onChange(of: model.moderationStatusPending) { _, _ in takeModerationRequest() }
        .onAppear(perform: takeSecurityRequest)
        .onChange(of: model.securitySettingsPending) { _, _ in takeSecurityRequest() }
    }

    /// A tapped security alert: Settings → Security.
    private func takeSecurityRequest() {
        guard model.securitySettingsPending else { return }
        model.securitySettingsPending = false
        group = .security
        moderation = false
    }

    /// `?moderation=status` or a hidden comment's notice: Account and profile → Moderation status.
    private func takeModerationRequest() {
        guard model.moderationStatusPending else { return }
        model.moderationStatusPending = false
        group = .account
        moderation = true
    }

    private var signedIn: Bool { model.guest.live?.isSignedIn == true }

    private func show(_ next: SettingsGroup?) {
        animate(reduced, Motion.page(reduced:)) {
            group = next
            moderation = false
        }
        backFocused = next != nil
    }

    @ViewBuilder
    private func content(_ bound: Bindable<AppModel>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let group {
                HStack {
                    Button { show(nil) } label: {
                        HStack(spacing: 4) {
                            Text("‹").font(.lexend(18))
                            Text("Settings").font(.lexend(13.6, .semibold))
                        }
                        .foregroundStyle(theme.ink)
                        .padding(.leading, 10).padding(.trailing, 14)
                        .frame(minHeight: 40)
                        .background(Capsule().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Back to Settings")
                    .accessibilityIdentifier("settings-back")
                    .accessibilityFocused($backFocused)
                    Spacer()
                    closeButton
                }
                HStack(spacing: 10) {
                    StrokeGlyph(path: group.iconPath, size: 22, lineWidth: 1.7).foregroundStyle(theme.accent)
                    Text(group.label).font(.lexend(16.8, .bold))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 14) { page(group, bound) }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(group.label)
                    .accessibilityIdentifier("settings-page-\(group.rawValue)")
            } else {
                HStack(alignment: .center) {
                    Text("Settings").font(.lexend(16.8, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    closeButton
                }
                VStack(spacing: 0) {
                    ForEach(SettingsGroup.allCases) { item in
                        groupRow(item, last: item == SettingsGroup.allCases.last)
                    }
                }
            }
        }
        .padding(24)
    }

    private var closeButton: some View {
        Button(action: close) {
            Text("×").font(.lexend(20.8))
                .frame(width: 34, height: 34)
                .background(Circle().fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Close settings")
    }

    private func groupRow(_ item: SettingsGroup, last: Bool) -> some View {
        let danger = item == .delete
        return Button {
            if item.actsAtOnce {
                close(); model.guest.privacySheet = .delete
            } else {
                show(item)
            }
        } label: {
            HStack(spacing: 12) {
                StrokeGlyph(path: item.iconPath, size: 22, lineWidth: 1.7)
                    .foregroundStyle(danger ? Color.hex(0xB3261E) : theme.accent)
                Text(item.label).font(.lexend(14.4))
                Spacer()
                if !item.actsAtOnce { Text("›").font(.lexend(19)).foregroundStyle(theme.muted) }
            }
            .foregroundStyle(danger ? Color.hex(0xB3261E) : theme.ink)
            .frame(minHeight: 48)
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(theme.line).frame(height: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(item.label)
        .accessibilityIdentifier(item == .delete ? "menu-delete-account" : "settings-group-\(item.rawValue)")
    }

    private func goToAddContact(_ prepare: () -> Void = {}) {
        close()
        prepare()
        model.prepareSwitch(to: .addContact)
        animate(reduced, Motion.page(reduced:)) { model.select(.addContact) }
    }

    @ViewBuilder
    private func page(_ group: SettingsGroup, _ bound: Bindable<AppModel>) -> some View {
        switch group {
        case .account where moderation:
            VStack(alignment: .leading, spacing: 14) {
                Button { animate(reduced, Motion.page(reduced:)) { moderation = false } } label: {
                    Text(ModerationCopy.back).font(.lexend(13.3)).foregroundStyle(theme.ink)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("moderation-back")
                Text(ModerationCopy.menuItem).font(.lexend(16, .bold)).accessibilityAddTraits(.isHeader)
                ModerationStatusView(onNavigate: close)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ModerationCopy.menuItem)
            .accessibilityIdentifier("settings-subpage-moderation")
        case .account:
            VStack(spacing: 0) {
                if model.guest.isLive && !signedIn {
                    MenuRow(title: "Log in", trailing: "") {
                        close(); model.guest.signupTab = "Log in"; model.guest.signupOpen = true
                    }
                    .accessibilityIdentifier("menu-log-in")
                }
                MenuRow(title: "Edit profile", trailing: "") {
                    close()
                    model.guest.require(.profile) { animate(reduced, Motion.page(reduced:)) { model.openOwnProfile() } }
                }
                .accessibilityIdentifier("menu-edit-profile")
                // The username lives here; the profile is edited in place (owner request, 5 Dec 2026).
                if signedIn, !model.guest.username.isEmpty {
                    (Text("Username ").foregroundStyle(theme.muted)
                        + Text(OwnAbout.settingsUsername(model.guest.username)).fontWeight(.semibold).foregroundStyle(theme.ink)
                        + Text(OwnAbout.settingsUsernameNote).font(.lexend(12)).foregroundStyle(theme.muted))
                        .font(.lexend(14))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4).padding(.bottom, 8)
                        .accessibilityIdentifier("settings-username")
                }
                if signedIn {
                    MenuRow(title: "Link a device", trailing: "") { close(); model.deviceApprovalCode = "" }
                        .accessibilityIdentifier("menu-link-device")
                    // An unprotected account is asked to protect itself first ("Before you sign out").
                    MenuRow(title: "Log out", trailing: "", accent: true) { close(); model.requestSignOut() }
                        .accessibilityIdentifier("menu-sign-out")
                }
                // Strikes are private: only here, never on posts, the profile or the composer.
                // Accounts and the fixture demo (which keeps its strikes on this device); not guests.
                if signedIn || !model.guest.isLive {
                    MenuRow(title: ModerationCopy.menuItem, trailing: "") {
                        animate(reduced, Motion.page(reduced:)) { moderation = true }
                    }
                    .accessibilityIdentifier("menu-moderation-status")
                }
            }
        case .privacy:
            VStack(alignment: .leading, spacing: 0) {
                if model.showsVerificationMenu {
                    let verified = model.verificationStatus?.state == .verified
                    Button {
                        close()
                        model.openVerification()
                    } label: {
                        HStack(spacing: 6) {
                            Text(verified ? "Profile verified" : "Verify your profile").font(.lexend(13.3))
                            if verified { VerifiedBadgeView(size: 15) }
                            Spacer()
                        }
                        .foregroundStyle(theme.ink)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(verified ? "Profile verified" : "Verify your profile")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("menu-verify")
                }
                if signedIn {
                    MenuRow(title: "Add a passkey", trailing: "") { close(); model.addPasskey() }
                        .accessibilityIdentifier("menu-add-passkey")
                }
                Text("Your contacts, close friends and private profile are end-to-end encrypted.")
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
                    .padding(.top, 10)
                // Nude image blurring follows the system setting (SensitiveContentAnalysis); no
                // switch of our own. Apple only: the web has no on-device equivalent.
                Text(SensitiveContentPolicy.note)
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("sensitive-content-note")
                #if os(iOS)
                SpotlightSettingView()
                #endif
                CallRelaySettingView()
                // Silent rejects can be undone here (docs/specs/invite-links.md).
                RejectedRequestsView()
                // Blocked people (chat info → Block, requests, reports): Unblock never reconnects.
                BlockedPeopleView()
                // Your profile link: copy and reset (docs/specs/profile-links.md).
                ProfileLinkSettingsView()
                // Message requests and People discovery (docs/specs/message-requests.md).
                MessageRequestSettingsView()
                // Read receipts default (docs/specs/chat-receipts.md).
                ReadReceiptSettingsView()
            }
        case .security:
            // Devices, password and passkeys, recovery key, alerts, app lock
            // (docs/specs/account-security.md; Features/Security).
            SecuritySettingsView()
        case .notifications:
            ReminderSettingsView()
            SpeechModelSettingsView()
            EmailNotificationSettingsView()
        case .connected:
            // Cross-posting public posts through the account's Buffer (docs/specs/crossposting.md).
            BufferSettingsView()
        case .appearance:
            ChoiceRow(title: "Appearance", options: DemoSettings.Appearance.allCases.map { ($0, $0.label) },
                      selection: bound.settings.appearance, identifier: "appearance")
            ChoiceRow(title: "Color palette", options: PaletteInfo.all.map { ($0.id, $0.name) },
                      selection: bound.settings.palette, identifier: "palette")
            HStack(spacing: 10) {
                ForEach(PaletteInfo.all) { palette in
                    Button { model.settings.palette = palette.id } label: {
                        Circle().fill(palette.swatch)
                            .frame(width: 23, height: 23)
                            .padding(4)
                            .background(Circle().fill(theme.surface))
                            .overlay(Circle().strokeBorder(theme.ink, lineWidth: model.settings.palette == palette.id ? 1 : 0))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Use \(palette.name) palette")
                    .accessibilityHint(palette.description)
                }
            }
            ChoiceRow(title: "People card style",
                      options: [(DemoSettings.CardStyle.background, "Background with portrait"),
                                (DemoSettings.CardStyle.portrait, "Full portrait · reveal background")],
                      selection: bound.settings.profileCards, identifier: "card-style")
        case .data:
            VStack(spacing: 0) {
                MenuRow(title: "Export my data", trailing: "") {
                    close(); model.guest.privacySheet = .export(auto: false)
                }
                .accessibilityIdentifier("menu-export-data")
                MenuRow(title: "Add a contact", trailing: "+") { goToAddContact() }
                    .accessibilityIdentifier("menu-add-contact")
                if !model.guest.isLive {
                    MenuRow(title: "Import contacts", trailing: "") {
                        goToAddContact { AddContactLaunch.shared.importSignal = true }
                    }
                    MenuRow(title: "Contact data recovery", trailing: "") {
                        goToAddContact { AddContactLaunch.shared.recoverContacts = true }
                    }
                }
            }
        case .storage:
            // Auto-download and the media kept on this device (docs/specs/media-sync.md).
            StorageSettingsView()
        case .backups:
            // Chat history backups, restores and new devices (docs/specs/chat-history.md).
            ChatHistorySettingsView()
        case .legal:
            VStack(spacing: 0) {
                ForEach(LegalDoc.allCases) { doc in
                    MenuRow(title: doc.title, trailing: "") { close(); model.guest.legalDoc = doc }
                        .accessibilityIdentifier("menu-legal-\(doc.rawValue)")
                }
            }
        case .removal:
            // DSA Art. 16 removal requests, also public on the web at /removal-request.
            Text(RemovalRequestCopy.publicNote())
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            RemovalRequestFormView()
        case .about:
            Text("SocialHub: meet friends in person and stay connected. No ads, no bots, privacy first.")
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
            ChoiceRow(title: "Sample population", options: model.fixtures.populationOptions.map { ($0, "\($0) people") },
                      selection: bound.settings.nearbyPeople, identifier: "population")
            VStack(spacing: 0) {
                MenuRow(title: "Search this section", trailing: "⌕") {
                    close(); model.overlay = .filter
                }
                if !model.guest.isLive {
                    MenuRow(title: "Reset demo data", trailing: "", accent: true) {
                        close(); model.resetDemo()
                    }
                }
            }
            if !model.guest.isLive {
                Text("Demo posts and media stay on this device.")
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
            }
            // Voz attribution (Desert Ant Labs licence §10) and the NVIDIA Parakeet CC BY 4.0 credit.
            TranscriptionCreditsView()
        case .delete:
            EmptyView()
        }
    }
}

extension DemoSettings.Appearance {
    var label: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .system: "System"
        }
    }
}

/// Label above a wrap of choice chips (replaces the web <select>).
struct ChoiceRow<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value
    var identifier: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.lexend(12)).foregroundStyle(theme.ink)
            FlowLayout(spacing: 6) {
                ForEach(options.indices, id: \.self) { index in
                    let value = options[index].0
                    let label = options[index].1
                    let chosen = value == selection
                    Button { selection = value } label: {
                        Text(label)
                            .font(.lexend(14.4, chosen ? .semibold : .regular))
                            .foregroundStyle(chosen ? theme.inverse : theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Capsule().fill(chosen ? theme.accent : theme.surfaceSoft))
                            .overlay(Capsule().strokeBorder(theme.line, lineWidth: chosen ? 0 : 1))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .accessibilityIdentifier("\(identifier)-\(index)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct MenuRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let trailing: String
    var accent = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.lexend(13.3))
                Spacer()
                Text(trailing).font(.lexend(13.3)).foregroundStyle(theme.accent)
            }
            .foregroundStyle(accent ? theme.accent : theme.ink)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
    }
}

/// Wrapping row layout for chips and tags.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var alignTrailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = alignTrailing ? bounds.maxX - row.width : bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let last = rows.count - 1
            rows[last].width += rows[last].indices.isEmpty ? size.width : size.width + spacing
            rows[last].height = max(rows[last].height, size.height)
            rows[last].indices.append(index)
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
