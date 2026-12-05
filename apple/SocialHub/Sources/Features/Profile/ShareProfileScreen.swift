// Share your profile (docs/specs/invite-links.md): "Scan this code to connect" and the QR code
// (CoreImage; live: the rotating, server-signed connection code), the PRIVATE photo and PRIVATE
// name (how you introduce yourself; never the username), and for accounts a "Share invite link"
// pill (the system share sheet) with a small reset button that asks "Reset your invite link?".
// Guests and signed-out visitors see only the QR code. One centred column that fits every height
// without scrolling (iPhone SE and up, iPad, a Mac window): the QR code and the photo share the
// height left after the fixed parts (SocialHubKit `ShareLayout`, the web's container-height
// units). The bottom circle shows only while requests are pending ("N people say you've met")
// and opens People.
//
// The fixture demo keeps its sample extras below the name: the contact channel buttons and
// "Select what to share" (presets, channels, link); swipe left or right to switch saved presets.
//
// Web counterparts: frontend/src/lib/components/ShareProfile.tsx, ShareProfile.css,
// frontend/src/lib/invite-link.ts, frontend/src/lib/navigation.ts (sectionHref),
// frontend/src/lib/demo.ts (sharePresets), frontend/src/lib/demo-requests.ts,
// frontend/src/lib/connection-qr.ts
import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

/// QR code image for a text (error correction M, like the web's `qrcode` call).
enum ProfileQRCode {
    static func image(for text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return CIContext(options: nil).createCGImage(scaled, from: scaled.extent)
    }
}

