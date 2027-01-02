// The settings of the refined design: the own profile on top, then You, Your safety, This app and Help,
// each with its own icon colour. It fills the screen; on a wide one the list stays on the left and the
// open page sits in a rounded pane beside it. Pages without a row in the menu are the last rows of the
// page they belong to (`RefinedSettingsMenu.parent`). Today's menu is `Shell/DemoMenu.swift`.
//
// Web counterparts: frontend/src/lib/components/RefinedSettingsMenu.tsx, RefinedSettingsMenu.css,
// frontend/src/lib/settings-values.tsx
import SwiftUI
import SocialHubKit

struct RefinedSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @AccessibilityFocusState private var backFocused: Bool
    @State private var diagnosticsOpen = false
    @State private var values = RefinedSettingsValues()
    let close: () -> Void

    /// The open page lives in the model, so it survives the rebuild after a language change.
    private var group: SettingsGroup? { model.settingsGroup }
    /// Plan, with the new plans on: whoever pays for nothing sees Guest against Plus over the whole window.
    /// Unknown until `PlansView` has loaded it, so whoever pays never sees it first.
    private var showsPlansOverview: Bool {
        GuestPlus.isOn() && group == .plan && PlanStore.shared.status?.plan == "free"
    }
    private var signedIn: Bool { model.guest.live?.isSignedIn == true }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= AppShell.wideBreakpoint
            HStack(spacing: 0) {
                if group == nil || wide {
                    list
                        .frame(maxWidth: group == nil ? .infinity : AppShell.listColumn)
                }
                if let group {
                    page(group, inPane: wide)
                        .id(pageID(group))
                        .transition(reduced ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .offset(x: 12)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(showsPlansOverview)
        .overlay {
            if showsPlansOverview {
                PlansOverviewView(price: PlanStore.shared.plusPrices, busy: PlanStore.shared.busy != nil, onBack: back, onGuest: close,
                                  onPlus: PlanStore.shared.startSignup)
                .transition(.opacity)
            }
        }
        .background(theme.page.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Settings.title)
        .accessibilityIdentifier("demo-menu")
        .accessibilityAddTraits(.isModal)
        #if os(macOS)
        .onExitCommand { if group != nil { back() } else { close() } }
        #endif
        .onAppear { takeModerationRequest(); takeSecurityRequest() }
        .onChange(of: model.moderationStatusPending) { _, _ in takeModerationRequest() }
        .onChange(of: model.securitySettingsPending) { _, _ in takeSecurityRequest() }
        // Again whenever a page opens or closes: a backup or a deletion there changes the values.
        .task(id: group) { await values.load(model) }
    }

    // MARK: Moving around

    /// A tapped security alert: Settings → Security.
    private func takeSecurityRequest() {
        guard model.securitySettingsPending else { return }
        model.securitySettingsPending = false
        model.settingsGroup = .security
        model.settingsModeration = false
    }

    /// A hidden comment's notice: Account and profile → Moderation status.
    private func takeModerationRequest() {
        guard model.moderationStatusPending else { return }
        model.moderationStatusPending = false
        model.settingsGroup = .account
        model.settingsModeration = true
    }

    private func show(_ next: SettingsGroup?) {
        animate(reduced, Motion.page(reduced:)) {
            model.settingsGroup = next
            model.settingsModeration = false
            model.settingsAccountPage = nil
            diagnosticsOpen = false
        }
        backFocused = next != nil
    }

    /// From a subpage to its page, from a page inside another one to that, else to the menu.
    private func back() {
        guard let group else { return }
        if model.settingsModeration || diagnosticsOpen || model.settingsAccountPage != nil {
            show(group)
        } else {
            show(RefinedSettingsMenu.parent(of: group))
        }
    }

    private func open(_ item: SettingsGroup) {
        show(item)
    }

    private func open(_ page: AccountPage) {
        animate(reduced, Motion.page(reduced:)) { model.settingsAccountPage = page }
        backFocused = true
    }

    private func openProfile() {
        close()
        model.guest.require(.profile) { animate(reduced, Motion.page(reduced:)) { model.openOwnProfile() } }
    }

    private func pageID(_ group: SettingsGroup) -> String {
        "\(group.rawValue)-\(model.settingsModeration)-\(diagnosticsOpen)-\(model.settingsAccountPage?.rawValue ?? "")"
    }

    // MARK: The menu

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    title(L10n.Settings.title).padding(.horizontal, 4)
                    RefinedRoundButton(icon: .x, label: L10n.Settings.closeSettings, size: 48, identifier: "settings-close", action: close)
                }
                RefinedProfileCard(plan: values.plan, handle: signedIn ? handle : "", action: openProfile)
                ForEach(RefinedSettingsMenu.Section.allCases) { section in
                    let items = section.groups.filter(visible)
                    if !items.isEmpty {
                        RefinedSettingsSection(title: section.title) { rows(items) }
                            .refinedHue(section.hue)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 32)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.lexend(28, .semibold, relativeTo: .title)).foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var handle: String {
        model.guest.username.isEmpty ? "" : "@\(model.guest.username)"
    }

    /// AI where this device can write summaries; plans for accounts and the demo.
    private func visible(_ item: SettingsGroup) -> Bool {
        (item != .ai || OnDeviceSummary.available) && (item != .plan || !model.guest.isLive || signedIn)
    }

    private func rows(_ items: [SettingsGroup]) -> some View {
        RefinedCard { ForEach(items) { row($0) } }
    }

    @ViewBuilder private func row(_ item: SettingsGroup) -> some View {
        let icon = RefinedSettingsMenu.icon(item)
        if item == .connected, !values.networks.isEmpty {
            RefinedNetworksRow(icon: icon, title: item.refinedTitle, networks: values.networks,
                               identifier: "settings-group-\(item.rawValue)") { open(item) }
        } else {
            RefinedLinkRow(icon: icon, title: item.refinedTitle, value: value(item), menu: true,
                           identifier: "settings-group-\(item.rawValue)") { open(item) }
        }
    }

    /// What is chosen now, where it helps. Unknown or still loading shows nothing.
    private func value(_ item: SettingsGroup) -> String? {
        switch item {
        case .plan: values.plan
        case .notifications: values.notifications.map { $0 ? L10n.Common.on : L10n.Common.off }
        case .appearance: model.settings.appearance.label
        case .storage: values.storage
        case .backups: values.backup
        default: nil
        }
    }

    // MARK: A page

    private func page(_ group: SettingsGroup, inPane: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: inPane ? 32 : 0, style: .continuous)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    RefinedRoundButton(icon: .chevronLeft, label: backLabel(group), size: 48, iconSize: 24,
                                       identifier: model.settingsModeration ? "moderation-back" : "settings-back", action: back)
                        .accessibilityFocused($backFocused)
                    title(pageTitle(group))
                }
                VStack(alignment: .leading, spacing: 22) {
                    content(group)
                    let inside = RefinedSettingsMenu.rows(group)
                    if !inside.isEmpty, !model.settingsModeration { rows(inside) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(pageTitle(group))
                .accessibilityIdentifier(contentID(group))
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 32)
            .frame(maxWidth: inPane ? 600 : 560)
            .frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .refinedHue(RefinedSettingsMenu.section(of: group).hue)
        .background(inPane ? theme.surface.opacity(0.5) : .clear)
        .clipShape(shape)
        .padding(.vertical, inPane ? 16 : 0)
        .padding(.trailing, inPane ? 16 : 0)
    }

    private func contentID(_ group: SettingsGroup) -> String {
        if model.settingsModeration { return "settings-subpage-moderation" }
        if let page = model.settingsAccountPage { return "account-page-\(page.rawValue)" }
        return "settings-page-\(group.rawValue)"
    }

    private func pageTitle(_ group: SettingsGroup) -> String {
        if model.settingsModeration { return L10n.Settings.moderationStatus }
        if let page = model.settingsAccountPage { return page.title }
        return diagnosticsOpen ? L10n.Settings.diagnostics : group.refinedTitle
    }

    private func backLabel(_ group: SettingsGroup) -> String {
        if model.settingsModeration { return L10n.Settings.backToAccount }
        if diagnosticsOpen || model.settingsAccountPage != nil { return L10n.A11y.backTo(label: group.refinedTitle) }
        if let parent = RefinedSettingsMenu.parent(of: group) { return L10n.A11y.backTo(label: parent.refinedTitle) }
        return L10n.Settings.backToSettings
    }

    @ViewBuilder private func content(_ group: SettingsGroup) -> some View {
        switch group {
        case .account:
            if model.settingsModeration {
                ModerationStatusView(onNavigate: close)
            } else if let page = model.settingsAccountPage {
                RefinedAccountSubpage(page: page, close: close, open: open)
            } else {
                RefinedAccountPage(close: close, openProfile: openProfile, open: open) {
                    animate(reduced, Motion.page(reduced:)) { model.settingsModeration = true }
                }
            }
        case .privacy:
            if diagnosticsOpen {
                RefinedDiagnosticSettingsView()
            } else {
                RefinedPrivacyPage(openProfile: openProfile, openDiagnostics: {
                    animate(reduced, Motion.page(reduced:)) { diagnosticsOpen = true }
                }, openSecurity: { show(.security) })
            }
        case .plan: PlansView()
        case .connected: RefinedBufferSettingsView()
        case .security: RefinedSecuritySettingsView()
        case .notifications: RefinedNotificationsPage()
        case .appearance: RefinedAppearancePage()
        case .ai: RefinedSummaryModelSettingsView()
        case .storage: RefinedStorageSettingsView()
        case .backups: RefinedChatHistorySettingsView()
        case .reportProblem: RefinedProblemReportView()
        case .legal: RefinedLegalPage(close: close)
        case .data: RefinedDataPage(close: close)
        case .removal:
            RefinedRemovalRequestFormView()
            RefinedSettingsNote(RemovalRequestCopy.publicNote())
        case .about: RefinedAboutPage(close: close)
        // A page of Account (`AccountPage.delete`), never a group of its own here.
        case .delete: EmptyView()
        }
    }
}

