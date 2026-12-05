// Settings for connection requests (docs/specs/invite-links.md):
// - Privacy and security → Rejected requests: rejecting is silent (to them the request still
//   looks pending); each row has the photo, the name and Undo, which puts it back in People.
// - Privacy and security → Blocked people: everyone you blocked, with Unblock (never reconnects).
// - Notifications and reminders → Email notifications → New connection requests and New message
//   requests (docs/specs/message-requests.md): emailed only while no SocialHub app is installed
//   on your devices; the email never names the person.
// Accounts only in live mode (the fixture demo plays an account).
//
// Web counterparts: frontend/src/lib/components/ConnectionSettings.tsx, ConnectionSettings.css,
// frontend/src/lib/components/AppShell.tsx (where the sections are mounted)
import SwiftUI
import SocialHubKit

/// Shown for live accounts and in the fixture demo (web `invites.available()`).
private extension AppModel {
    var connectionSettingsAvailable: Bool { guest.live?.isSignedIn ?? true }
}

struct RejectedRequestsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var rows: [PendingRequest]?
    @State private var status = ""

    var body: some View {
        if model.connectionSettingsAvailable {
            VStack(alignment: .leading, spacing: 8) {
                Text("Rejected requests")
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(RequestCopy.rejectedNote)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("rejected-requests-note")
                if let rows {
                    if rows.isEmpty {
                        Text("No rejected requests.")
                            .font(.lexend(12.8))
                            .foregroundStyle(theme.muted)
                            .accessibilityIdentifier("rejected-requests-empty")
                    } else {
                        VStack(spacing: 8) {
                            ForEach(rows) { row($0) }
                        }
                    }
                } else {
                    Text("Loading…").font(.lexend(12.8)).foregroundStyle(theme.muted)
                }
                if !status.isEmpty {
                    Text(status)
                        .font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("rejected-requests-status")
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rejected-requests")
            .task(id: model.guest.requests.count + model.state.dismissedMeetingRequests.count) { await load() }
        }
    }

    private func row(_ request: PendingRequest) -> some View {
        HStack(spacing: 10) {
            Group {
                if let image = PlatformImage.image(request.photo) {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    PersonPhotoFill(id: request.personId, name: request.name, avatar: request.avatar)
                }
            }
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
                Text("Undo")
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.ink)
                    .padding(.vertical, 6).padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(theme.page))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(RequestCopy.undoLabel(request.name))
            .accessibilityIdentifier("rejected-undo-\(request.id)")
        }
    }

    private func load() async {
        do {
            rows = try await model.rejectedRequests()
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t load rejected requests.")
        }
    }

    private func undo(_ request: PendingRequest) async {
        status = ""
        do {
            try await model.restoreRequest(request)
            rows?.removeAll { $0.id == request.id }
            status = RequestCopy.restored(request.name)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t undo that. Try again.")
        }
    }
}

/// Privacy and security → Blocked people (owner, 5 Dec 2026): everyone you blocked (from a chat's
/// info page, a message request or after a report), with Unblock. Unblocking never reconnects
/// (a new "We've met" is needed). Logic: AppModel+Blocks.swift.
struct BlockedPeopleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var status = ""
    @State private var busy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(BlockedPeopleCopy.title)
                .font(.lexend(15.2, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(BlockedPeopleCopy.note)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("blocked-people-note")
            if model.blockedPeople.isEmpty {
                Text(BlockedPeopleCopy.empty)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("blocked-people-empty")
            } else {
                VStack(spacing: 8) {
                    ForEach(model.blockedPeople, id: \.self) { row($0) }
                }
            }
            if !status.isEmpty {
                Text(status)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("blocked-people-status")
            }
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blocked-people")
    }

    private func row(_ id: String) -> some View {
        let person = model.person(id)
        let name = person?.name ?? "Someone"
        return HStack(spacing: 10) {
            PersonPhotoFill(id: id, name: name, avatar: person?.avatar ?? "")
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .accessibilityHidden(true)
            Text(name)
                .font(.lexend(14.4, .semibold))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await unblock(id, name: name) } } label: {
                Text("Unblock")
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.ink)
                    .padding(.vertical, 6).padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(theme.page))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .disabled(busy != nil)
            .accessibilityLabel(BlockedPeopleCopy.unblockLabel(name))
            .accessibilityIdentifier("blocked-unblock-\(id)")
        }
    }

    private func unblock(_ id: String, name: String) async {
        status = ""
        busy = id
        defer { busy = nil }
        do {
            try await model.unblockPerson(id)
            status = BlockedPeopleCopy.unblocked(name)
            AccessibilityNotification.Announcement(status).post()
        } catch {
            status = CoreErrors.message(error, fallback: ChatInfoLogic.unblockFailed)
        }
    }
}

struct EmailNotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var settings: EmailSettings?
    @State private var status = ""

    var body: some View {
        if model.connectionSettingsAvailable {
            VStack(alignment: .leading, spacing: 8) {
                Text("Email notifications")
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                SettingsCheckbox(title: "New connection requests", on: settings?.connectionRequests ?? true,
                                 disabled: settings == nil, identifier: "email-connection-requests") { on in
                    Task { await toggle(on) }
                }
                SettingsCheckbox(title: MessageRequestCopy.emailSetting, on: settings?.messageRequests ?? true,
                                 disabled: settings == nil, identifier: "email-message-requests") { on in
                    Task { await toggle(on, message: true) }
                }
                Text((settings ?? EmailSettings(connectionRequests: true, nativeApp: !model.guest.isLive)).note)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("email-settings-note")
                if !status.isEmpty {
                    Text(status)
                        .font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("email-settings-status")
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("email-settings")
            .task {
                do {
                    settings = try await model.emailSettings()
                } catch {
                    status = CoreErrors.message(error, fallback: "Couldn’t load your email settings.")
                }
            }
        }
    }

    private func toggle(_ on: Bool, message: Bool = false) async {
        status = ""
        do {
            settings = message ? try await model.setEmailSettings(messageRequests: on)
                : try await model.setEmailSettings(connectionRequests: on)
            status = "Saved."
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t save the email setting.")
        }
    }
}

/// A settings checkbox row (web `.toggle-row` with a checkbox): the box, the label, 44pt tall.
struct SettingsCheckbox: View {
    @Environment(\.theme) private var theme
    let title: String
    let on: Bool
    var disabled = false
    let identifier: String
    let change: (Bool) -> Void

    var body: some View {
        Button { change(!on) } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(on ? theme.accent : theme.page)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                    .overlay {
                        if on { StrokeGlyph(path: "M5 12.5l4.5 4.5L19 7.5", size: 16, lineWidth: 3).foregroundStyle(theme.inverse) }
                    }
                    .frame(width: 20, height: 20)
                Text(title).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(disabled)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
        .accessibilityIdentifier(identifier)
    }
}
