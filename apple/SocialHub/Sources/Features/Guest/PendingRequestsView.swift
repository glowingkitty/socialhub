// One slim summary row above the People grid ("3 people want to connect" with up to three
// stacked avatars and a chevron, at most 56pt high) and the "Connection requests" sheet with
// Decline and Accept per row and a status line. The grid never moves further down than the row.
//
// Web counterparts: frontend/src/lib/components/PendingRequests.tsx, PendingRequests.css
import SwiftUI
import SocialHubKit

struct PendingRequestsRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    var body: some View {
        let requests = model.guest.requests
        if !requests.isEmpty {
            Button {
                Haptics.tap()
                animate(reduced, Motion.small(reduced:)) { model.guest.requestsOpen = true }
            } label: {
                HStack(spacing: 10) {
                    HStack(spacing: -10) {
                        ForEach(requests.prefix(3)) { request in
                            RequestAvatar(request: request, size: 30)
                        }
                    }
                    Text(PendingRequest.summary(requests))
                        .font(.lexend(14.4, .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    Text("›").font(.lexend(20.8)).foregroundStyle(theme.muted)
                }
                .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 5)
                .frame(minHeight: 44, maxHeight: 56)
                .background(Capsule().fill(theme.surface))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(PendingRequest.summary(requests))
            .accessibilityHint("Opens connection requests")
            .accessibilityIdentifier("pending-requests-row")
        }
    }
}

/// A request's photo, else the person's generated avatar (web PendingRequests `Avatar`); a 2pt
/// surface ring separates the stacked avatars.
struct RequestAvatar: View {
    @Environment(\.theme) private var theme
    let request: PendingRequest
    var size: CGFloat

    var body: some View {
        Group {
            if request.avatar.isEmpty {
                GeneratedAvatarFill(personId: request.personId).frame(width: size, height: size).clipShape(Circle())
            } else {
                WebPhoto(path: request.avatar).frame(width: size, height: size).clipShape(Circle())
            }
        }
        .overlay(Circle().strokeBorder(theme.surface, lineWidth: 2))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct PendingRequestsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var status = ""

    var body: some View {
        CompactSheet(label: "Connection requests", maxWidth: 440, onClose: close) {
            HStack {
                Text("Connection requests")
                    .font(.lexend(19.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Text("×").font(.lexendFixed(20.8)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.surface))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Close connection requests")
                .accessibilityIdentifier("pending-requests-close")
            }
            if model.guest.requests.isEmpty {
                Text("No open requests.")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .padding(.top, 2)
            } else {
                VStack(spacing: 10) {
                    ForEach(model.guest.requests) { request in
                        HStack(spacing: 8) {
                            RequestAvatar(request: request, size: 42)
                            Text(request.name)
                                .font(.lexend(16, .semibold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            SmallActionButton(title: "Decline", primary: false, identifier: "decline-\(request.id)") {
                                model.guest.answer(request.id, accept: false) { line in
                                    status = line
                                    AccessibilityNotification.Announcement(line).post()
                                }
                            }
                            .accessibilityLabel("Decline \(request.name)")
                            SmallActionButton(title: "Accept", primary: true, identifier: "accept-\(request.id)") {
                                Haptics.success()
                                model.guest.answer(request.id, accept: true) { line in
                                    status = line
                                    AccessibilityNotification.Announcement(line).post()
                                }
                            }
                            .accessibilityLabel("Accept \(request.name)")
                        }
                    }
                }
                .padding(.top, 2)
            }
            if !status.isEmpty {
                Text(status)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("pending-requests-status")
            }
        }
        .accessibilityIdentifier("pending-requests-sheet")
    }
}

/// `.pending-item .button`: 8/12 padding, 13.6pt.
struct SmallActionButton: View {
    @Environment(\.theme) private var theme
    let title: String
    var primary: Bool
    var identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(13.6, .medium))
                .foregroundStyle(primary ? theme.inverse : theme.ink)
                .padding(.vertical, 8).padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Capsule().fill(primary ? theme.accent : theme.page))
                .overlay(Capsule().strokeBorder(theme.line, lineWidth: primary ? 0 : 1))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(identifier)
    }
}
