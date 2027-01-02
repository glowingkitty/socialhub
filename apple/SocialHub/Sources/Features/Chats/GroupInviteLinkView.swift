// "Invite via link" (docs/specs/group-invite-links.md), inside Group info for admins: the link
// with its QR code (CoreImage), Share (the system share sheet) and Copy, how long it works and
// how many people may join, Reset (a new link; the old one stops at once) and Turn off, each
// behind a confirmation, and the privacy note.
//
// Web counterparts: frontend/src/lib/components/GroupInviteLink.tsx, GroupInviteLink.css,
// frontend/src/lib/group-invite.ts; tests: frontend/tests/flows/group-invite-links.spec.ts
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

/// The group photo as a small JPEG for the link's preview: at most 160 px, at most 48 KiB
/// (web real.ts `smallGroupPhoto`); nil when it can't be made that small.
enum GroupLinkPhoto {
    static let maxPixels = 160
    static let maxBytes = 48 * 1024

    static func small(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination), out.length <= maxBytes else { return nil }
        return out as Data
    }
}

struct GroupInviteLinkView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let conversationId: String
    let groupName: String
    /// Members, you included (for "Group is full (20/20)").
    var members: Int? = nil
    /// Previews and screenshot states: start with this link (nil: off) instead of loading one.
    var initial: GroupInviteLink?? = nil

    @State private var link: GroupInviteLink?
    @State private var loading = true
    @State private var qr: CGImage?
    @State private var busy = ""
    @State private var error = ""
    @State private var confirm = ""
    @State private var copied = false

    private var url: String { link.map { GroupInvites.url($0.invite, origin: origin) } ?? "" }
    private var origin: String { model.guest.isLive ? ShareLinks.liveOrigin : ShareLinks.demoOrigin }

    var body: some View {
        Group {
            if loading {
                Text(L10n.Groups.linkPreparing).font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .accessibilityIdentifier("group-link-loading")
            } else if let link {
                ScrollViewReader { scroller in
                    ScrollView { content(link) }
                        .scrollIndicators(.hidden)
                        // The confirmation is taller than the two rows it replaces: keep it on screen.
                        .onChange(of: confirm) { _, next in
                            if !next.isEmpty { withAnimation { scroller.scrollTo("group-link-confirm", anchor: .bottom) } }
                        }
                }
            } else {
                off
            }
        }
        .task { await load() }
        .onChange(of: url) { _, next in qr = next.isEmpty ? nil : ProfileQRCode.image(for: next) }
        .accessibilityIdentifier("group-link")
    }

    private var off: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(GroupInvites.off).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
            errorLine
            Button {
                run("create", fallback: L10n.Groups.linkCreateError) { try await model.createGroupLink(conversationId) }
            } label: { label(busy == "create" ? L10n.Groups.linkMaking : L10n.Groups.linkMake, primary: true) }
                .buttonStyle(.pressable).disabled(!busy.isEmpty)
                .accessibilityIdentifier("group-link-make")
        }
    }

    @ViewBuilder private func content(_ link: GroupInviteLink) -> some View {
        VStack(spacing: 12) {
            Text(GroupInvites.lead(groupName)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Group {
                if let qr {
                    Image(decorative: qr, scale: 1).interpolation(.none).resizable().scaledToFit()
                        .accessibilityLabel(L10n.Groups.qrAlt(name: groupName))
                        .accessibilityIdentifier("group-link-qr")
                } else {
                    Text(L10n.Groups.qrPreparing).font(.lexend(12)).foregroundStyle(theme.muted)
                }
            }
            .padding(10)
            .frame(width: 200, height: 200)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
            // The link itself is not printed; tests read it from the code.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Groups.qrAlt(name: groupName))
            .accessibilityValue(url)
            .accessibilityIdentifier("group-link-qr")
            HStack(spacing: 8) {
                if let shareURL = URL(string: url) {
                    ShareLink(item: shareURL, subject: Text(groupName), message: Text(GroupInvites.shareText(groupName))) {
                        label(L10n.Groups.shareLink, symbol: "square.and.arrow.up", primary: true)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("group-link-share")
                }
                Button(action: copy) {
                    label(copied ? L10n.Groups.linkCopied : L10n.Groups.copyLink, symbol: copied ? "checkmark" : "link")
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("group-link-copy")
            }
            if let members, members >= GroupChats.max(model.conversation(conversationId)?.group) {
                Text(GroupInvites.linkFull(members, max: GroupChats.max(model.conversation(conversationId)?.group))).font(.lexend(14.4, .semibold)).foregroundStyle(theme.accent)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("group-link-full")
            }
            status(link)
            settings(link)
            errorLine
            manage
            Text(GroupInvites.privacy).font(.lexend(11.2)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private func status(_ link: GroupInviteLink) -> some View {
        let state = link.active ? GroupInvites.expiryText(link.expiresAt) : L10n.Groups.linkStopped
        let most = link.maxJoins ?? 0
        let joined = most > 0 ? L10n.Groups.joinedCountOf(count: link.joins, max: most) : L10n.Groups.joinedCount(count: link.joins)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { fact("calendar", state); fact("person.2", joined) }
            VStack(spacing: 4) { fact("calendar", state); fact("person.2", joined) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GroupInvites.metaLine(link))
        .accessibilityIdentifier("group-link-meta")
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13))
            Text(text).font(.lexend(13.6))
        }
        .foregroundStyle(theme.muted)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    /// A grouped list between thin lines, like the profile's About rows.
    private func settings(_ link: GroupInviteLink) -> some View {
        VStack(spacing: 0) {
            heading(L10n.Groups.linkSettings).padding(.bottom, 6)
            line
            menuRow("person.badge.shield.checkmark", L10n.Groups.whoCanJoin, id: "group-link-approval", items: GroupInvites.approvalChoices,
                    selected: link.approval ? 1 : 0) { value in
                run("approval", fallback: L10n.Chats.tryAgainError) {
                    try await model.updateGroupLink(conversationId, approval: value == 1)
                }
            }
            menuRow("clock", L10n.Groups.linkExpires, id: "group-link-expiry",
                    items: GroupInvites.expiryChoices.map { ($0.days, $0.label) }, selected: GroupInvites.expiryChoice(link)) { days in
                run("expiry", fallback: L10n.Chats.tryAgainError) { try await model.updateGroupLink(conversationId, expiresInDays: days) }
            }
            menuRow("person.2", L10n.Groups.maxPeople, id: "group-link-max",
                    items: GroupInvites.maxJoinChoices.map { ($0, GroupInvites.maxJoinLabel($0)) }, selected: link.maxJoins ?? 0) { most in
                run("max", fallback: L10n.Chats.tryAgainError) { try await model.updateGroupLink(conversationId, maxJoins: most) }
            }
        }
    }

    private var line: some View { Rectangle().fill(theme.line).frame(height: 1).accessibilityHidden(true) }

    private func menuRow(_ symbol: String, _ title: String, id: String, items: [(Int, String)], selected: Int,
                         pick: @escaping (Int) -> Void) -> some View {
        let value = items.first { $0.0 == selected }?.1 ?? ""
        return VStack(spacing: 0) {
            Menu {
                Picker(title, selection: Binding(get: { selected }, set: { if $0 != selected { pick($0) } })) {
                    ForEach(items.indices, id: \.self) { Text(items[$0].1).tag(items[$0].0) }
                }
                .pickerStyle(.inline)
            } label: {
                row(symbol) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
                        Text(value).font(.lexend(15)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 13)).foregroundStyle(theme.muted)
                }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .disabled(!busy.isEmpty)
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityIdentifier(id)
            line
        }
    }

    private func row<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 26)
            content()
        }
        .padding(.vertical, 12).padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var manage: some View {
        if confirm.isEmpty {
            VStack(spacing: 0) {
                heading(L10n.Groups.manageLink).padding(.bottom, 6)
                line
                manageRow("arrow.clockwise", L10n.Groups.resetLink, color: theme.ink, id: "group-link-reset") { confirm = "reset" }
                manageRow("xmark.circle", L10n.Groups.turnOffLink, color: Color.hex(0xd64541), id: "group-link-revoke") { confirm = "revoke" }
            }
        } else {
            confirmation.id("group-link-confirm")
        }
    }

    private func manageRow(_ symbol: String, _ title: String, color: Color, id: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                row(symbol) {
                    Text(title).font(.lexend(15, .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(color)
            }
            .buttonStyle(.pressableFlat)
            .disabled(!busy.isEmpty)
            .accessibilityIdentifier(id)
            line
        }
    }

    private var confirmation: some View {
        VStack(spacing: 10) {
            Text(confirm == "reset" ? GroupInvites.resetConfirm : GroupInvites.revokeConfirm)
                .font(.lexend(13.6)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { confirm = "" } label: { label("Cancel") }.buttonStyle(.pressable).disabled(!busy.isEmpty)
                if confirm == "reset" {
                    Button {
                        run("reset", fallback: L10n.Groups.resetError) { try await model.createGroupLink(conversationId, reset: true) }
                    } label: { label(busy == "reset" ? L10n.Groups.resetting : L10n.Groups.resetLink, primary: true) }
                        .buttonStyle(.pressable).disabled(!busy.isEmpty).accessibilityIdentifier("group-link-reset-confirm")
                } else {
                    Button {
                        run("revoke", fallback: L10n.Groups.revokeError) {
                            try await model.revokeGroupLink(conversationId)
                            return nil
                        }
                    } label: { label(busy == "revoke" ? L10n.Groups.turningOff : L10n.Groups.turnOffLink, danger: true) }
                        .buttonStyle(.pressable).disabled(!busy.isEmpty).accessibilityIdentifier("group-link-revoke-confirm")
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(confirm == "reset" ? L10n.Groups.a11yResetLink : L10n.Groups.a11yTurnOffLink)
    }

    @ViewBuilder private var errorLine: some View {
        if !error.isEmpty {
            Text(error).font(.lexend(13.6)).foregroundStyle(Color.hex(0xa52a2a)).accessibilityIdentifier("group-link-error")
        }
    }

    private func label(_ title: String, symbol: String? = nil, primary: Bool = false, danger: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }
            .font(.lexend(14.4, .medium))
            .foregroundStyle(primary || danger ? theme.inverse : theme.ink)
            .padding(.horizontal, 18).frame(minHeight: 42)
            .background(Capsule().fill(danger ? Color.hex(0xa52a2a) : primary ? theme.accent : theme.page))
            .overlay(Capsule().strokeBorder(primary || danger ? Color.clear : theme.line, lineWidth: 1))
    }

    // MARK: Actions

    private func load() async {
        if let initial {
            link = initial
            loading = false
            qr = initial.map { ProfileQRCode.image(for: GroupInvites.url($0.invite, origin: origin)) } ?? nil
            return
        }
        do {
            if let found = try await model.groupLink(conversationId) {
                link = found
            } else {
                link = try await model.createGroupLink(conversationId)
            }
        } catch {
            self.error = CoreErrors.message(error, fallback: L10n.Groups.linkLoadError)
        }
        loading = false
        qr = url.isEmpty ? nil : ProfileQRCode.image(for: url)
    }

    private func run(_ label: String, fallback: String, _ action: @escaping () async throws -> GroupInviteLink?) {
        guard busy.isEmpty else { return }
        busy = label
        error = ""
        Task { @MainActor in
            do {
                link = try await action()
                confirm = ""
            } catch {
                self.error = CoreErrors.message(error, fallback: fallback)
            }
            busy = ""
        }
    }

    private func copy() {
        guard Pasteboard.copy(url) else { error = L10n.Groups.linkCopyError; return }
        Haptics.success()
        copied = true
        model.notify(L10n.Groups.linkCopied)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}