// MARK: Names and colours

extension SettingsGroup {
    /// The page's name in the refined design (`label` is today's).
    var refinedTitle: String {
        switch self {
        case .account: L10n.Settings.refinedAccount
        case .plan: L10n.Settings.refinedPlan
        case .connected: L10n.Settings.refinedCrossPosting
        case .privacy: L10n.Settings.refinedPrivacy
        case .security: L10n.Settings.groupSecurity
        case .notifications: L10n.Settings.refinedNotifications
        case .appearance: L10n.Settings.groupAppearance
        case .ai: L10n.Settings.groupAi
        case .storage: L10n.Settings.refinedStorage
        case .backups: L10n.Settings.backups
        case .reportProblem: L10n.Settings.reportProblem
        case .legal: L10n.Settings.groupLegal
        case .data: L10n.Settings.psContacts
        case .removal: L10n.Settings.refinedRemoval
        case .about: L10n.Settings.groupAbout
        case .delete: L10n.Settings.groupDelete
        }
    }
}

extension RefinedSettingsMenu.Section {
    var title: String {
        switch self {
        case .you: L10n.Settings.refinedYou
        case .safety: L10n.Settings.refinedSafety
        case .app: L10n.Settings.refinedApp
        case .help: L10n.Settings.refinedHelp
        }
    }

