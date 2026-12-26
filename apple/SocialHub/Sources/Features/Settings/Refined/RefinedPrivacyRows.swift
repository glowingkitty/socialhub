// Settings → Privacy, refined: one row per setting. What others can do, what they see, and the switches
// that only an Apple device has. The page is `RefinedPrivacyPage`; today's views stay beside their
// features and are used while the refined design is off. Both do the same with the same data.
//
// Web counterparts: frontend/src/lib/components/refined-settings/ MessageRequestSettings.tsx,
// ProfileLinkSettings.tsx, ContactDiscoverySettings.tsx, LastSeenSettings.tsx, ReadReceiptSettings.tsx,
// PublicAudioSetting.tsx, CheckinSettings.tsx, ChatPhotoProtection.tsx, CallRelaySetting.tsx
import Intents
import SwiftUI
import SocialHubKit

struct RefinedMessageRequestSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings: DiscoverySettings?
    @State private var status = ""

    var body: some View {
        if model.messageRequestsAvailable {
            RefinedSettingsSheetRow(.mail, L10n.Settings.psMessageRequests,
                                    value: settings.map { $0.messageRequests ? L10n.Common.on : L10n.Common.off },
                                    identifier: "message-requests-row") { [status] _ in
                VStack(alignment: .leading, spacing: 8) {
                    RefinedCard {
                        RefinedSettingsSwitch(.chat, L10n.Settings.psMessageRequests, detail: L10n.Settings.psMessageRequestsDetail,
                                              isOn: settings?.messageRequests ?? true, disabled: settings == nil,
                                              identifier: "allow-message-requests") { on in
                            Task { await change(messageRequests: on) }
                        }
                        RefinedSettingsSwitch(.eyeOff, L10n.Settings.psHideFromPeople, detail: L10n.Settings.psHideFromPeopleDetail,
                                              isOn: settings.map { !$0.listed } ?? false, disabled: settings == nil,
                                              identifier: "hide-from-people") { hide in
                            Task { await change(listed: !hide) }
                        }
                    }
                    RefinedSettingsStatus(text: status, identifier: "message-request-settings-status")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("message-request-settings")
            }
            .task {
                do {
                    settings = try await model.discoverySettings()
                } catch {
                    status = CoreErrors.message(error, fallback: L10n.Requests.settingsLoadFailed)
                }
            }
        }
    }

    private func change(listed: Bool? = nil, messageRequests: Bool? = nil) async {
        status = ""
        let before = settings
        if let listed { settings?.listed = listed }
        if let messageRequests { settings?.messageRequests = messageRequests }
        do {
            settings = try await model.setDiscoverySettings(listed: listed, messageRequests: messageRequests)
            status = L10n.Requests.saved
        } catch {
            settings = before
            status = CoreErrors.message(error, fallback: L10n.Requests.settingSaveFailed)
        }
    }

}

struct RefinedProfileLinkSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    @State private var busy = false
    @State private var status = ""

    var body: some View {
        if model.profileLinksAvailable {
            VStack(spacing: 0) {
                RefinedSettingsRow(.link, L10n.Settings.psCopyLink, detail: L10n.Settings.psCopyLinkDetail, arrow: false,
                            identifier: "profile-link-copy") { Task { await copy() } }
                RefinedSettingsRow(.declined, L10n.Settings.psResetLink, detail: L10n.Settings.psResetLinkDetail,
                            identifier: "profile-link-reset") { confirming = true }
                RefinedSettingsStatus(text: status, identifier: "profile-link-settings-status")
            }
            .disabled(busy)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-link-settings")
            .refinedSheet(isPresented: $confirming) {
                RefinedSheet(title: ProfileLinks.Settings.resetTitle, identifier: "profile-link-reset-sheet", close: { confirming = false }) {
                    VStack(alignment: .leading, spacing: 12) {
                        RefinedSettingsNote(ProfileLinks.Settings.resetBody)
                        RefinedSmallButton(title: ProfileLinks.Settings.reset, kind: .danger, identifier: "profile-link-reset-confirm") {
                            confirming = false
                            Task { await reset() }
                        }
                    }
                }
            }
        }
    }

    private func copy() async {
        status = ""
        do {
            let url = try await model.ownProfileLink()
            Pasteboard.copy(url)
            Haptics.success()
            status = ProfileLinks.Settings.copied
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Profile.profileLinkCopyFailed)
        }
        AccessibilityNotification.Announcement(status).post()
    }

    private func reset() async {
        busy = true
        status = ""
        defer { busy = false }
        do {
            _ = try await model.ownProfileLink(reset: true)
            Haptics.success()
            status = ProfileLinks.Settings.resetDone
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Profile.resetFailed)
        }
        AccessibilityNotification.Announcement(status).post()
    }
}

struct RefinedContactDiscoverySettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var enabled: Bool?
    @State private var saving = false
    @State private var loadFailed = false
    @State private var saveFailed = false

    var body: some View {
        VStack(spacing: 0) {
            if loadFailed {
                RefinedSettingsStatus(text: L10n.Privacy.loadSettingFailed, identifier: "contact-discovery-error")
            } else {
                RefinedSettingsSwitch(.findMe, L10n.Settings.psFindMe, isOn: enabled ?? false, disabled: enabled == nil || saving,
                                      identifier: "contact-discovery-consent") { next in
                    guard let session = model.guest.live, !saving else { return }
                    saving = true
                    saveFailed = false
                    enabled = next
                    Task {
                        defer { saving = false }
                        do { try await session.setContactDiscovery(next) }
                        catch {
                            enabled = !next
                            saveFailed = true
                        }
                    }
                }
                RefinedSettingsStatus(text: saveFailed ? L10n.Privacy.saveSettingFailed : "", identifier: "contact-discovery-error")
            }
        }
        .task {
            guard let session = model.guest.live else { return }
            do { enabled = try await session.contactDiscoveryPreference() }
            catch { if !Task.isCancelled { loadFailed = true } }
        }
    }
}

struct RefinedLastSeenSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var on: Bool?
    @State private var status = ""

    var body: some View {
        VStack(spacing: 0) {
            RefinedSettingsSwitch(.clock, L10n.Settings.psLastActive, detail: L10n.Settings.psLastActiveDetail,
                              isOn: shown ?? false, disabled: shown == nil, identifier: "last-seen-setting") { next in
                Task { await change(next) }
            }
            RefinedSettingsStatus(text: status, identifier: "last-seen-status")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("last-seen-settings")
        .task(id: model.guest.isLive) {
            guard let live = model.guest.live else { return }
            do { on = try await live.lastSeenSetting() } catch {
                status = CoreErrors.message(error, fallback: L10n.Privacy.loadSettingFailed)
            }
        }
    }

    /// Live: the loaded switch (nil while loading); demo: the device's choice.
    private var shown: Bool? { model.guest.isLive ? on : model.demoLastSeenEnabled }

    private func change(_ next: Bool) async {
        status = ""
        guard let live = model.guest.live else {
            model.demoLastSeenEnabled = next
            status = L10n.Privacy.saved
            return
        }
        let before = on
        on = next
        do {
            try await live.setLastSeen(next)
            status = L10n.Privacy.saved
        } catch {
            on = before
            status = CoreErrors.message(error, fallback: L10n.Privacy.saveSettingFailed)
        }
    }
}

struct RefinedReadReceiptSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var on: Bool?
    @State private var status = ""

    var body: some View {
        if model.guest.isLive {
            VStack(spacing: 0) {
                RefinedSettingsSwitch(.seen, L10n.Settings.psReadReceipts, detail: L10n.Settings.psReadReceiptsDetail,
                                  isOn: on ?? false, disabled: on == nil, identifier: "read-receipts-default") { next in
                    Task { await change(next) }
                }
                RefinedSettingsStatus(text: status, identifier: "read-receipts-status")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("read-receipt-settings")
            .task {
                do { on = try await model.guest.live?.readReceiptDefault() } catch {
                    status = CoreErrors.message(error, fallback: L10n.Privacy.loadSettingFailed)
                }
            }
        }
    }

    private func change(_ next: Bool) async {
        let before = on
        on = next
        status = ""
        do {
            try await model.guest.live?.setReadReceipts(scope: "default", chatId: nil, on: next)
            status = L10n.Privacy.saved
        } catch {
            on = before
            status = CoreErrors.message(error, fallback: L10n.Privacy.saveSettingFailed)
        }
    }
}

