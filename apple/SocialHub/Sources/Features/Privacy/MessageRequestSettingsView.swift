// Settings → Privacy (owner, 23 Dec 2026: one row per setting): "Who can reach you" holds the
// message request and People switches; "Blocked and declined" holds Declined message requests,
// a row with the count that opens the list with Undo in the bottom sheet
// (docs/specs/message-requests.md). Explanations sit behind the section's "Learn more".
//
// Web counterpart: frontend/src/lib/components/MessageRequestSettings.tsx
// (MessageRequestSettings, DeclinedMessageRequests), AppShell.tsx (sections)
// Accounts only in live mode (the fixture demo plays an account and keeps these on this device).
import SwiftUI
import SocialHubKit

struct MessageRequestSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings: DiscoverySettings?
    @State private var status = ""

    var body: some View {
        if model.messageRequestsAvailable {
            VStack(spacing: 0) {
                SettingsSwitchRow(.chat, L10n.Settings.psMessageRequests, detail: L10n.Settings.psMessageRequestsDetail,
                                  isOn: settings?.messageRequests ?? true, disabled: settings == nil,
                                  identifier: "allow-message-requests") { on in
                    Task { await change(messageRequests: on) }
                }
                SettingsHairline()
                SettingsSwitchRow(.eyeOff, L10n.Settings.psHideFromPeople, detail: L10n.Settings.psHideFromPeopleDetail,
                                  isOn: settings.map { !$0.listed } ?? false, disabled: settings == nil,
                                  identifier: "hide-from-people") { hide in
                    Task { await change(listed: !hide) }
                }
                SettingsRowStatus(text: status, identifier: "message-request-settings-status")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("message-request-settings")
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

/// Privacy → Blocked and declined → Declined message requests: the count, and the list with Undo
/// in the bottom sheet (web `DeclinedMessageRequests`).
struct DeclinedMessageRequestsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var rows: [MessageRequest]?
    @State private var status = ""

    var body: some View {
        if model.messageRequestsAvailable {
            SettingsSheetRow(icon: .declined, label: MessageRequestCopy.declinedList,
                             value: rows.map { $0.isEmpty ? L10n.Settings.psNone : String($0.count) } ?? "",
                             identifier: "declined-message-requests-row") { _ in
                VStack(alignment: .leading, spacing: 10) {
                    note(MessageRequestCopy.declinedNote)
                    if let rows {
                        if rows.isEmpty {
                            note(MessageRequestCopy.noDeclined)
                                .accessibilityIdentifier("declined-message-requests-empty")
                        } else {
                            VStack(spacing: 8) {
                                ForEach(rows) { row($0) }
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("declined-message-requests")
                        }
                    } else {
                        note(L10n.Common.loading)
                    }
                    if !status.isEmpty {
                        note(status).accessibilityIdentifier("declined-message-requests-status")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .task(id: model.messageRequestCards.count + (model.state.dismissedMessageRequests?.count ?? 0)) { await load() }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.lexend(14.4))
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ request: MessageRequest) -> some View {
        HStack(spacing: 10) {
            PersonPhotoFill(id: request.personId, name: request.name, avatar: request.avatar)
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .accessibilityHidden(true)
            Text(request.name)
                .font(.lexend(14.4, .semibold))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await undo(request) } } label: {
                Text(L10n.Requests.undo)
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.ink)
                    .padding(.vertical, 6).padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(theme.page))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(MessageRequestCopy.undoLabel(request.name))
            .accessibilityIdentifier("declined-undo-\(request.id)")
        }
    }

    private func load() async {
        do {
            rows = try await model.declinedMessageRequests()
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Requests.declinedLoadFailed)
        }
    }

    private func undo(_ request: MessageRequest) async {
        status = ""
        do {
            try await model.restoreMessageRequest(request)
            rows?.removeAll { $0.id == request.id }
            status = MessageRequestCopy.restored(request.name)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Requests.undoFailed)
        }
    }
}
