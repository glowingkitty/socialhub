// Opening a group invite link (docs/specs/group-invite-links.md): the group's chat, blurred,
// behind a sheet that slides up with the group's photo, name and member count and "Join group".
// Without a name yet, the same sheet asks for it and for the Terms of Use and Privacy Policy (as
// when scanning a code). Joining needs no account; a member's device adds this device to the
// end-to-end encrypted group, then the sheet slides away and the chat opens. Centred on wide
// screens and in a Mac window, like the web from 700 px.
//
// Web counterparts: frontend/src/lib/components/GroupJoinSheet.tsx, GroupJoinSheet.css,
// GroupJoinPanel.tsx, frontend/src/lib/group-invite.ts; tests:
// frontend/tests/flows/group-invite-links.spec.ts, frontend/tests/real/group-invite-links.spec.ts
import SwiftUI
import SocialHubKit

enum GroupJoinStage: Equatable { case loading, ready, joining, waiting, error }

/// The sheet's content (also the screenshot states; web `GroupJoinPanel`).
struct GroupJoinPanel: View {
    @Environment(\.theme) private var theme
    let preview: GroupInvitePreview?
    let stage: GroupJoinStage
    /// While waiting: an admin's approval, room in the group, or a member's device.
    var waiting: JoinWaiting = .device
    let error: String
    /// Ask for the name and the terms here (no identity on this device yet).
    let needsProfile: Bool
    var initialName = ""
    let onJoin: (String) -> Void
    let onClose: () -> Void

    @State private var name = ""
    @State private var agreed = false
    @State private var touched = false

    private var problem: String { needsProfile ? PrivateName.problem(name, required: true) : "" }
    private var busy: Bool { stage == .joining || stage == .waiting }
    private var incomplete: Bool { needsProfile && (!problem.isEmpty || !agreed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if stage == .error {
                title(preview?.name ?? L10n.Groups.inviteLink)
                Text(error).font(.lexend(15.2)).foregroundStyle(theme.ink).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("group-join-problem")
                HStack { Spacer(); ProfileButton(title: L10n.Common.close, kind: .primary, identifier: "group-join-close", action: onClose) }
            } else if let preview {
                VStack(spacing: 6) {
                    GroupJoinAvatar(preview: preview, size: 84)
                    title(preview.name)
                    Text(GroupInvites.members(preview.members)).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("group-join-members")
                }
                .frame(maxWidth: .infinity)
                Text(GroupInvites.joinNote).font(.lexend(13.6)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                if needsProfile { profileFields }
                if preview.full {
                    alert(GroupInvites.joinFull(preview)).accessibilityIdentifier("group-join-full")
                } else if preview.approval && stage != .waiting {
                    Text(GroupInvites.approvalNote).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("group-join-approval")
                }
                if !error.isEmpty { alert(error).accessibilityIdentifier("group-join-error") }
                if stage == .waiting {
                    Text(GroupInvites.waitingText(waiting, capacity: preview.capacity)).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        .accessibilityIdentifier("group-join-waiting")
                }
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    ProfileButton(title: busy ? "Cancel" : "Not now", kind: .outline, identifier: "group-join-cancel", action: onClose)
                    ProfileButton(title: busy ? "Joining…" : "Join group", kind: .primary, identifier: "group-join-join", action: submit)
                        .disabled(busy || preview.full)
                        .opacity(incomplete || busy || preview.full ? 0.6 : 1)
                }
                .padding(.top, 4)
            } else {
                Text(L10n.Groups.openingInvite).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .accessibilityIdentifier("group-join-loading")
            }
        }
        .onAppear { if name.isEmpty { name = initialName } }
        .accessibilityIdentifier("group-join-panel")
    }

