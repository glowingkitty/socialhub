// The top of a group chat's history (owner correction, 5 Dec 2026; docs/specs/group-invite-links.md):
// for admins an "Invite people" entry (the invite link with copy, share sheet and QR code) and the
// people asking to join through the link, with Accept and Decline ("Approve each person who joins"
// is the default). Names arrive end-to-end encrypted. A full group says "Group is full (20/20)".
//
// Web counterparts: frontend/src/lib/components/GroupChatTop.tsx (+ .css),
// frontend/src/lib/components/GroupInviteLink.tsx (GroupInviteDialog);
// tests: frontend/tests/flows/group-invite-links.spec.ts, frontend/tests/real/group-invite-links.spec.ts
import SwiftUI
import SocialHubKit

struct GroupChatTop: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let conversation: Conversation
    /// Screenshot and UI-test state: open "Invite people" at once.
    var inviteOpen = false

    @State private var inviting = false
    @State private var busy = ""
    @State private var error = ""

    private var members: Int { conversation.personIds.count + 1 }
    private var full: Bool { members >= GroupChats.memberMax }

    var body: some View {
        VStack(spacing: 10) {
            Button { inviting = true } label: { entry }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.Groups.invitePeople)
                .accessibilityValue(GroupChats.inviteSubtitle(members))
                .accessibilityIdentifier("group-chat-invite")
            let requests = model.joinRequests(conversation.id)
            if !requests.isEmpty {
                VStack(spacing: 8) {
                    ForEach(requests) { request in card(request) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Groups.a11yAskingToJoin)
                .accessibilityIdentifier("group-join-requests")
            }
            if !error.isEmpty {
                Text(error).font(.lexend(13.6)).foregroundStyle(theme.accent).accessibilityIdentifier("group-join-request-error")
            }
        }
        .onAppear { if inviteOpen { inviting = true } }
        .sheet(isPresented: $inviting) {
            GroupInviteSheet(conversationId: conversation.id, groupName: conversation.title, members: members,
                             close: { inviting = false })
                .environment(model)
                .environment(\.theme, theme)
                .presentationBackground(theme.page)
                .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private var entry: some View {
        HStack(spacing: 12) {
            StrokeGlyph(path: "M9 4.5a3.5 3.5 0 1 1 0 7a3.5 3.5 0 1 1 0-7M2.5 20c.7-3.6 3.3-5.6 6.5-5.6s5.8 2 6.5 5.6M19 8v6M16 11h6",
                        size: 20, lineWidth: 2)
                .foregroundStyle(theme.inverse)
                .frame(width: 38, height: 38)
                .background(Circle().fill(theme.accent))
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.Groups.invitePeople).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink)
                Text(GroupChats.inviteSubtitle(members)).font(.lexend(12.8)).foregroundStyle(full ? theme.accent : theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Text("›").font(.lexend(22)).foregroundStyle(theme.muted)
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }

    private func card(_ request: GroupJoinRequest) -> some View {
        // Insert the name after parsing the translated tags so the name stays literal.
        let namePlaceholder = "\u{FFFC}"
        let title = L10n.segments(GroupInvites.requestLine(namePlaceholder)).reduce(Text(verbatim: "")) { title, segment in
            let text = Text(verbatim: segment.text.replacingOccurrences(of: namePlaceholder, with: request.name))
            return title + (segment.tag == "b" ? text.bold() : text)
        }
        return VStack(alignment: .leading, spacing: 8) {
            (title + Text(request.guest ? GroupInvites.requestGuest : "").foregroundColor(theme.muted))
                .font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if full {
                Text(GroupInvites.requestFull(members)).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button { run(request.id) { try await model.declineJoin(conversation.id, request: request.id) } then: { model.notify(L10n.Groups.joinDeclined) } } label: {
                    GroupButtonLabel(title: L10n.Chats.reqDecline)
                }
                .buttonStyle(.pressable)
                .disabled(!busy.isEmpty)
                .accessibilityLabel(L10n.Groups.a11yDecline(name: request.name))
                .accessibilityIdentifier("group-join-decline-\(request.id)")
                Button { run(request.id) { try await model.approveJoin(conversation.id, request: request.id) } then: { model.notify(L10n.Groups.joinAccepted) } } label: {
                    GroupButtonLabel(title: busy == request.id ? L10n.Groups.adding : request.approved ? L10n.Groups.accepted : L10n.Groups.accept, primary: true)
                }
                .buttonStyle(.pressable)
                .disabled(!busy.isEmpty || full || request.approved)
                .opacity(full || request.approved ? 0.6 : 1)
                .accessibilityLabel(L10n.Groups.a11yAccept(name: request.name))
                .accessibilityIdentifier("group-join-accept-\(request.id)")
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.accent.mix(with: theme.line, by: 0.55), lineWidth: 1))
    }

    private func run(_ id: String, _ action: @escaping () async throws -> Void, then: @escaping () -> Void) {
        guard busy.isEmpty else { return }
        busy = id
        error = ""
        Task { @MainActor in
            do {
                try await action()
                Haptics.tap()
                then()
            } catch {
                self.error = CoreErrors.message(error, fallback: L10n.Chats.tryAgainError)
            }
            busy = ""
        }
    }
}

/// "Invite people" from the top of a group chat: the invite link view (copy, share sheet, QR code,
/// who can join, reset, turn off) under its own title (web `GroupInviteDialog`).
struct GroupInviteSheet: View {
    @Environment(\.theme) private var theme
    let conversationId: String
    let groupName: String
    let members: Int
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.Groups.invitePeople).font(.lexend(19.2, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("×").font(.lexend(24)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36).background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Groups.a11yCloseInvite)
                .accessibilityIdentifier("group-invite-close")
            }
            .padding(.bottom, 16)
            GroupInviteLinkView(conversationId: conversationId, groupName: groupName, members: members)
        }
        .padding(20)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(theme.page.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("group-invite")
    }
}