struct ShareProfileScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    /// Short landscape: two columns full screen, a scrolling column in the side pane (web landscape.css).
    @Environment(\.screenLayout) private var screen
    /// The profile being shared (yours by default).
    var personId = "me"

    @State private var presetId = "default"
    @State private var channel = ""
    @State private var status = ""
    @State private var settingsOpen = false
    @State private var resetOpen = false
    @State private var qr: CGImage?
    /// Live codes shown on this visit (the QR's accessibility value; UI tests wait for a refresh).
    @State private var codeCount = 0
    /// The own invite link (loaded when Share opens; nil until then or after a failure).
    @State private var invite: OwnInviteLink?
    @State private var inviteBusy = false

    private var person: Person { model.person(personId) ?? model.state.me }
    private var own: Bool { personId == "me" }
    /// The device's connection code instead of the demo profile link (web `live`): a guest's,
    /// and in live mode an account's too.
    private var live: Bool { own && (model.guest.active || model.guest.isLive) }
    /// Accounts only (the demo plays one): the invite link pill and reset.
    private var canInvite: Bool { own && model.invitesAvailable }
    /// Requests waiting in People (the bottom circle).
    private var pending: Int { own ? model.requestCards.count : 0 }
    private var preset: SharePreset? {
        model.state.sharePresets.first { $0.id == presetId } ?? model.state.sharePresets.first
    }
    private var shareURL: String {
        live ? model.guest.connectionQRText
            : ProfileShare.url(personId: personId, palette: model.settings.palette, preset: own ? preset : nil)
    }
    /// The private name when live (how you introduce yourself), the preset's name in the demo.
    private var displayName: String {
        live ? DisplayName.privateName(person) : ProfileShare.displayName(for: person, preset: own ? preset : nil)
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.frame(in: .global).minX > 200 || proxy.size.width >= 900
            canvas(width: proxy.size.width, height: proxy.size.height, wide: wide)
        }
        .background(theme.page)
        .task(id: shareURL) {
            qr = shareURL.isEmpty ? nil : ProfileQRCode.image(for: shareURL)
            if live, model.guest.isLive, qr != nil { codeCount += 1 }
        }
        // The live code rotates: a fresh server-signed token after each `refresh_in_ms`.
        .task(id: live && model.guest.isLive) {
            guard live, let session = model.guest.live else { return }
            await session.runConnectionCodes()
        }
        // The invite link is ready before the pill is tapped (the share sheet needs the URL).
        .task(id: canInvite) {
            guard canInvite, invite == nil else { return }
            invite = try? await model.ownInviteLink()
        }
        .overlay { dialogs }
        .animation(Motion.fade, value: settingsOpen)
        .animation(Motion.fade, value: resetOpen)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share-profile-page")
    }

    // MARK: Canvas

    private func canvas(width: CGFloat, height: CGFloat, wide: Bool) -> some View {
        let short = screen.shortLandscape
        let twoColumns = short && !wide
        let sizes = short
            ? LandscapeLayout.shareSizes(height: Double(height), wide: wide, canInvite: canInvite, pending: pending > 0)
            : ShareLayout.compute(height: Double(height), wide: wide, canInvite: canInvite, live: live, pending: pending > 0)
        let methods = live ? [] : ProfileShare.contactMethods(for: person, preset: own ? preset : nil)
        let topCircle: CGSize = wide ? CGSize(width: max(1967, width * 1.8427), height: 1566) : CGSize(width: 587, height: 587)
        let topCircleTop: CGFloat = wide ? -1101 : -98
        let bottomTop: CGFloat = height - (wide ? 90 : 74)
        return ZStack(alignment: .top) {
            ZStack {
                Ellipse().fill(presetSurface)
                    .frame(width: topCircle.width, height: topCircle.height)
                    .position(x: width / 2, y: topCircleTop + topCircle.height / 2)
                if pending > 0 {
                    Circle().fill(theme.surfaceStrong)
                        .frame(width: 587, height: 587)
                        .position(x: width / 2, y: bottomTop + 293.5)
                }
            }
            .accessibilityHidden(true)

            backLink
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, wide ? 24 : 20)
                .offset(y: wide ? 21 : 22)

            if twoColumns {
                // QR code on the left, photo, name and contact methods on the right.
                HStack(alignment: .center, spacing: min(64, max(24, width * 0.06))) {
                    VStack(spacing: 0) { qrPart(sizes: sizes) }
                    VStack(spacing: 0) { personPart(sizes: sizes, methods: methods, gap: 0) }
                        .frame(maxWidth: max(0, width / 2 - 40))
                }
                .padding(.top, sizes.top)
                .padding(.horizontal, 16)
                .padding(.bottom, sizes.bottom)
                .frame(width: width, height: height)
            } else if short {
                // The side pane of a short landscape screen: one column that scrolls.
                ScrollView {
                    column(sizes: sizes, methods: methods)
                        .padding(.top, sizes.top)
                        .padding(.horizontal, 16)
                        .padding(.bottom, sizes.bottom)
                        .frame(width: width)
                }
                .scrollIndicators(.hidden)
                .frame(width: width, height: height)
            } else {
                column(sizes: sizes, methods: methods)
                    .padding(.top, sizes.top)
                    .padding(.horizontal, 16)
                    .padding(.bottom, sizes.bottom)
                    .frame(width: width, height: height, alignment: .top)
            }

            if pending > 0 {
                pendingButton
                    .position(x: width / 2, y: bottomTop + 14 + 22)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(swipe)
    }

    private func column(sizes: ShareLayout, methods: [ShareContactMethod]) -> some View {
        VStack(spacing: 0) {
            qrPart(sizes: sizes)
            personPart(sizes: sizes, methods: methods, gap: CGFloat(ShareLayout.portraitGap))
        }
    }

    @ViewBuilder
    private func qrPart(sizes: ShareLayout) -> some View {
        qrBlock(side: CGFloat(sizes.qr))
        if canInvite {
            inviteRow.padding(.top, 13)
        }
    }

    @ViewBuilder
    private func personPart(sizes: ShareLayout, methods: [ShareContactMethod], gap: CGFloat) -> some View {
        portrait(side: CGFloat(sizes.portrait))
            .padding(.top, gap)
        Text(displayName)
            .font(.lexend(25, .bold))
            .foregroundStyle(theme.ink)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(height: 31)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("share-name")
        if !live {
            demoExtras(methods)
        }
        if !status.isEmpty && !settingsOpen && !resetOpen {
            Text(status)
                .font(.lexend(11.2))
                .foregroundStyle(theme.accent)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                .padding(.top, 6)
                .accessibilityIdentifier("share-status")
        }
    }

    private var presetSurface: Color {
        guard own, !live, let preset, preset.id != "default" else { return theme.accentSoft }
        return ShareProfileColor.parse(preset.color).mix(with: theme.page, by: 0.82)
    }

    private var backLink: some View {
        Button {
            animate(reduced, Motion.page(reduced:)) { model.pop() }
        } label: {
            HStack(spacing: 10) {
                IconView(.back, width: 13.5, height: 24)
                Text(model.breadcrumbTitle).font(.lexend(14, .bold))
            }
            .foregroundStyle(theme.accent)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .fixedSize()
        .accessibilityLabel("Close share profile")
        .accessibilityIdentifier("share-back")
    }

    private func qrBlock(side: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(live ? "Scan this code to connect" : "Tap via NFC or scan QR code")
                .font(.lexend(14, .bold))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .fixedSize()
                .frame(height: 18)
                .padding(.bottom, 10)
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.white)
                if let qr {
                    Image(decorative: qr, scale: 1)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: max(0, side - 6), height: max(0, side - 6))
                } else {
                    Text(model.guest.live?.connectionCodeError ?? "Preparing QR code…")
                        .font(.lexend(12)).foregroundStyle(Color.hex(0x222222))
                        .multilineTextAlignment(.center)
                        .padding(12)
                }
            }
            .frame(width: side, height: side)
            .onTapGesture { if live, qr != nil { copy() } }
            .accessibilityAction(named: Text("Copy connection link")) { if live, qr != nil { copy() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(qr == nil ? "Preparing QR code…"
                                : live ? "Your SocialHub connection QR code" : "QR code opening the displayed sample SocialHub profile")
            .accessibilityValue(live && model.guest.isLive && qr != nil ? "Code \(codeCount)" : "")
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier(qr == nil ? "share-qr-loading" : "share-qr")
        }
    }

    // MARK: Invite link

    private var inviteRow: some View {
        HStack(spacing: 8) {
            Group {
                if let invite, let url = URL(string: invite.url) {
                    // The system share sheet (Messages, Mail, Copy, …): an OS-owned flow.
                    ShareLink(item: url, subject: Text(InviteLinks.shareTitle), message: Text(InviteLinks.shareText)) {
                        invitePillLabel
                    }
                } else {
                    Button { Task { await loadInvite() } } label: { invitePillLabel }
                        .disabled(inviteBusy)
                }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Share invite link")
            .accessibilityHint("It works for 7 days, for anyone you send it to.")
            .accessibilityIdentifier("share-invite-link")

            Button { resetOpen = true } label: {
                StrokeGlyph(path: "M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7", size: 18, lineWidth: 2)
                    .foregroundStyle(theme.muted)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Reset invite link")
            .accessibilityIdentifier("share-invite-reset")
        }
        .frame(height: 40)
    }

    private var invitePillLabel: some View {
        HStack(spacing: 8) {
            StrokeGlyph(path: "M12 15V3m0 0L7.5 7.5M12 3l4.5 4.5M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7", size: 18, lineWidth: 2)
            Text("Share invite link").font(.lexend(13.6, .semibold))
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 18)
        .frame(minHeight: 40)
        .background(Capsule().fill(theme.surface))
        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.buttonShadow, radius: 4, x: 0, y: 2)
        .contentShape(Capsule())
    }

    /// The link could not be made when Share opened: try again (the pill then shares).
    private func loadInvite() async {
        inviteBusy = true
        defer { inviteBusy = false }
        do {
            invite = try await model.ownInviteLink()
            status = "Your invite link is ready. Tap Share invite link."
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t get your invite link. Try again.")
        }
    }

    private func resetInvite() async {
        inviteBusy = true
        defer { inviteBusy = false }
        do {
            invite = try await model.ownInviteLink(reset: true)
            Haptics.success()
            status = InviteLinks.resetDone
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t reset your invite link. Try again.")
        }
        resetOpen = false
        AccessibilityNotification.Announcement(status).post()
    }

    // MARK: Portrait and demo extras

    @ViewBuilder private func portrait(side: CGFloat) -> some View {
        if person.avatar.isEmpty, GeneratedAvatars.shows(person.id) {
            // No profile photo: the generated avatar of this identity (web ShareProfile avatarSrc).
            GeneratedAvatarView(personId: person.id, size: side)
                .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(displayName)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("share-portrait-generated")
        } else if person.avatar.isEmpty {
            // No identity yet: the person glyph in the same round portrait, without the tick.
            PersonGlyphCircle(size: side, inset: 0.18)
                .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(displayName)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("share-portrait-glyph")
        } else {
            PersonPhotoFill(person: person)
                .frame(width: side, height: side)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(displayName)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("share-portrait")
        }
    }

    /// The demo's contact buttons (46pt, 10 above) and "Select what to share" (28pt, 12 above):
    /// the 96pt `ShareLayout.demoExtras`.
    @ViewBuilder private func demoExtras(_ methods: [ShareContactMethod]) -> some View {
        HStack(spacing: 12) {
            ForEach(methods) { method in
                Button { channel = channel == method.name ? "" : method.name } label: {
                    WebPhoto(path: method.asset, contentMode: .fit)
                        .frame(width: 46, height: 46)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Show \(method.name)")
                .accessibilityAddTraits(channel == method.name ? .isSelected : [])
                .accessibilityIdentifier("share-channel-\(method.name)")
            }
        }
        .frame(height: 46)
        .padding(.top, 10)
        .overlay(alignment: .bottom) {
            if let value = methods.first(where: { $0.name == channel })?.value {
                Text(value)
                    .font(.lexend(12))
                    .foregroundStyle(theme.accent)
                    .fixedSize()
                    .alignmentGuide(.bottom) { $0[.top] - 1 }
                    .accessibilityIdentifier("share-channel-value")
            }
        }
        Button { settingsOpen = true } label: {
            Text("Select what to share")
                .font(.lexend(12, .bold))
                .foregroundStyle(theme.ink)
                .frame(minHeight: 28)
        }
        .buttonStyle(.pressable)
        .padding(.top, 12)
        .accessibilityHint(own ? "Swipe left or right to switch saved profiles" : "")
        .accessibilityIdentifier("share-select")
    }

    // MARK: Pending requests

    private var pendingButton: some View {
        Button {
            animate(reduced, Motion.section(reduced:)) { model.openRequests(reduced: reduced) }
        } label: {
            Text(RequestCopy.pending(pending))
                .font(.lexend(12.8, .bold))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .fixedSize()
        .accessibilityHint("Opens People")
        .accessibilityIdentifier("share-pending-requests")
    }

    // MARK: Gestures and actions

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { value in
            let dx = value.translation.width
            let dy = value.translation.height
            guard own, !live, abs(dx) > 60, abs(dy) < 45, value.startLocation.x > 40 else { return }
            nextPreset(dx < 0 ? 1 : -1)
        }
    }

    private func nextPreset(_ direction: Int) {
        let presets = model.state.sharePresets
        guard !presets.isEmpty else { return }
        let index = presets.firstIndex { $0.id == presetId } ?? 0
        let next = presets[(index + direction + presets.count) % presets.count]
        switchPreset(next.id)
    }

    private func switchPreset(_ id: String) {
        Haptics.tap()
        animate(reduced, Motion.small(reduced:)) { presetId = id }
        let name = model.state.sharePresets.first { $0.id == id }?.displayName ?? person.name
        status = "Sharing as \(name)"
        AccessibilityNotification.Announcement("\(model.state.sharePresets.first { $0.id == id }?.name ?? "") sharing profile").post()
    }

    private func copy() {
        if Pasteboard.copy(shareURL) {
            Haptics.success()
            status = live ? "Connection link copied." : "Profile link copied."
        } else {
            settingsOpen = true
            status = "Select and copy the profile link below."
        }
    }

    // MARK: Dialogs

    @ViewBuilder private var dialogs: some View {
        if settingsOpen {
            ShareSettingsDialog(personId: personId, presetId: $presetId, status: $status, shareURL: shareURL,
                                switchPreset: switchPreset, copy: copy, close: { settingsOpen = false })
        } else if resetOpen {
            ProfileDialog(label: InviteLinks.resetTitle, maxWidth: 420, onClose: { resetOpen = false }) {
                Text(InviteLinks.resetTitle)
                    .font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(InviteLinks.resetMessage(expiry: invite.flatMap { InviteExpiry.display($0.expiresAt) }))
                    .font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("invite-reset-message")
                ProfileButton(title: "Reset link", kind: .primary, identifier: "invite-reset-confirm") {
                    Task { await resetInvite() }
                }
                .disabled(inviteBusy)
                .frame(maxWidth: .infinity, alignment: .leading)
                ProfileButton(title: "Cancel", kind: .outline, identifier: "invite-reset-cancel") { resetOpen = false }
            }
            .accessibilityIdentifier("invite-reset-dialog")
        }
    }
}

/// "Select what to share": preset, shared name, quick presets, channels and the link.
struct ShareSettingsDialog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let personId: String
    @Binding var presetId: String
    @Binding var status: String
    let shareURL: String
    let switchPreset: (String) -> Void
    let copy: () -> Void
    let close: () -> Void

    @State private var quick = "Just saying hello"
    @State private var selected: [String] = ["Public profile"]

    private var own: Bool { personId == "me" }
    private var preset: SharePreset? { model.state.sharePresets.first { $0.id == presetId } }

    var body: some View {
        ProfileDialog(label: "Select what to share", closeLabel: "Close sharing preferences", onClose: close) {
            Text("Select what to share").font(.lexend(20, .bold)).foregroundStyle(theme.ink).padding(.trailing, 25)
                .accessibilityAddTraits(.isHeader)
            if own { ownFields }
            HStack(spacing: 8) {
                ForEach(ProfileShare.quickPresets, id: \.self) { value in
                    Button { applyQuick(value) } label: {
                        Text(value)
                            .font(.lexend(12, .medium))
                            .foregroundStyle(quick == value ? theme.inverse : theme.ink)
                            .padding(.vertical, 11).padding(.horizontal, 19)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(quick == value ? theme.accent : theme.surfaceStrong))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(quick == value ? .isSelected : [])
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(ProfileShare.channels, id: \.self) { value in
                    checkbox(value)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Profile link").font(.lexend(14.4))
                Text(shareURL)
                    .font(.lexend(14))
                    .foregroundStyle(theme.ink)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel("Demo share URL")
                    .accessibilityValue(shareURL)
                    .accessibilityIdentifier("share-url")
            }
            ProfileButton(title: "Copy profile link", kind: .primary, identifier: "share-copy", action: copy)
            Text("Sharing preferences are a local demo. Scanning opens the profile; a connection still needs acceptance.")
                .font(.lexend(14.4)).foregroundStyle(theme.muted).lineSpacing(7)
            if !status.isEmpty {
                Text(status).font(.lexend(14.4)).foregroundStyle(theme.ink)
            }
            ProfileButton(title: "Done", identifier: "share-done", action: close)
        }
        .onAppear { if own, let preset { selected = preset.channels } }
        .onChange(of: presetId) { _, _ in if own, let preset { selected = preset.channels } }
    }

    @ViewBuilder private var ownFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Profile preset").font(.lexend(14.4))
            ProfileFlowLayout(spacing: 8) {
                ForEach(model.state.sharePresets) { item in
                    Button { switchPreset(item.id) } label: {
                        Text(item.name)
                            .font(.lexend(14, .medium))
                            .foregroundStyle(item.id == presetId ? theme.inverse : theme.ink)
                            .padding(.vertical, 9).padding(.horizontal, 14)
                            .background(Capsule().fill(item.id == presetId ? theme.accent : theme.surfaceStrong))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(item.id == presetId ? .isSelected : [])
                    .accessibilityIdentifier("share-preset-\(item.id)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Profile preset")
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Share this name").font(.lexend(14.4))
            TextField("", text: displayName)
                .font(.lexend(16))
                .textFieldStyle(.plain)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel("Shared display name")
                .accessibilityIdentifier("share-display-name")
        }
    }

    private var displayName: Binding<String> {
        Binding(
            get: { preset?.displayName ?? "" },
            set: { value in
                let id = presetId
                model.profileUpdatePreset(id) { $0.displayName = String(value.prefix(40)) }
            }
        )
    }

    private func checkbox(_ value: String) -> some View {
        let on = selected.contains(value)
        let locked = value == "Public profile"
        return Button { toggle(value) } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(on ? theme.accent : theme.page)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? theme.accent : theme.line, lineWidth: 1.5))
                    .overlay {
                        if on { ProfileGlyph(kind: .check, size: 14).foregroundStyle(theme.inverse) }
                    }
                    .frame(width: 18, height: 18)
                Text(value).font(.lexend(13.6)).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
            }
            .opacity(locked ? 0.6 : 1)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(locked)
        .accessibilityLabel(value)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityIdentifier("share-check-\(value)")
    }

    private func applyQuick(_ value: String) {
        quick = value
        selected = ProfileShare.channels(forQuickPreset: value)
        remember()
    }

    private func toggle(_ value: String) {
        if let index = selected.firstIndex(of: value) { selected.remove(at: index) } else { selected.append(value) }
        remember()
    }

    private func remember() {
        guard own else { return }
        let channels = selected
        model.profileUpdatePreset(presetId) { $0.channels = channels }
    }
}

/// "#167b80" → Color (share preset tint).
enum ShareProfileColor {
    static func parse(_ hex: String) -> Color {
        let clean = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard clean.count == 6, let value = UInt32(clean, radix: 16) else { return .gray }
        return .hex(value)
    }
}