    var hue: RefinedHue {
        switch self {
        case .you: .you
        case .safety: .safety
        case .app: .app
        case .help: .help
        }
    }
}

// MARK: Values beside the rows

/// Plan, networks, space used and last backup. Nothing until known; a value is never guessed.
@MainActor @Observable
final class RefinedSettingsValues {
    private(set) var networks: [String] = []
    private(set) var storage: String?
    private(set) var backup: String?
    private(set) var notifications: Bool?

    var plan: String? { PlanStore.shared.status.map { BillingCopy.planName($0.plan) } }

    func load(_ model: AppModel) async {
        let files = model.storedMediaFiles()
        let used = await Task.detached(priority: .userInitiated) { MediaSyncLogic.usage(files).total }.value
        storage = used > 0 ? MediaSyncLogic.format(used) : nil
        showNetworks(model.buffer)

        if let switches = try? await model.notificationSwitches() {
            let any = NotificationSwitches.Key.allCases.contains { switches[$0] }
            notifications = any && ChatReminders.shared.permission != .denied
        }
        if let status = try? await model.history?.status() {
            backup = [status.cloud?.at, status.localAt].compactMap { $0 }.max().map { RefinedSettingsMenu.backupDay($0) }
        }
        if model.buffer == nil, let live = model.bufferSession, let loaded = try? await live.bufferConnection() {
            model.buffer = loaded
            showNetworks(loaded)
        }
        if !model.guest.isLive || model.guest.live?.isSignedIn == true { await PlanStore.shared.refreshQuietly() }
    }

