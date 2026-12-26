// Settings → Privacy, refined: who can reach you, what others see, and who you blocked or declined. Rows
// are in `RefinedPrivacyRows.swift`. The system's own switches (Spotlight, widgets, the Phone app's
// Recents) exist only here, not on the web.
//
// Web counterparts: frontend/src/lib/components/refined-settings/RefinedSettings.tsx (`privacy`),
// ConnectionSettings.tsx (RejectedRequests, BlockedPeople), MessageRequestSettings.tsx (DeclinedMessageRequests)
import SwiftUI
import SocialHubKit

struct RefinedPrivacyPage: View {
    @Environment(AppModel.self) private var model
    let openProfile: () -> Void
    let openDiagnostics: () -> Void
    let openSecurity: () -> Void

    private var signedIn: Bool { model.guest.live?.isSignedIn == true }

    var body: some View {
        LockdownSettingView()
        reach
        seen
        RefinedSettingsBlock(title: L10n.Settings.refinedMore, more: [
            RefinedSettingsMore(label: L10n.Settings.psBlockNudes, text: L10n.Chats.strangerPhotoNote),
            // Received nudes are blurred by the system's own setting; Apple only.
            RefinedSettingsMore(label: L10n.Settings.psBlockNudes, text: SensitiveContentPolicy.note, identifier: "sensitive-content-note"),
        ], identifier: "privacy-calls") {
            RefinedStrangerPhotoSetting()
        }
        RefinedSettingsBlock(title: L10n.Settings.psThisDevice, more: deviceMore, identifier: "privacy-device") {
            RefinedSpotlightSettingView()
            RefinedWidgetPreviewSettingView()
            #if os(iOS)
            RefinedCallRecentsSettingView()
            #endif
        }
        RefinedSettingsBlock(title: L10n.Settings.psBlocked, identifier: "privacy-blocked") {
            RefinedRejectedRequests()
            RefinedDeclinedMessageRequests()
        }
        RefinedSettingsBlock(title: L10n.Settings.psAccount, identifier: "privacy-account") {
            if signedIn {
                RefinedSettingsRow(.key, L10n.Settings.psPasskeys, identifier: "privacy-passkeys", action: openSecurity)
            }
            RefinedSettingsRow(.pulse, L10n.Settings.diagnostics, identifier: "settings-diagnostics", action: openDiagnostics)
        }
        RefinedSettingsNote(L10n.Settings.encryptedNote)
    }

    private var reach: some View {
        var more = [
            RefinedSettingsMore(label: L10n.Settings.psMessageRequests, text: L10n.Requests.mrAllowNote),
            RefinedSettingsMore(label: L10n.Settings.psHideFromPeople, text: L10n.Requests.mrHideNote),
            RefinedSettingsMore(label: L10n.Profile.linkSettingsTitle, text: L10n.Profile.linkSettingsNote),
        ]
        if signedIn { more.append(RefinedSettingsMore(label: L10n.Settings.psFindMe, text: L10n.Privacy.contactDiscoveryNote)) }
        return RefinedSettingsBlock(title: L10n.Settings.psReach, more: more, identifier: "privacy-reach") {
            RefinedMessageRequestSettingsView()
            RefinedSettingsSheetRow(.call, L10n.Settings.refinedCalls, value: L10n.Settings.refinedCallsMet, identifier: "calls-row") { _ in
                VStack(alignment: .leading, spacing: 14) {
                    RefinedSettingsNote(L10n.Settings.refinedCallsNote)
                    RefinedSettingsNote(L10n.Calls.relayNote)
                    RefinedCard { RefinedCallRelaySettingView() }
                }
            }
            RefinedBlockedPeople()
            RefinedProfileLinkSettingsView()
            if signedIn { RefinedContactDiscoverySettingsView() }
        }
    }

    private var seen: some View {
        RefinedSettingsBlock(title: L10n.Settings.psSeen, more: [
            RefinedSettingsMore(label: L10n.Settings.psReadReceipts, text: L10n.Privacy.readReceiptsHelp),
            RefinedSettingsMore(label: L10n.Settings.psLastActive, text: L10n.Privacy.lastSeenHelp),
            RefinedSettingsMore(label: L10n.Settings.psCheckins, text: L10n.Settings.checkinsEnabledHint),
        ], identifier: "privacy-seen") {
            RefinedLastSeenSettingsView()
            RefinedReadReceiptSettingsView()
            RefinedSettingsRow(.here, L10n.Settings.refinedShownIn, value: shownIn, identifier: "shown-in", action: openProfile)
                .task(id: signedIn) { await loadPublicProfile() }
            if signedIn || !model.guest.isLive { RefinedCheckinSettingsView() }
            RefinedPublicAudioSettingView()
        }
    }

