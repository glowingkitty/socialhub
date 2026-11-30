// Share your profile: a real QR code (CoreImage) of the same link the web shows, the NFC
// caption, the copyable "socialhub / @handle" link, portrait, shared name, the contact
// channel buttons, "Select what to share" (presets, channels, link) and the
// "<Name> says you have met" request with its Accept / Decline dialog. Swipe left or right
// to switch saved share presets.
//
// Web counterparts: frontend/src/lib/components/ShareProfile.tsx, ShareProfile.css,
// frontend/src/lib/navigation.ts (sectionHref), frontend/src/lib/demo.ts (sharePresets,
// meetingRequests, dismissedMeetingRequests), frontend/src/lib/connection-qr.ts
//
// Guests (no account) see this same panel with the device's connection QR (a fixture until
// the core binding arrives), "Scan this code to connect", "socialhub / @username", the person
// glyph without a verified tick, and no contact buttons, "Select what to share" or request.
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
    /// The profile being shared (yours by default).
    var personId = "me"

    @State private var presetId = "default"
    @State private var channel = ""
    @State private var status = ""
    @State private var settingsOpen = false
    @State private var requestOpen = false
    /// Requests answered or declined on this visit (web `dismissedMeetingRequests`).
    @State private var dismissed: Set<String> = []
    @State private var qr: CGImage?
    /// Live codes shown on this visit (the QR's accessibility value; UI tests wait for a refresh).
    @State private var codeCount = 0

    static let requesterId = "jonas"

    private var person: Person { model.person(personId) ?? model.state.me }
    private var own: Bool { personId == "me" }
    /// The device's connection code instead of the demo profile link (web `live`): a guest's,
    /// and in live mode an account's too.
    private var live: Bool { own && (model.guest.active || model.guest.isLive) }
    private var preset: SharePreset? {
        model.state.sharePresets.first { $0.id == presetId } ?? model.state.sharePresets.first
    }
    private var shareURL: String {
        live ? model.guest.connectionQRText
            : ProfileShare.url(personId: personId, palette: model.settings.palette, preset: own ? preset : nil)
    }

    var body: some View {
        GeometryReader { proxy in
            let inPane = proxy.frame(in: .global).minX > 200
            let height = max(proxy.size.height, 760)
            ScrollView {
                canvas(width: proxy.size.width, height: height, wide: inPane)
            }
            .scrollDisabled(proxy.size.height >= 760)
            .scrollIndicators(.hidden)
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
        .overlay { dialogs }
        .animation(Motion.fade, value: settingsOpen)
        .animation(Motion.fade, value: requestOpen)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share-profile-page")
    }

    // MARK: Canvas (web absolute positions)

    private func canvas(width: CGFloat, height: CGFloat, wide: Bool) -> some View {
        let methods = live ? [] : ProfileShare.contactMethods(for: person, preset: own ? preset : nil)
        let topCircle: CGSize = wide ? CGSize(width: max(1967, width * 1.8427), height: 1566) : CGSize(width: 587, height: 587)
        let topCircleTop: CGFloat = wide ? -1101 : -98
        let bottomTop: CGFloat = height - (wide ? 90 : 74)
        return ZStack(alignment: .top) {
            ZStack {
                Ellipse().fill(presetSurface)
                    .frame(width: topCircle.width, height: topCircle.height)
                    .position(x: width / 2, y: topCircleTop + topCircle.height / 2)
                Circle().fill(theme.surfaceStrong)
                    .frame(width: 587, height: 587)
                    .position(x: width / 2, y: bottomTop + 293.5)
            }
            .accessibilityHidden(true)

            backLink
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, wide ? 24 : 20)
                .offset(y: wide ? 21 : 22)

            qrBlock.offset(y: wide ? 51 : 71)

            portrait.offset(y: wide ? 391 : 397)

            Text(live ? person.name : ProfileShare.displayName(for: person, preset: own ? preset : nil))
                .font(.lexend(25, .bold))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity)
                .offset(y: 589)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("share-name")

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
            .offset(y: wide ? 664 : 630)

            Group {
                if let value = methods.first(where: { $0.name == channel })?.value {
                    Text(value)
                        .font(.lexend(12))
                        .foregroundStyle(theme.accent)
                        .offset(y: wide ? 716 : 681)
                        .accessibilityIdentifier("share-channel-value")
                }

                if !live {
                    Button { settingsOpen = true } label: {
                        Text("Select what to share")
                            .font(.lexend(12, .bold))
                            .foregroundStyle(theme.ink)
                            .frame(minHeight: 28)
                    }
                    .buttonStyle(.pressable)
                    .offset(y: wide ? 740 : 701)
                    .accessibilityHint(own ? "Swipe left or right to switch saved profiles" : "")
                    .accessibilityIdentifier("share-select")
                }

                if !status.isEmpty && !settingsOpen {
                    Text(status)
                        .font(.lexend(11.2))
                        .foregroundStyle(theme.accent)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                        .offset(y: wide ? 775 : 731)
                        .accessibilityIdentifier("share-status")
                }
            }

            if !live, let requester = requester {
                meetingRequest(requester)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, wide ? 24 : 8)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(swipe)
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

    private var qrBlock: some View {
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
                        .frame(width: 230, height: 230)
                } else {
                    Text(model.guest.live?.connectionCodeError ?? "Preparing QR code…")
                        .font(.lexend(12)).foregroundStyle(Color.hex(0x222222))
                        .multilineTextAlignment(.center)
                        .padding(16)
                }
            }
            .frame(width: 236, height: 236)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(qr == nil ? "Preparing QR code…"
                                : live ? "Your SocialHub connection QR code" : "QR code opening the displayed sample SocialHub profile")
            .accessibilityValue(live && model.guest.isLive && qr != nil ? "Code \(codeCount)" : "")
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier(qr == nil ? "share-qr-loading" : "share-qr")
            if live {
                Text(person.handle.isEmpty ? "socialhub" : "socialhub / @\(person.handle)")
                    .font(.lexend(12, .bold))
                    .foregroundStyle(theme.ink)
                    .frame(minHeight: 18)
                    .padding(.top, 8)
                    .accessibilityIdentifier("share-connection-name")
            } else {
                Button(action: copy) {
                    Text("socialhub / @\(person.handle)")
                        .font(.lexend(12, .bold))
                        .foregroundStyle(theme.ink)
                        .frame(minHeight: 18)
                }
                .buttonStyle(.pressable)
                .padding(.top, 8)
                .accessibilityLabel("Copy profile link")
                .accessibilityIdentifier("share-copy-link")
            }
        }
        .frame(width: 236)
    }

    @ViewBuilder private var portrait: some View {
        if person.avatar.isEmpty, GeneratedAvatars.shows(person.id) {
            // No profile photo: the generated avatar of this identity (web ShareProfile avatarSrc).
            GeneratedAvatarView(personId: person.id, size: 170)
                .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(person.name)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("share-portrait-generated")
        } else if person.avatar.isEmpty {
            // No identity yet: the person glyph in the same round portrait, without the tick.
            PersonGlyphCircle(size: 170, inset: 0.18)
                .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(person.name)
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("share-portrait-glyph")
        } else {
            photoPortrait
        }
    }

    private var photoPortrait: some View {
        PersonPhotoFill(person: person)
            .frame(width: 170, height: 170)
            .clipShape(Circle())
            .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 3)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(person.name)
    }

    // MARK: Meeting request

    private var requester: Person? {
        guard !dismissed.contains(Self.requesterId), let person = model.person(Self.requesterId), !person.connected else { return nil }
        return person
    }

    private func meetingRequest(_ requester: Person) -> some View {
        let first = ProfileInfo.firstName(requester.name)
        return Button { requestOpen = true } label: {
            HStack(spacing: 11) {
                PersonPhoto(person: requester, size: 29)
                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(first) says you have met").font(.lexend(12, .bold))
                    Text("Tap or swipe up to respond").font(.lexend(12, .bold)).lineSpacing(0)
                }
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .fixedSize()
            }
            .frame(minHeight: 36)
        }
        .buttonStyle(.pressable)
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height < -35 { requestOpen = true }
        })
        .accessibilityLabel("\(first) says you have met. Respond to request")
        .accessibilityIdentifier("share-meeting-request")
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
            status = "Profile link copied."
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
        } else if requestOpen, let requester = model.person(Self.requesterId) {
            ProfileDialog(label: "Respond to meeting request", closeLabel: "Close meeting request",
                          onClose: { requestOpen = false }) {
                PersonPhoto(person: requester, size: 85)
                    .frame(maxWidth: .infinity)
                Text("\(ProfileInfo.firstName(requester.name)) says you have met")
                    .font(.lexend(20, .bold)).foregroundStyle(theme.ink).padding(.trailing, 25)
                Text("“We met at the repair café. It was lovely talking about your project!”")
                    .font(.lexend(14.4)).foregroundStyle(theme.muted)
                ProfileButton(title: "Accept connection", kind: .primary, identifier: "share-accept") {
                    Haptics.success()
                    model.profileAcceptMeetingRequest(from: requester.id)
                    dismissed.insert(requester.id)
                    requestOpen = false
                    status = "Connection accepted."
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ProfileButton(title: "Decline", kind: .outline, identifier: "share-decline") {
                    dismissed.insert(requester.id)
                    requestOpen = false
                }
            }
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