    private func showNetworks(_ buffer: BufferConnection?) {
        var found: [String] = []
        if let buffer, buffer.connected {
            for channel in buffer.choosable where !found.contains(channel.service) { found.append(channel.service) }
        }
        networks = found
    }
}

/// The cross-posting row: the first three networks as small signs instead of a text.
private struct RefinedNetworksRow: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let title: String
    let networks: [String]
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RefinedRowLabel(icon: icon, title: title, minHeight: 60) {
                HStack(spacing: 6) {
                    ForEach(networks.prefix(3), id: \.self) { service in
                        RefinedNetworkIcon(service: service, size: 13)
                            .frame(width: 26, height: 26)
                            .background(theme.accentSoft, in: Circle())
                    }
                }
                .foregroundStyle(theme.accent)
                RefinedIcon(.chevronRight, size: 20).foregroundStyle(theme.muted)
            }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(L10nFormat.list(networks.map(Crosspost.serviceName)))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier(identifier)
    }
}

/// The own profile: picture, name, username and plan. Opens the profile.
private struct RefinedProfileCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let plan: String?
    let handle: String
    let action: () -> Void

    var body: some View {
        let me = model.ownPerson
        Button(action: action) {
            HStack(spacing: 16) {
                picture
                VStack(alignment: .leading, spacing: 0) {
                    Text(me.name).font(.lexend(22, .semibold, relativeTo: .title2)).foregroundStyle(theme.ink)
                    if !handle.isEmpty { Text(handle).font(RefinedText.value).foregroundStyle(theme.muted) }
                    if let plan {
                        HStack(spacing: 6) {
                            RefinedIcon(.creditCard, size: 15)
                            Text(L10n.Settings.refinedPlanLine(plan: plan)).font(RefinedText.smallStrong)
                        }
                        .foregroundStyle(theme.accent)
                        .padding(.top, 6)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                RefinedIcon(.chevronRight, size: 22).foregroundStyle(theme.muted)
            }
            .padding(16)
            .frame(minHeight: 107)
            .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([L10n.Settings.refinedOpenProfile, me.name].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue([handle, plan.map { L10n.Settings.refinedPlanLine(plan: $0) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier("settings-me")
    }

    /// As in the top bar: a photo, else this identity's generated picture, else the person sign.
    @ViewBuilder private var picture: some View {
        if let me = model.person("me"), !me.avatar.isEmpty {
            PersonPhoto(person: me, size: 72)
        } else if model.guest.live?.ownAvatar == .generated {
            GeneratedAvatarView(personId: "me", size: 72)
        } else {
            PersonGlyphCircle(size: 72)
        }
    }
}