struct RefinedPublicAudioSettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var choice: PublicAudioChoice?
    @State private var status = ""

    private var session: LiveSession? {
        guard let live = model.guest.live, live.phase == .signedIn else { return nil }
        return live
    }

    private var value: String {
        switch choice {
        case .audio: L10n.Settings.psPublicAudioAudio
        case .transcript: L10n.Settings.psPublicAudioTranscript
        default: L10n.Settings.psPublicAudioAsk
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            RefinedSettingsSheetRow(.mic, L10n.Settings.psPublicAudio, value: value,
                             heading: L10n.Privacy.publicAudioTitle, identifier: "public-audio-setting") { close in
                VStack(alignment: .leading, spacing: 12) {
                    Text(choice == .audio ? L10n.Privacy.publicAudioChoseAudio
                         : choice == .transcript ? L10n.Privacy.publicAudioChoseTranscript : L10n.Privacy.publicAudioUnset)
                        .font(RefinedText.value)
                        .foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("public-audio-setting-state")
                    if choice != nil {
                        // Like the web: the sheet closes, the row and its status line show the result.
                        RefinedSmallButton(title: L10n.Privacy.publicAudioAskAgain, identifier: "public-audio-ask-again") {
                            close()
                            Task { await reset() }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            RefinedSettingsStatus(text: status, identifier: "public-audio-setting-status")
        }
        .task {
            choice = PublicAudioChoice.local(account: session?.status?.accountId)
            choice = await PublicAudioChoice.load(session: session)
        }
    }

    private func reset() async {
        choice = nil
        await PublicAudioChoice.save(nil, session: session)
        status = L10n.Privacy.saved
    }
}

struct RefinedCheckinSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var loaded = false

    var body: some View {
        let settings = model.checkins.settings
        RefinedSettingsSheetRow(.here, L10n.Settings.psCheckins, value: value(settings),
                         heading: L10n.Settings.checkinsTitle, identifier: "checkins-row") { _ in
            sheet()
        }
        .task(id: model.guest.isLive) {
            await model.loadCheckins()
            loaded = true
        }
    }

    /// Off, or the default audience in short (web CheckinSettings `value`).
    private func value(_ settings: Checkins.Settings) -> String {
        guard settings.enabled else { return L10n.Settings.psCheckinsOff }
        return settings.audience == .met ? L10n.Settings.psAudienceMetShort : label(settings.audience)
    }

    @ViewBuilder
    private func sheet() -> some View {
        let settings = model.checkins.settings
        let saved = model.catalogSpaces.filter { $0.saved && !model.isFiller(space: $0) }
        VStack(alignment: .leading, spacing: 14) {
            RefinedCard {
                RefinedSettingsSwitch(.here, L10n.Settings.checkinsEnabled, detail: L10n.Settings.psCheckinsDetail,
                                  isOn: settings.enabled, disabled: !loaded, identifier: "checkins-enabled") { next in
                    change(["enabled": .bool(next)]) { $0.enabled = next }
                }
            }
            caption(L10n.Settings.checkinsAudience)
            RefinedSettingsChoices(label: L10n.Settings.checkinsAudience,
                               options: Checkins.Audience.allCases.map { RefinedChoice($0, glyph($0), label($0)) },
                               selection: settings.audience, disabled: !settings.enabled,
                               identifier: "checkins-audience") { option in
                var keys: [String: JSONValue] = ["audience": .string(option.rawValue)]
                if option == .nobody { keys["notify"] = .bool(false) }
                change(keys) { settings in
                    settings.audience = option
                    if option == .nobody { settings.notify = false }
                }
            }
            RefinedCard {
                RefinedSettingsSwitch(.bell, L10n.Settings.checkinsNotify, detail: L10n.Checkins.alsoNotifyHint, isOn: settings.notify,
                                  disabled: !settings.enabled || settings.audience == .nobody, identifier: "checkins-notify") { next in
                    change(["notify": .bool(next)]) { $0.notify = next }
                }
                RefinedSettingsSwitch(.here, L10n.Settings.checkinsNearby, detail: L10n.Settings.psNearbyDetail, isOn: settings.nearby,
                                  disabled: !settings.enabled, identifier: "checkins-nearby") { next in
                    change(["nearby": .bool(next)]) { $0.nearby = next }
                    #if os(iOS)
                    if next { CheckinRegions.shared.requestAccess() }
                    #endif
                }
            }
            if saved.isEmpty {
                RefinedSettingsNote(L10n.Settings.checkinsNoSpaces)
            } else {
                caption(L10n.Settings.psMutedSpaces)
                RefinedCard {
                    ForEach(saved) { space in
                        let muted = settings.muted.contains(space.id)
                        RefinedSettingsSwitch(.eyeOff, space.title, detail: L10n.Settings.checkinsMuted, isOn: muted,
                                          disabled: !settings.enabled, identifier: "checkins-muted-\(space.id)") { next in
                            let list = next ? settings.muted + [space.id] : settings.muted.filter { $0 != space.id }
                            change(["muted": .array(list.map { .string($0) })]) { $0.muted = list }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("checkin-settings")
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(RefinedText.caption).foregroundStyle(theme.muted)
            .padding(.leading, 4).padding(.bottom, -6)
            .accessibilityAddTraits(.isHeader)
    }

    private func glyph(_ option: Checkins.Audience) -> SettingsGlyph {
        switch option {
        case .nobody: .lock
        case .met: .group
        case .close: .heart
        }
    }

    private func change(_ keys: [String: JSONValue], _ apply: @escaping (inout Checkins.Settings) -> Void) {
        Task { await model.setCheckinSettings(keys, apply: apply) }
    }

    private func label(_ option: Checkins.Audience) -> String {
        switch option {
        case .nobody: L10n.Checkins.audienceNobody
        case .met: L10n.Checkins.audienceMet
        case .close: L10n.Checkins.audienceClose
        }
    }
}

/// Settings → Privacy → Calls and photos → "Block nudes from strangers" (on by default, checked on
/// this device); the explanation is under the section's "Learn more" (chats.strangerPhotoNote).
struct RefinedStrangerPhotoSetting: View {
    @AppStorage("blockStrangerNudes") private var enabled = true

    var body: some View {
        RefinedSettingsSwitch(.photo, L10n.Settings.psBlockNudes, detail: L10n.Settings.psBlockNudesDetail, isOn: enabled,
                          identifier: "block-stranger-nudes") { next in
            enabled = next
        }
    }
}

/// Settings → Privacy → Calls and photos → Always relay calls (web `CallRelaySetting`); the
/// explanation (calls.relayNote) is under the section's "Learn more".
struct RefinedCallRelaySettingView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let on = model.calls?.alwaysRelay ?? model.alwaysRelayCalls
        RefinedSettingsSwitch(.shield, L10n.Settings.psRelay, detail: L10n.Settings.psRelayDetail, isOn: on,
                          identifier: "call-always-relay") { next in
            model.setAlwaysRelayCalls(next)
        }
    }
}

#if os(iOS)
/// Settings → Privacy → This device (iPhone and iPad only, CallKit): "Show calls in iPhone Recents",
/// off by default like Signal; that iOS syncs Recents to iCloud is under "Learn more"
/// (L10n.Calls.recentsNote, CallKitController).
struct RefinedCallRecentsSettingView: View {
    @Environment(AppModel.self) private var model
    @MainActor static var label: String {
        UIDevice.current.userInterfaceIdiom == .pad ? L10n.Calls.recentsToggleIpad : L10n.Calls.recentsToggleIphone
    }
    var body: some View {
        RefinedSettingsSwitch(.call, Self.label, isOn: model.callsInRecents, identifier: "calls-in-recents") { next in
            model.setCallsInRecents(next)
        }
    }
}
#endif

/// Privacy → This device → "Show SocialHub in Spotlight" (on by default; iPhone, iPad and Mac;
/// native only). One switch row; what the index holds is under the section's "Learn more"
/// (`summary`).
struct RefinedSpotlightSettingView: View {
    @Environment(AppModel.self) private var model

    /// The explanation, or that app lock pauses it.
    @MainActor static func summary(_ model: AppModel) -> String {
        model.appLock.settings.enabled ? L10n.Settings.spotlightPaused : L10n.Settings.spotlightSummary
    }

    var body: some View {
        RefinedSettingsSwitch(.findMe, L10n.Settings.spotlightTitle, isOn: model.spotlightEnabled,
                          identifier: "spotlight-search-setting") { _ in
            model.spotlightEnabled.toggle()
            #if os(iOS)
            if model.spotlightEnabled, !AppLockController.testing,
               INPreferences.siriAuthorizationStatus() == .notDetermined {
                INPreferences.requestSiriAuthorization { _ in }
            }
            #endif
        }
    }
}

/// Settings → Privacy → This device: "Show message previews in widgets" (off by default; iPhone,
/// iPad and Mac; native only). One switch row; what widgets show is under "Learn more" (`summary`).
struct RefinedWidgetPreviewSettingView: View {
    @Environment(AppModel.self) private var model

    @MainActor static func summary(_ model: AppModel) -> String {
        model.appLock.settings.enabled ? L10n.Widgets.settingPaused : L10n.Widgets.settingSummary
    }

    var body: some View {
        RefinedSettingsSwitch(.chat, L10n.Widgets.settingTitle, isOn: model.widgetPreviews,
                          identifier: "widget-previews-setting") { next in
            model.widgetPreviews = next
        }
    }
}
