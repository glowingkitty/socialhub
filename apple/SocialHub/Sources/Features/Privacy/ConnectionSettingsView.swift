// Settings for connection requests (docs/specs/invite-links.md):
// - Privacy and security → Rejected requests: rejecting is silent (to them the request still
//   looks pending); each row has the photo, the name and Undo, which puts it back in People.
// - Notifications and reminders → Email notifications → New connection requests: emailed only
//   while no SocialHub app is installed on your devices; the email never names the person.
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

struct EmailNotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var settings: EmailSettings?
    @State private var status = ""

    var body: some View {
        if model.connectionSettingsAvailable {
            let on = settings?.connectionRequests ?? true
            VStack(alignment: .leading, spacing: 8) {
                Text("Email notifications")
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Button { Task { await toggle(!on) } } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(on ? theme.accent : theme.page)
                            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                            .overlay {
                                if on { StrokeGlyph(path: "M5 12.5l4.5 4.5L19 7.5", size: 16, lineWidth: 3).foregroundStyle(theme.inverse) }
                            }
                            .frame(width: 20, height: 20)
                        Text("New connection requests").font(.lexend(14.4)).foregroundStyle(theme.ink)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .disabled(settings == nil)
                .accessibilityLabel("New connection requests")
                .accessibilityValue(on ? "On" : "Off")
                .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
                .accessibilityIdentifier("email-connection-requests")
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

    private func toggle(_ on: Bool) async {
        status = ""
        do {
            settings = try await model.setEmailSettings(connectionRequests: on)
            status = "Saved."
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t save the email setting.")
        }
    }
}