    /// Your public city, "None" without one; never the city only people you've met see. Empty while an
    /// account's public profile isn't known yet (or couldn't be loaded). Changed on your profile.
    private var shownIn: String? {
        let city: String?
        if signedIn {
            guard let profile = model.ownPublicProfile else { return nil }
            city = profile.city
        } else if model.guest.isLive || model.guest.active {
            city = nil // guests have no public profile
        } else {
            city = OwnPublicProfile(model.demoOwnProfile.publicFields).city
        }
        guard let city, !city.isEmpty else { return L10n.Settings.psNone }
        return city
    }

    /// Settings can be the first screen that needs it (People and About me load it too).
    private func loadPublicProfile() async {
        guard signedIn, model.ownPublicProfile == nil, let live = model.guest.live,
              let loaded = try? await live.publicProfile() else { return }
        guard !Task.isCancelled, signedIn, model.ownPublicProfile == nil else { return }
        model.ownPublicProfile = loaded
    }

    /// What the system's switches do, or that app lock pauses them.
    private var deviceMore: [RefinedSettingsMore] {
        var items = [
            RefinedSettingsMore(label: L10n.Settings.spotlightTitle, text: RefinedSpotlightSettingView.summary(model), identifier: "spotlight-search-summary"),
            RefinedSettingsMore(label: L10n.Widgets.settingTitle, text: RefinedWidgetPreviewSettingView.summary(model), identifier: "widget-previews-summary"),
        ]
        #if os(iOS)
        items.append(RefinedSettingsMore(label: RefinedCallRecentsSettingView.label, text: L10n.Calls.recentsNote, identifier: "calls-in-recents-note"))
        #endif
        return items
    }
}

// MARK: Lists behind a row

private extension AppModel {
    /// Shown for accounts and in the demo (web `invites.available()`).
    var hasConnectionSettings: Bool { guest.live?.isSignedIn ?? true }
}

/// "3" or "None"; nothing while the list is still loading.
private func countText(_ count: Int?) -> String? {
    count.map { $0 == 0 ? L10n.Settings.psNone : String($0) }
}

/// A person in one of the lists, with the one thing that can be done.
private struct RefinedSettingsPerson<Photo: View>: View {
    @Environment(\.theme) private var theme
    let name: String
    let button: String
    let buttonName: String
    let identifier: String
    let action: () -> Void
    @ViewBuilder let photo: () -> Photo

    var body: some View {
        HStack(spacing: 14) {
            photo().frame(width: 40, height: 40).clipShape(Circle()).accessibilityHidden(true)
            Text(name).font(RefinedText.bodyMedium).foregroundStyle(theme.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            RefinedSmallButton(title: button, name: buttonName, identifier: identifier, action: action)
        }
        .frame(minHeight: 60)
    }
}

/// The note, the people, and the line that says what happened.
private struct RefinedSettingsPeople<Rows: View>: View {
    let note: String
    let empty: String
    let count: Int?
    let status: String
    let identifier: String
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RefinedSettingsNote(note, identifier: "\(identifier)-note")
            if let count {
                if count == 0 {
                    RefinedSettingsNote(empty, identifier: "\(identifier)-empty")
                } else {
                    VStack(spacing: 4) { rows() }
                }
            } else {
                RefinedSettingsNote(L10n.Common.loading)
            }
            RefinedSettingsStatus(text: status, identifier: "\(identifier)-status")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

struct RefinedRejectedRequests: View {
    @Environment(AppModel.self) private var model
    @State private var requests: [PendingRequest]?
    @State private var status = ""