    @ViewBuilder private var profileFields: some View {
        LocalNameField(text: $name, invalid: touched && !problem.isEmpty, identifier: "group-join-name", onSubmit: submit)
            .disabled(busy)
        Text(touched && !problem.isEmpty ? problem : GroupInvites.nameHelp)
            .font(.lexend(13.6, touched && !problem.isEmpty ? .semibold : .regular))
            .foregroundStyle(touched && !problem.isEmpty ? theme.accent : theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        HStack(alignment: .top, spacing: 10) {
            Button { agreed.toggle() } label: {
                RoundedRectangle(cornerRadius: 5)
                    .fill(agreed ? theme.accent : theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(agreed || touched ? theme.accent : theme.line, lineWidth: 1.5))
                    .overlay { if agreed { ProfileGlyph(kind: .check, size: 15).foregroundStyle(theme.inverse) } }
                    .frame(width: 20, height: 20)
                    .padding(.top, 1)
                    .frame(minWidth: 28, minHeight: 28, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .disabled(busy)
            .accessibilityLabel(ConsentCopy.label)
            .accessibilityValue(agreed ? "On" : "Off")
            .accessibilityAddTraits(agreed ? .isSelected : [])
            .accessibilityIdentifier("group-join-consent")
            LegalLinksText().font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(3)
        }
        if touched && !agreed { alert(GroupInvites.consentError) }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.lexend(20, .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("group-join-title")
    }

    private func alert(_ text: String) -> some View {
        Text(text).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent).fixedSize(horizontal: false, vertical: true)
    }

    private func submit() {
        touched = true
        guard !busy, !incomplete, preview?.full != true else { return }
        onJoin(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// The group's photo from the preview, else its generated avatar (web `avatarPlaceholder`).
struct GroupJoinAvatar: View {
    let preview: GroupInvitePreview
    var size: CGFloat
    var body: some View {
        Group {
            if let image = PlatformImage.image(preview.photo) {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                DemoAvatar(id: "group/\(preview.chatId)", name: preview.name)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// The group chat behind the sheet, blurred: its header and message shapes only (nothing is
/// readable before joining; web `.gj-backdrop`).
struct GroupJoinBackdrop: View {
    @Environment(\.theme) private var theme
    let preview: GroupInvitePreview?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let preview { GroupJoinAvatar(preview: preview, size: 40) } else { Circle().fill(theme.surfaceSoft).frame(width: 40, height: 40) }
                Text(preview?.name ?? "").font(.lexend(16.8, .bold)).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 18)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            GeometryReader { proxy in
                VStack(spacing: 12) {
                    Spacer(minLength: 0)
                    ForEach(Array([0.62, 0.44, 0.70, 0.38, 0.55, 0.48].enumerated()), id: \.offset) { item in
                        let own = item.offset % 3 == 1
                        let width = item.element
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(own ? theme.accent.opacity(0.3) : theme.ink.opacity(0.14))
                            .frame(width: proxy.size.width * width, height: 44)
                            .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 120)
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page)
        .blur(radius: 9)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The link's sheet over Chats while `AppModel.groupInvite` is set.
struct GroupJoinSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let invite: GroupInvite
    let close: () -> Void

    @State private var preview: GroupInvitePreview?
    @State private var stage: GroupJoinStage = .loading
    @State private var waiting: JoinWaiting = .device
    @State private var error = ""
    @State private var operation = UUID()

    var body: some View {
        ZStack {
            GroupJoinBackdrop(preview: preview)
            CompactSheet(label: preview?.name ?? L10n.Groups.inviteLink, onClose: dismiss) {
                GroupJoinPanel(preview: preview, stage: stage, waiting: waiting, error: error, needsProfile: model.groupJoinNeedsProfile,
                               initialName: model.guest.name, onJoin: join, onClose: dismiss)
            }
            .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
        .accessibilityIdentifier("group-join-sheet")
        .task(id: invite) { await inspect() }
    }

    private func dismiss() {
        operation = UUID()
        close()
    }

    private func inspect() async {
        let current = UUID()
        operation = current
        stage = .loading
        do {
            let found = try await model.inspectGroupLink(invite)
            guard operation == current else { return }
            if found.member {
                // Already in the group: straight to the chat.
                close()
                model.openChat(found.chatId)
                return
            }
            preview = found
            stage = .ready
        } catch {
            guard operation == current else { return }
            self.error = GroupInvites.problem(error) ?? CoreErrors.message(error, fallback: GroupInvites.openFailed)
            stage = .error
        }
    }

    private func join(_ name: String) {
        let current = operation
        error = ""
        stage = .joining
        Task { @MainActor in
            do {
                let id = try await model.joinGroupLink(invite, name: name.isEmpty ? nil : name) { reason in
                    guard operation == current else { return }
                    waiting = reason
                    stage = .waiting
                }
                guard operation == current else { return }
                Haptics.success()
                withAnimation(Motion.page(reduced: reduced)) { close() }
                model.openChat(id)
            } catch {
                guard operation == current else { return }
                let problem = GroupInvites.problem(error)
                self.error = problem ?? CoreErrors.message(error, fallback: GroupInvites.joinFailed)
                stage = problem == nil ? .ready : .error
            }
        }
    }
}

/// UI tests and screenshots: the sheet in a fixed state over the blurred sample chat (web
/// GroupJoinPanel preview variants `signedIn`, `waiting`, `waitingRoom`, `full`, `expired`).
struct GroupJoinPreviewState: View {
    @Environment(AppModel.self) private var model
    let variant: String

    private var preview: GroupInvitePreview {
        GroupInvitePreview(chatId: "11111111-2222-4333-8444-555555555555", name: DemoState.sampleInviteGroup,
                           members: variant == "full" ? GroupChats.memberMax : 12, full: variant == "full")
    }

    var body: some View {
        ZStack {
            GroupJoinBackdrop(preview: variant == "expired" ? nil : preview)
            CompactSheet(label: variant == "expired" ? L10n.Groups.inviteLink : preview.name, onClose: { model.groupJoinPreview = nil }) {
                GroupJoinPanel(preview: variant == "expired" ? nil : preview,
                               stage: variant.hasPrefix("waiting") ? .waiting : variant == "expired" ? .error : .ready,
                               waiting: variant == "waitingRoom" ? .room : .approval,
                               error: variant == "expired" ? GroupInvites.problem(message: "group_link_expired") ?? "" : "",
                               needsProfile: variant == "guest", onJoin: { _ in }, onClose: { model.groupJoinPreview = nil })
            }
        }
        .accessibilityIdentifier("group-join-sheet")
    }
}
