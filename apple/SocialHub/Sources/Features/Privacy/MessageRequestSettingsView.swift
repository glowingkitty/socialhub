// Settings → Privacy and security → "Message requests and People" (docs/specs/message-requests.md):
// - "Allow message requests from people you haven’t met" (on by default). Off: your Message
//   button is hidden for them and the server refuses their requests.
// - "Hide me from People discovery" (off by default): your public profile stays reachable by
//   link but isn't listed in People.
// - Declined message requests, with Undo. Declining is silent: they still see "Request sent".
// Accounts only in live mode (the fixture demo plays an account and keeps these on this device).
//
// Web counterparts: frontend/src/lib/components/MessageRequestSettings.tsx,
// MessageRequestSettings.css, frontend/src/lib/components/AppShell.tsx (where it is mounted)
import SwiftUI
import SocialHubKit

struct MessageRequestSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var settings: DiscoverySettings?
    @State private var rows: [MessageRequest]?
    @State private var status = ""

    var body: some View {
        if model.messageRequestsAvailable {
            VStack(alignment: .leading, spacing: 8) {
                Text(MessageRequestCopy.settingsTitle)
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                SettingsCheckbox(title: MessageRequestCopy.allowSetting, on: settings?.messageRequests ?? true,
                                 disabled: settings == nil, identifier: "allow-message-requests") { on in
                    Task { await change(messageRequests: on) }
                }
                note(MessageRequestCopy.allowHelp)
                SettingsCheckbox(title: MessageRequestCopy.hideSetting, on: settings.map { !$0.listed } ?? false,
                                 disabled: settings == nil, identifier: "hide-from-people") { hide in
                    Task { await change(listed: !hide) }
                }
                note(MessageRequestCopy.hideHelp)
                Text(MessageRequestCopy.declinedList)
                    .font(.lexend(14.4, .semibold))
                    .foregroundStyle(theme.ink)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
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
                    Text(status)
                        .font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("message-request-settings-status")
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("message-request-settings")
            .task {
                do {
                    settings = try await model.discoverySettings()
                } catch {
                    status = CoreErrors.message(error, fallback: L10n.Requests.settingsLoadFailed)
                }
            }
            .task(id: model.messageRequestCards.count + (model.state.dismissedMessageRequests?.count ?? 0)) { await load() }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.lexend(12.8))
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