    var body: some View {
        if model.hasConnectionSettings {
            RefinedSettingsSheetRow(.declined, L10n.Settings.psDeclinedConnections, value: countText(requests?.count),
                                    heading: L10n.Requests.rejectedTitle, identifier: "rejected-requests-row") { [status] _ in
                RefinedSettingsPeople(note: RequestCopy.rejectedNote, empty: L10n.Requests.rejectedEmpty, count: requests?.count,
                                      status: status, identifier: "rejected-requests") {
                    ForEach(requests ?? []) { request in
                        RefinedSettingsPerson(name: request.name, button: L10n.Requests.undo, buttonName: RequestCopy.undoLabel(request.name),
                                              identifier: "rejected-undo-\(request.id)") {
                            Task { await undo(request) }
                        } photo: {
                            if let image = PlatformImage.image(request.photo) {
                                image.resizable().aspectRatio(contentMode: .fill)
                            } else {
                                PersonPhotoFill(id: request.personId, name: request.name, avatar: request.avatar)
                            }
                        }
                    }
                }
            }
            .task(id: model.guest.requests.count + model.state.dismissedMeetingRequests.count) { await load() }
        }
    }

    private func load() async {
        do { requests = try await model.rejectedRequests() }
        catch { status = CoreErrors.message(error, fallback: L10n.Requests.rejectedLoadFailed) }
    }

    private func undo(_ request: PendingRequest) async {
        status = ""
        do {
            try await model.restoreRequest(request)
            requests?.removeAll { $0.id == request.id }
            status = RequestCopy.restored(request.name)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Requests.undoFailed)
        }
    }
}

struct RefinedDeclinedMessageRequests: View {
    @Environment(AppModel.self) private var model
    @State private var requests: [MessageRequest]?
    @State private var status = ""

    var body: some View {
        if model.messageRequestsAvailable {
            RefinedSettingsSheetRow(.declined, MessageRequestCopy.declinedList, value: countText(requests?.count),
                                    identifier: "declined-message-requests-row") { [status] _ in
                RefinedSettingsPeople(note: MessageRequestCopy.declinedNote, empty: MessageRequestCopy.noDeclined, count: requests?.count,
                                      status: status, identifier: "declined-message-requests") {
                    ForEach(requests ?? []) { request in
                        RefinedSettingsPerson(name: request.name, button: L10n.Requests.undo, buttonName: MessageRequestCopy.undoLabel(request.name),
                                              identifier: "declined-undo-\(request.id)") {
                            Task { await undo(request) }
                        } photo: {
                            PersonPhotoFill(id: request.personId, name: request.name, avatar: request.avatar)
                        }
                    }
                }
            }
            .task(id: model.messageRequestCards.count + (model.state.dismissedMessageRequests?.count ?? 0)) { await load() }
        }
    }

    private func load() async {
        do { requests = try await model.declinedMessageRequests() }
        catch { status = CoreErrors.message(error, fallback: L10n.Requests.declinedLoadFailed) }
    }

    private func undo(_ request: MessageRequest) async {
        status = ""
        do {
            try await model.restoreMessageRequest(request)
            requests?.removeAll { $0.id == request.id }
            status = MessageRequestCopy.restored(request.name)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Requests.undoFailed)
        }
    }
}

struct RefinedBlockedPeople: View {
    @Environment(AppModel.self) private var model
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        RefinedSettingsSheetRow(.block, BlockedPeopleCopy.title, value: countText(model.blockedPeople.count), identifier: "blocked-people-row") { [status, busy] _ in
            RefinedSettingsPeople(note: BlockedPeopleCopy.note, empty: BlockedPeopleCopy.empty, count: model.blockedPeople.count,
                                  status: status, identifier: "blocked-people") {
                ForEach(model.blockedPeople, id: \.self) { id in
                    let person = model.person(id)
                    let name = person?.name ?? L10n.Requests.someoneUnknown
                    RefinedSettingsPerson(name: name, button: L10n.Requests.unblock, buttonName: BlockedPeopleCopy.unblockLabel(name),
                                          identifier: "blocked-unblock-\(id)") {
                        Task { await unblock(id, name: name) }
                    } photo: {
                        PersonPhotoFill(id: id, name: name, avatar: person?.avatar ?? "")
                    }
                    .disabled(busy)
                }
            }
        }
    }

    private func unblock(_ id: String, name: String) async {
        status = ""
        busy = true
        defer { busy = false }
        do {
            try await model.unblockPerson(id)
            status = BlockedPeopleCopy.unblocked(name)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = CoreErrors.message(error, fallback: ChatInfoLogic.unblockFailed)
        }
    }
}
