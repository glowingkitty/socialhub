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

    private var url: String { link.map { GroupInvites.url($0.invite, origin: origin) } ?? "" }
    private var origin: String { model.guest.isLive ? ShareLinks.liveOrigin : ShareLinks.demoOrigin }

    var body: some View {
        Group {
            if loading {
                Text("Preparing the invite link…").font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .accessibilityIdentifier("group-link-loading")
            } else if let link {
                ScrollView { content(link) }.scrollIndicators(.hidden)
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
                run("create", fallback: "The link couldn\u{2019}t be made. Try again.") { try await model.createGroupLink(conversationId) }
            } label: { label(busy == "create" ? "Making link…" : "Make invite link", primary: true) }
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
                        .accessibilityLabel("QR code to join \(groupName)")
                        .accessibilityIdentifier("group-link-qr")
                } else {
                    Text("Preparing QR code…").font(.lexend(12)).foregroundStyle(theme.muted)
                }
            }
            .padding(10)
            .frame(width: 200, height: 200)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
            Text(url).font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityIdentifier("group-invite-url")
            HStack(spacing: 8) {
                if let shareURL = URL(string: url) {
                    ShareLink(item: shareURL, subject: Text(groupName), message: Text(GroupInvites.shareText(groupName))) {
                        label("Share link", primary: true)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("group-link-share")
                }
                Button(action: copy) { label("Copy link") }.buttonStyle(.pressable).accessibilityIdentifier("group-link-copy")
            }
            if let members, members >= GroupChats.memberMax {
                Text(GroupInvites.linkFull(members)).font(.lexend(14.4, .semibold)).foregroundStyle(theme.accent)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("group-link-full")
            }
            Text(GroupInvites.metaLine(link)).font(.lexend(13.6)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("group-link-meta")
            choices(link)
            errorLine
            if confirm.isEmpty {
                HStack(spacing: 8) {
                    Button { confirm = "reset" } label: { label("Reset link") }
                        .buttonStyle(.pressable).disabled(!busy.isEmpty).accessibilityIdentifier("group-link-reset")
                    Button { confirm = "revoke" } label: { label("Turn off link", dangerText: true) }
                        .buttonStyle(.pressable).disabled(!busy.isEmpty).accessibilityIdentifier("group-link-revoke")
                }
            } else {
                confirmation
            }
            Text(GroupInvites.privacy).font(.lexend(11.2)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    /// "Link works for" and "People who can join" (the same chips as web `GroupInviteLink.tsx`).
    @ViewBuilder private func choices(_ link: GroupInviteLink) -> some View {
        let expiry = GroupInvites.expiryChoice(link)
        VStack(alignment: .leading, spacing: 8) {
            // "Approve each person who joins" is the default (owner, 5 Dec 2026).
            choiceRow("Who can join", id: "group-link-approval", items: GroupInvites.approvalChoices,
                      selected: link.approval ? 1 : 0) { value in
                run("approval", fallback: "That didn\u{2019}t work. Try again.") {
                    try await model.updateGroupLink(conversationId, approval: value == 1)
                }
            }
            choiceRow("Link works for", id: "group-link-expiry",
                      items: GroupInvites.expiryChoices.map { ($0.days, $0.label) }, selected: expiry) { days in
                run("expiry", fallback: "That didn\u{2019}t work. Try again.") { try await model.updateGroupLink(conversationId, expiresInDays: days) }
            }
            choiceRow("People who can join", id: "group-link-max",
                      items: GroupInvites.maxJoinChoices.map { ($0, GroupInvites.maxJoinLabel($0)) }, selected: link.maxJoins ?? 0) { most in
                run("max", fallback: "That didn\u{2019}t work. Try again.") { try await model.updateGroupLink(conversationId, maxJoins: most) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choiceRow(_ title: String, id: String, items: [(Int, String)], selected: Int, pick: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lexend(12.8, .semibold)).foregroundStyle(theme.muted)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(items.indices, id: \.self) { index in
                        let (value, text) = items[index]
                        Button { if value != selected { pick(value) } } label: {
                            Text(text).font(.lexend(13.6, value == selected ? .semibold : .regular))
                                .foregroundStyle(value == selected ? theme.inverse : theme.ink)
                                .padding(.horizontal, 12).frame(minHeight: 34)
                                .background(Capsule().fill(value == selected ? theme.accent : theme.page))
                                .overlay(Capsule().strokeBorder(value == selected ? Color.clear : theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.pressable)
                        .disabled(!busy.isEmpty)
                        .accessibilityAddTraits(value == selected ? .isSelected : [])
                        .accessibilityIdentifier("\(id)-\(value)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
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
                        run("reset", fallback: "The link couldn\u{2019}t be reset. Try again.") { try await model.createGroupLink(conversationId, reset: true) }
                    } label: { label(busy == "reset" ? "Resetting…" : "Reset link", primary: true) }
                        .buttonStyle(.pressable).disabled(!busy.isEmpty).accessibilityIdentifier("group-link-reset-confirm")
                } else {
                    Button {
                        run("revoke", fallback: "The link couldn\u{2019}t be turned off. Try again.") {
                            try await model.revokeGroupLink(conversationId)
                            return nil
                        }
                    } label: { label(busy == "revoke" ? "Turning off…" : "Turn off link", danger: true) }
                        .buttonStyle(.pressable).disabled(!busy.isEmpty).accessibilityIdentifier("group-link-revoke-confirm")
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(confirm == "reset" ? "Reset the link" : "Turn off the link")
    }

    @ViewBuilder private var errorLine: some View {
        if !error.isEmpty {
            Text(error).font(.lexend(13.6)).foregroundStyle(Color.hex(0xa52a2a)).accessibilityIdentifier("group-link-error")
        }
    }

    private func label(_ title: String, primary: Bool = false, danger: Bool = false, dangerText: Bool = false) -> some View {
        Text(title).font(.lexend(14.4, .medium))
            .foregroundStyle(primary || danger ? theme.inverse : dangerText ? Color.hex(0xa52a2a) : theme.ink)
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
            self.error = CoreErrors.message(error, fallback: "The invite link couldn\u{2019}t be loaded. Try again.")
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
        if Pasteboard.copy(url) { model.notify("Invite link copied") } else { error = "Couldn\u{2019}t copy. Select the link and copy it." }
    }
}
