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
    /// The open page. It lives in the model so it survives the rebuild after a language change
    /// (LanguageRoot), like the web menu, which re-renders in place; closing the menu clears it.
    private var group: SettingsGroup? {
        get { model.settingsGroup }
        nonmutating set { model.settingsGroup = newValue }
    }
    /// Account and profile → Moderation status is open (leaving the group and coming back
    /// starts at the group page, web `SettingsSubpage`).
    private var moderation: Bool {
        get { model.settingsModeration }
        nonmutating set { model.settingsModeration = newValue }
    }
    @AccessibilityFocusState private var backFocused: Bool
    /// The page's own height: the menu hugs it and scrolls only when it doesn't fit.
    @State private var contentHeight: CGFloat?
    @State private var diagnosticsOpen = false
    let close: () -> Void

    var body: some View {
        let bound = Bindable(model)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.ultraThinMaterial)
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
            .accessibilityLabel(L10n.Settings.title)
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
            diagnosticsOpen = false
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
                            Text(L10n.Settings.title).font(.lexend(13.6, .semibold))
                        }
                        .foregroundStyle(theme.ink)
                        .padding(.leading, 10).padding(.trailing, 14)
                        .frame(minHeight: 40)
                        .background(Capsule().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Settings.backToSettings)
                    .accessibilityIdentifier("settings-back")
                    .accessibilityFocused($backFocused)
                    Spacer()
                    closeButton
                }
                HStack(spacing: 10) {
                    StrokeGlyph(path: group.iconPath, size: 22, lineWidth: 1.7).foregroundStyle(theme.accent)
                    Text(group.title).font(.lexend(16.8, .bold))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 14) { page(group, bound) }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(group.title)
                    .accessibilityIdentifier("settings-page-\(group.rawValue)")
            } else {
                HStack(alignment: .center) {
                    Text(L10n.Settings.title).font(.lexend(16.8, .bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    closeButton
                }
                VStack(spacing: 0) {
                    // Plan: accounts and the demo; live guests have no plan (web: no `billing`).
                    ForEach(SettingsGroup.allCases.filter { ($0 != .ai || OnDeviceSummary.available) && ($0 != .plan || !model.guest.isLive || signedIn) }) { item in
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
        .accessibilityLabel(L10n.Settings.closeSettings)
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
                Text(item.title).font(.lexend(14.4))
                Spacer()
                if !item.actsAtOnce { Text("›").font(.lexend(19)).foregroundStyle(theme.muted) }
            }
            .foregroundStyle(danger ? Color.hex(0xB3261E) : theme.ink)
            .frame(minHeight: 48)
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(theme.line).frame(height: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(item.title)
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
        case .reportProblem:
            ProblemReportView()
        case .plan:
            PlansView()
        case .account where moderation:
            VStack(alignment: .leading, spacing: 14) {
                Button { animate(reduced, Motion.page(reduced:)) { moderation = false } } label: {
                    Text(L10n.Settings.backToAccount).font(.lexend(13.3)).foregroundStyle(theme.ink)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("moderation-back")
                Text(L10n.Settings.moderationStatus).font(.lexend(16, .bold)).accessibilityAddTraits(.isHeader)
                ModerationStatusView(onNavigate: close)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Settings.moderationStatus)
            .accessibilityIdentifier("settings-subpage-moderation")
        case .account:
            VStack(spacing: 0) {
                if model.guest.isLive && !signedIn {
                    MenuRow(title: L10n.Settings.logIn, trailing: "") {
                        close(); model.guest.signupTab = "Log in"; model.guest.signupOpen = true // i18n-ignore: tab id
                    }
                    .accessibilityIdentifier("menu-log-in")
                }
                MenuRow(title: L10n.Settings.editProfile, trailing: "") {
                    close()
                    model.guest.require(.profile) { animate(reduced, Motion.page(reduced:)) { model.openOwnProfile() } }
                }
                .accessibilityIdentifier("menu-edit-profile")
                // The username lives here; the profile is edited in place (owner request, 5 Dec 2026).
                if signedIn, !model.guest.username.isEmpty {
                    usernameNote(OwnAbout.settingsUsername(model.guest.username))
                        .font(.lexend(14))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4).padding(.bottom, 8)
                        .accessibilityIdentifier("settings-username")
                }
                if signedIn {
                    MenuRow(title: L10n.Settings.linkDevice, trailing: "") { close(); model.deviceApprovalCode = "" }
                        .accessibilityIdentifier("menu-link-device")
                    // An unprotected account is asked to protect itself first ("Before you sign out").
                    MenuRow(title: L10n.Settings.logOut, trailing: "", accent: true) { close(); model.requestSignOut() }
                        .accessibilityIdentifier("menu-sign-out")
                }
                // Strikes are private: only here, never on posts, the profile or the composer.
                // Accounts and the fixture demo (which keeps its strikes on this device); not guests.
                if signedIn || !model.guest.isLive {
                    MenuRow(title: L10n.Settings.moderationStatus, trailing: "") {
                        animate(reduced, Motion.page(reduced:)) { moderation = true }
                    }
                    .accessibilityIdentifier("menu-moderation-status")
                }
            }
        case .privacy where diagnosticsOpen:
            MenuRow(title: L10n.Settings.groupPrivacy, trailing: "") { diagnosticsOpen = false }
            Text(L10n.Settings.diagnostics).font(.lexend(16, .bold)).accessibilityAddTraits(.isHeader)
            DiagnosticSettingsView()
        case .privacy:
            VStack(alignment: .leading, spacing: 0) {
                MenuRow(title: L10n.Settings.diagnostics, trailing: "›") { diagnosticsOpen = true }
                    .accessibilityIdentifier("settings-diagnostics")
                if signedIn {
                    MenuRow(title: L10n.Settings.addPasskey, trailing: "") { close(); model.addPasskey() }
                        .accessibilityIdentifier("menu-add-passkey")
                }
                Text(L10n.Settings.encryptedNote)
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
                    .padding(.top, 10)
                // Nude image blurring follows the system setting (SensitiveContentAnalysis); no
                // switch of our own. Apple only: the web has no on-device equivalent.
                StrangerPhotoSetting()
                Text(SensitiveContentPolicy.note)
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                    .accessibilityIdentifier("sensitive-content-note")
                // Contacts and more in system search, with Message and Call (iPhone, iPad and Mac).
                SpotlightSettingView()
                // Widgets: names and pictures only unless message previews are turned on.
                WidgetPreviewSettingView()
                CallRelaySettingView()
                #if os(iOS)
                // iPhone and iPad: calls in the Phone app's Recents (CallKit), off by default.
                CallRecentsSettingView()
                #endif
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
                // Rough last seen for people met in person, right after Read receipts (docs/specs/last-seen.md).
                LastSeenSettingsView()
                // Check-ins: on/off, default audience, notifications, nearby (docs/specs/check-ins.md).
                if signedIn || !model.guest.isLive { CheckinSettingsView() }
                // The one-time public audio decision (docs/specs/posting.md "Audio clips").
                PublicAudioSettingView()
                if signedIn { ContactDiscoverySettingsView() }
            }
        case .security:
            // Devices, password and passkeys, recovery key, alerts, app lock
            // (docs/specs/account-security.md; Features/Security).
            SecuritySettingsView()
        case .notifications:
            ReminderSettingsView()
            CatchUpSettingsView()
            BirthdayReminderSettingView()
            CalendarSyncSettingView()
            EmailNotificationSettingsView()
        case .connected:
            // Cross-posting public posts through the account's Buffer (docs/specs/crossposting.md).
            BufferSettingsView()
        case .appearance:
            LanguageSettingView()
            MapsAppSettingView()
            ChoiceRow(title: L10n.Settings.appearance, options: DemoSettings.Appearance.allCases.map { ($0, $0.label) },
                      selection: bound.settings.appearance, identifier: "appearance")
            ChoiceRow(title: L10n.Settings.colorPalette, options: PaletteInfo.all.map { ($0.id, $0.name) },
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
                    .accessibilityLabel(L10n.Settings.usePalette(name: palette.name))
                    .accessibilityHint(palette.description)
                }
            }
            ChoiceRow(title: L10n.Settings.peopleCardStyle,
                      options: [(DemoSettings.CardStyle.background, L10n.Settings.cardBackgroundPortrait),
                                (DemoSettings.CardStyle.portrait, L10n.Settings.cardFullPortrait)],
                      selection: bound.settings.profileCards, identifier: "card-style")
        case .data:
            VStack(spacing: 0) {
                MenuRow(title: L10n.Settings.exportMyData, trailing: "") {
                    close(); model.guest.privacySheet = .export(auto: false)
                }
                .accessibilityIdentifier("menu-export-data")
                MenuRow(title: L10n.Settings.addContact, trailing: "+") { goToAddContact() }
                    .accessibilityIdentifier("menu-add-contact")
                if !model.guest.isLive {
                    MenuRow(title: L10n.Settings.contactRecovery, trailing: "") {
                        goToAddContact { AddContactLaunch.shared.recoverContacts = true }
                    }
                }
            }
        case .ai:
            SummaryModelSettingsView()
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
            Text(L10n.Settings.aboutText)
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
            Link(destination: SourceCode.url(revision: Bundle.main.object(forInfoDictionaryKey: "SocialHubSourceRevision") as? String)) {
                HStack {
                    Text(L10n.Settings.sourceCode).font(.lexend(13.3))
                    Spacer()
                    Text("↗").font(.lexend(13.3)).foregroundStyle(theme.accent)
                }
                .foregroundStyle(theme.ink)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("source-code-link")
            if !model.guest.isLive {
                ChoiceRow(title: L10n.Settings.samplePopulation, options: model.fixtures.populationOptions.map { ($0, L10n.Settings.populationCount(count: $0)) },
                          selection: bound.settings.nearbyPeople, identifier: "population")
            }
            VStack(spacing: 0) {
                MenuRow(title: L10n.Shell.searchThisSection, trailing: "⌕") {
                    close(); model.overlay = .filter
                }
                if !model.guest.isLive {
                    MenuRow(title: L10n.Settings.resetDemo, trailing: "", accent: true) {
                        close(); model.resetDemo()
                    }
                }
            }
            if !model.guest.isLive {
                Text(L10n.Settings.resetNote)
                    .font(.lexend(10.4)).foregroundStyle(theme.muted)
            }
            // Voz attribution (Desert Ant Labs licence §10) and the NVIDIA Parakeet CC BY 4.0 credit.
            TranscriptionCreditsView()
        case .delete:
            EmptyView()
        }
    }
}

extension DemoMenu {
    /// "Username @name · everyone can find you by it; it can’t be changed." (web `data-settings-username`).
    fileprivate func usernameNote(_ handle: String) -> Text {
        L10n.segments(L10n.Settings.usernameNote(handle: handle)).reduce(Text(verbatim: "")) { text, segment in
            switch segment.tag {
            case "b"?: text + Text(verbatim: segment.text).fontWeight(.semibold).foregroundStyle(theme.ink)
            case "small"?: text + Text(verbatim: segment.text).font(.lexend(12)).foregroundStyle(theme.muted)
            default: text + Text(verbatim: segment.text).foregroundStyle(theme.muted)
            }
        }
    }
}

extension SettingsGroup {
    /// The group's name in the UI language (web AppShell `groups` labels).
    var title: String {
        switch self {
        case .reportProblem: L10n.Settings.reportProblem
        case .account: L10n.Settings.groupAccount
        case .privacy: L10n.Settings.groupPrivacy
        case .security: L10n.Settings.groupSecurity
        case .notifications: L10n.Settings.groupNotifications
        case .connected: L10n.Settings.groupConnected
        case .plan: L10n.Billing.groupBilling
        case .appearance: L10n.Settings.groupAppearance
        case .data: L10n.Settings.groupData
        case .ai: L10n.Settings.groupAi
        case .storage: L10n.Settings.groupStorage
        case .backups: L10n.Settings.backups
        case .legal: L10n.Settings.groupLegal
        case .removal: L10n.Settings.groupRemoval
        case .about: L10n.Settings.groupAbout
        case .delete: L10n.Settings.groupDelete
        }
    }
}

extension DemoSettings.Appearance {
    var label: String {
        switch self {
        case .light: L10n.Settings.appearanceLight
        case .dark: L10n.Settings.appearanceDark
        case .system: L10n.Settings.appearanceSystem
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
    /// An asset image per option, shown before its label (Default maps app).
    var icons: [Value: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.lexend(12)).foregroundStyle(theme.ink)
            FlowLayout(spacing: 6) {
                ForEach(options.indices, id: \.self) { index in
                    let value = options[index].0
                    let label = options[index].1
                    let chosen = value == selection
                    Button { selection = value } label: {
                        HStack(spacing: 6) {
                            if let icon = icons[value] {
                                Image(icon).resizable().scaledToFit().frame(width: 16, height: 16).accessibilityHidden(true)
                            }
                            Text(label)
                        }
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
    var alignCenter = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = alignCenter ? bounds.midX - row.width / 2 : alignTrailing ? bounds.maxX - row.width : bounds.minX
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
