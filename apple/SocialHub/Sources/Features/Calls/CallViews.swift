// The call layer (docs/specs/calls.md): the full-screen call view (voice or video, the shared
// screen at full size with pinch to zoom), the incoming sheet, the chat header's voice and video
// buttons, the compact header control and the top pill of a minimised call, the chat list's
// indicator, the history line and the "Always relay calls" setting. Same states, wording and
// controls as the web.
//
// Web counterparts: frontend/src/lib/components/CallScreen.tsx, CallScreen.css, CallVideo.tsx,
// CallPill.tsx, CallLayer.tsx, CallLine.tsx, CallRelaySetting.tsx, CallIcons.tsx,
// frontend/src/lib/pages/ChatsPage.tsx (.chat-calls), ChatListItem.tsx (.row-call)
import SwiftUI
import SocialHubKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif
import LiveKitWebRTC

private let declineRed = Color(red: 0.851, green: 0.212, blue: 0.212)
private let acceptGreen = Color(red: 0.122, green: 0.616, blue: 0.333)
private let pillDark = Color(red: 0.114, green: 0.114, blue: 0.122)

/// Above every section (AppShell): the current call full screen or the incoming sheet; the top
/// pill while it is minimised and its chat is not on screen.
struct CallLayer: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Group {
            // An ended call has no screen: it closes at once and the teardown runs behind it.
            if let calls = model.calls, let call = calls.current, call.phase != .ended || call.ended?.isNetwork == true {
                if calls.minimized {
                    CallPillView()
                } else if call.group != nil {
                    GroupCallScreenView(call: call, calls: calls)
                } else {
                    CallScreenView(call: call, calls: calls, partner: model.person(call.personId))
                }
            }
        }
        // Call sounds (CallTonePlayer.swift): ringback, connect chime, end tones; the Mac and the
        // demo also ring for incoming calls (iPhone and iPad ring through CallKit).
        .onChange(of: model.calls?.current) { old, new in
            CallTonePlayer.shared.update(from: old, to: new, systemRings: Self.systemRings(model.calls))
            if let new, new.phase == .ended, new.ended?.isNetwork != true { model.callEnded(new) }
        }
    }

    private static func systemRings(_ calls: (any CallSurface)?) -> Bool {
        #if os(iOS)
        return calls is CallEngine
        #else
        return false
        #endif
    }
}

// MARK: - Video

#if os(iOS)
typealias CallPlatformViewRepresentable = UIViewRepresentable
#else
typealias CallPlatformViewRepresentable = NSViewRepresentable
#endif

/// A WebRTC video track drawn with Metal (`RTCMTLVideoView`); `fill` crops like a camera, otherwise
/// the whole frame shows (a shared screen).
struct CallTrackView: CallPlatformViewRepresentable {
    let track: LKRTCVideoTrack?
    var fill = true
    var mirrored = false
    #if os(iOS)
    func makeUIView(context: Context) -> LKRTCMTLVideoView {
        let view = LKRTCMTLVideoView(frame: .zero)
        view.videoContentMode = fill ? .scaleAspectFill : .scaleAspectFit
        return view
    }
    func updateUIView(_ view: LKRTCMTLVideoView, context: Context) {
        view.videoContentMode = fill ? .scaleAspectFill : .scaleAspectFit
        view.transform = mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        swap(view, context.coordinator)
    }
    #else
    // The Mac uses the same Metal view (an NSView there; the older NSVideoView isn't in the build).
    func makeNSView(context: Context) -> LKRTCMTLVideoView { LKRTCMTLVideoView(frame: .zero) }
    func updateNSView(_ view: LKRTCMTLVideoView, context: Context) { swap(view, context.coordinator) }
    #endif
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var track: LKRTCVideoTrack? }
    private func swap(_ renderer: LKRTCVideoRenderer, _ c: Coordinator) {
        guard c.track !== track else { return }
        c.track?.remove(renderer)
        track?.add(renderer)
        c.track = track
    }
}

/// The demo's generated video (no camera): the person's initial on a drifting gradient.
private struct DemoVideoView: View {
    let name: String
    var seed = 0
    private var colors: [Color] {
        [[Color(red: 0.68, green: 0.32, blue: 0.21), Color(red: 0.9, green: 0.65, blue: 0.49)],
         [Color(red: 0.09, green: 0.48, blue: 0.5), Color(red: 0.62, green: 0.83, blue: 0.81)],
         [Color(red: 0.42, green: 0.36, blue: 0.65), Color(red: 0.85, green: 0.8, blue: 0.95)]][seed % 3]
    }
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                RadialGradient(colors: [colors[1], colors[0]], center: UnitPoint(x: 0.5 + cos(t * 0.4) * 0.25, y: 0.5 + sin(t * 0.3) * 0.2),
                               startRadius: 20, endRadius: 520)
                Text(String(name.prefix(1)).uppercased()).font(.system(size: 120, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
            }
        }
    }
}

/// The demo's shared screen: a simple document (headings, lines, bars), readable when zoomed.
private struct DemoScreenView: View {
    let title: String
    var body: some View {
        ZStack {
            Color(red: 0.96, green: 0.95, blue: 0.93)
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 28, weight: .bold))
                ForEach(["Plan for Saturday: meet at the bakery at 10,", "walk along the river to the market,", // i18n-ignore: demo shared-screen content
                         "lunch at the long table near the fountain,", "and the photo walk in the old town afterwards."], id: \.self) { // i18n-ignore: demo content
                    Text($0).font(.system(size: 14))
                }
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach([0.5, 0.8, 0.35, 0.65, 0.9], id: \.self) { h in
                        RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.85, green: 0.72, blue: 0.65)).frame(width: 30, height: 120 * h)
                    }
                }
                .padding(.top, 12)
                Text(verbatim: "Small print stays readable: pinch or use the + button.").font(.system(size: 10)).foregroundStyle(.secondary) // i18n-ignore: demo shared-screen content
            }
            .foregroundStyle(Color(white: 0.17))
            .padding(28)
            .background(Color.white)
            .aspectRatio(16 / 10, contentMode: .fit)
            .padding(12)
        }
    }
}

/// A shared screen at full size: pinch (or the trackpad), drag to pan when zoomed, double-tap to
/// toggle 2.5×, and the + / − / fit buttons (web `ZoomableScreen`).
private struct ZoomableScreenView<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @State private var scale: CGFloat = 1
    @State private var base: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var drag: CGSize = .zero
    private func set(_ value: CGFloat) {
        scale = min(5, max(1, value))
        base = scale
        if scale == 1 { offset = .zero }
    }
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            content
                .scaleEffect(scale)
                .offset(x: offset.width + drag.width, y: offset.height + drag.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .contentShape(Rectangle())
                .gesture(MagnifyGesture().onChanged { scale = min(5, max(1, base * $0.magnification)) }.onEnded { _ in set(scale) })
                .simultaneousGesture(DragGesture().onChanged { if scale > 1 { drag = $0.translation } }.onEnded { _ in
                    offset.width += drag.width; offset.height += drag.height; drag = .zero
                })
                .onTapGesture(count: 2) { set(scale > 1 ? 1 : 2.5) }
                .accessibilityElement()
                .accessibilityLabel(L10n.Calls.a11ySharedScreenShort(name: title, percent: Int(scale * 100)))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: set(scale * 1.5)
                    case .decrement: set(scale / 1.5)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("call-shared-screen")
            VStack(spacing: 6) {
                zoomButton("plus.magnifyingglass", L10n.Calls.a11yZoomIn, disabled: scale >= 5) { set(scale * 1.5) }
                zoomButton("minus.magnifyingglass", L10n.Calls.a11yZoomOut, disabled: scale <= 1) { set(scale / 1.5) }
                zoomButton("arrow.down.right.and.arrow.up.left", L10n.Calls.a11yZoomFit, disabled: scale == 1) { set(1) }
            }
            .padding(.trailing, 12)
            .padding(.bottom, 150)
        }
    }
    private func zoomButton(_ symbol: String, _ label: String, disabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.55)))
        }
        .buttonStyle(.pressable)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
    }
}

// MARK: - Call screen

struct CallScreenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    /// A phone on its side: smaller photo and camera tiles so everything fits (web landscape.css).
    @Environment(\.screenLayout) private var screen
    let call: CallView
    let calls: any CallSurface
    let partner: Person?
    @AccessibilityFocusState private var focusPrimary: Bool
    /// The security code, hidden until ••• → Verify encryption (owner, 30 Nov 2026; web `CallScreen`).
    @State private var verifying = false

    private var media: WebRTCCallMedia? { (calls as? CallEngine)?.currentMedia as? WebRTCCallMedia }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = CallText.status(call, now: context.date)
            Group {
                if call.phase == .incoming { incoming } else { full(status) }
            }
        }
        .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        // The keyboard never shows over the call (owner, 13 Dec 2026): it stayed open over the
        // controls when returning from the chat. Shown, started or answered: it goes away.
        .onAppear { callShown() }
        .onChange(of: call.phase) { _, _ in callShown() }
        .overlay { if CallAudioProbe.enabled, call.phase == .active, let media { CallAudioProbe(media: media) } }
    }

    /// Shown, ringing in, started or answered: no keyboard over the call, and a voice message
    /// being recorded pauses (owner, 13 Dec 2026; the Mac and the demo have no CallKit).
    private func callShown() {
        dismissKeyboardForCall()
        if call.phase == .incoming || call.phase == .calling { model.voice.pauseForCall() }
    }

    private func accept(video: Bool) {
        // A voice message being recorded pauses and keeps its draft (VoiceSession).
        model.voice.pauseForCall()
        Task { await calls.accept(video: video) }
    }

    private func avatar(_ size: CGFloat) -> some View {
        Group {
            if let partner { PersonPhoto(person: partner, size: size) } else { Avatar(path: nil, size: size) }
        }
        .clipShape(Circle())
        .modifier(CallPulse(active: !reduced && (call.phase == .calling || call.phase == .ringing || call.phase == .incoming)))
    }

    // MARK: incoming

    /// "End-to-end encrypted video call" (web `calls.incomingKind…`).
    private func incomingKind(video: Bool, postQuantum: Bool) -> String {
        if video { return postQuantum ? L10n.Calls.incomingKindVideoPq : L10n.Calls.incomingKindVideo }
        return postQuantum ? L10n.Calls.incomingKindVoicePq : L10n.Calls.incomingKindVoice
    }
    private var incoming: some View {
        let video = call.media == .video
        return ZStack(alignment: .bottom) {
            theme.page.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 8) {
                avatar(96)
                Text(call.title).font(.lexend(28, .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                Label { Text(incomingKind(video: video, postQuantum: call.postQuantum == true)) } icon: { Image(systemName: "lock") }
                    .font(.lexend(14)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("call-incoming-kind")
                    .accessibilityValue(EncryptionLabel.state(postQuantum: call.postQuantum))
                HStack(spacing: 40) {
                    RoundCallButton(label: L10n.Calls.decline, systemImage: "phone.down.fill", fill: declineRed, ink: .white,
                                    accessibility: L10n.Calls.a11yDeclineFrom(name: call.title)) { Task { await calls.decline() } }
                        .accessibilityIdentifier("call-decline")
                    RoundCallButton(label: L10n.Calls.accept, systemImage: video ? "video.fill" : "phone.fill", fill: acceptGreen, ink: .white,
                                    accessibility: video ? L10n.Calls.a11yAcceptVideoFrom(name: call.title) : L10n.Calls.a11yAcceptFrom(name: call.title)) { accept(video: true) }
                        .accessibilityIdentifier("call-accept")
                        .accessibilityFocused($focusPrimary)
                }
                .padding(.top, 16)
                if video {
                    Button { accept(video: false) } label: {
                        Text(L10n.Calls.answerWithoutVideo).font(.lexend(14)).foregroundStyle(theme.ink)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .padding(.top, 10)
                    .accessibilityIdentifier("call-accept-voice")
                }
            }
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 24)
            .frame(maxWidth: 420)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(theme.line))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            .padding(16)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("call-incoming")
        }
        .onAppear { focusPrimary = true }
    }

    // MARK: full screen

    @ViewBuilder private var stage: some View {
        let _ = calls.mediaRevision
        if call.remoteScreen {
            ZoomableScreenView(title: call.title) {
                if call.demo { DemoScreenView(title: "\(call.title)’s weekend plan") /* i18n-ignore: demo shared-screen content */ } else { CallTrackView(track: media?.remoteScreenTrack, fill: false) }
            }
        } else if call.remoteCamera {
            Group {
                if call.demo { DemoVideoView(name: call.title, seed: 1) } else { CallTrackView(track: media?.remoteCameraTrack) }
            }
            // Same name as the web's video ("Lena’s camera").
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Calls.a11yRemoteCamera(name: call.title))
            .accessibilityIdentifier("call-remote-camera")
        } else {
            // No picture from the other side: the backdrop stays plain and their photo sits in the
            // layout's centre area above the controls (`centre`), never behind them (owner, 13 Dec 2026).
            Color.clear
        }
    }

    /// The flexible area between the name and the controls. In a video call without the other
    /// side's picture it holds their photo, as large as fits (up to 160 pt) so nothing overlaps
    /// the controls or the lines under them at any size.
    @ViewBuilder private func centre(video: Bool) -> some View {
        if video, !call.remoteCamera, !call.remoteScreen {
            GeometryReader { geo in
                let side = min(screen.shortLandscape ? 96 : 160, geo.size.width, geo.size.height - 16)
                if side >= 48 { avatar(side).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .frame(minHeight: 0)
            .accessibilityIdentifier("call-centre-avatar")
        } else {
            Spacer(minLength: 0)
        }
    }

    private func full(_ status: String) -> some View {
        let ended = call.phase == .ended
        let video = call.videoLayout
        let ink: Color = video ? .white : theme.ink
        let muted: Color = video ? .white.opacity(0.78) : theme.muted
        return ZStack {
            if video {
                Color(red: 0.05, green: 0.05, blue: 0.06).ignoresSafeArea()
                #if os(iOS)
                // Picture in Picture when the person leaves the app (CallPictureInPicture.swift).
                if !call.demo, call.phase == .active {
                    CallPiPSource(track: call.remoteScreen ? media?.remoteScreenTrack : call.remoteCamera ? media?.remoteCameraTrack : nil,
                                  name: call.title, fill: !call.remoteScreen, engine: calls as? CallEngine)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                #endif
                stage.ignoresSafeArea()
                VStack {
                    LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).frame(height: 160)
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 220)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            } else {
                ZStack {
                    theme.page
                    RadialGradient(colors: [theme.accentSoft, .clear], center: .top, startRadius: 0, endRadius: 520)
                }
                .ignoresSafeArea()
            }
            VStack(spacing: 16) {
                HStack {
                    if !ended {
                        Button { calls.minimize() } label: {
                            Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surface))
                                .overlay(Circle().strokeBorder(theme.line))
                        }
                        .buttonStyle(.pressable)
                        .foregroundStyle(theme.ink)
                        .accessibilityLabel(L10n.Calls.a11yMinimize)
                        .accessibilityIdentifier("call-minimize")
                    } else { Color.clear.frame(width: 44, height: 44) }
                    Spacer()
                    Label { Text(EncryptionLabel.label(postQuantum: call.postQuantum)) } icon: { Image(systemName: "lock") }.font(.lexend(14)).foregroundStyle(muted)
                        .accessibilityLabel(EncryptionLabel.sentence(.call, postQuantum: call.postQuantum))
                        .accessibilityIdentifier("call-encryption")
                        .accessibilityValue(EncryptionLabel.state(postQuantum: call.postQuantum))
                    Spacer()
                    if !ended, call.code != nil {
                        CallOptionsMenu(verifying: $verifying).equatable()
                    } else { Color.clear.frame(width: 44, height: 44) }
                }
                if call.screen, !ended {
                    HStack(spacing: 8) {
                        Circle().fill(.white).frame(width: 8, height: 8)
                        Text(CallText.sharing).font(.lexend(14, .semibold))
                        Button(L10n.Calls.stopSharing) { Task { await calls.setScreen(false) } }
                            .font(.lexend(13))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(.white)).foregroundStyle(declineRed)
                            .buttonStyle(.pressableFlat)
                            .accessibilityIdentifier("call-stop-sharing")
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6)
                    .background(Capsule().fill(declineRed))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("call-sharing")
                }
                VStack(spacing: video ? 2 : 8) {
                    if !video { avatar(screen.shortLandscape ? 84 : 128) }
                    Text(call.title).font(.lexend(video ? 20 : screen.shortLandscape ? 22 : 28, .bold)).foregroundStyle(ink).multilineTextAlignment(.center)
                        .padding(.top, video ? 0 : 8)
                    Text(call.remoteMuted && call.phase == .active ? L10n.Calls.statusMuted(status: status) : status)
                        .font(.lexend(18)).monospacedDigit().foregroundStyle(muted)
                        .accessibilityIdentifier("call-status")
                        .accessibilityAddTraits(.updatesFrequently)
                    if call.phase == .active, call.relayed == true {
                        Label { Text(CallText.relayed) } icon: { Image(systemName: "point.3.connected.trianglepath.dotted") }
                            .font(.lexend(13)).foregroundStyle(muted)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(video ? Color.black.opacity(0.35) : theme.surfaceSoft))
                            .accessibilityIdentifier("call-relayed")
                    }
                }
                .shadow(color: video ? .black.opacity(0.5) : .clear, radius: 4)
                centre(video: video)
                if verifying, let code = call.code, !ended {
                    VStack(spacing: 6) {
                        Text(CallText.verify).font(.lexend(15, .semibold)).foregroundStyle(video ? .white : theme.ink)
                            .accessibilityHidden(true)
                        Text(EncryptionLabel.sentence(.call, postQuantum: call.postQuantum)).font(.lexend(14))
                            .foregroundStyle(video ? .white : theme.muted).multilineTextAlignment(.center)
                            .accessibilityIdentifier("call-verify-encryption")
                        HStack(spacing: 14) { ForEach(Array(code.emoji.enumerated()), id: \.offset) { Text($0.element).font(.system(size: video ? 22 : 32)) } }
                            .accessibilityHidden(true)
                        Text(CallText.compare(call.title)).font(.lexend(14)).foregroundStyle(video ? .white : theme.muted)
                            .multilineTextAlignment(.center)
                        Button(L10n.Common.done) { verifying = false }
                            .font(.lexend(14)).foregroundStyle(theme.ink)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Capsule().fill(theme.surfaceSoft))
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("call-verify-done")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: 360)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(video ? Color.black.opacity(0.45) : theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(video ? Color.white.opacity(0.2) : theme.line))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(CallText.codeLabel(code))
                    .accessibilityIdentifier("call-code")
                    #if os(macOS)
                    .onExitCommand { verifying = false }
                    #endif
                }
                // Call transcription: the consent prompt or the status line (CallTranscriptionViews.swift).
                CallTranscribeArea(call: call, calls: calls, video: video)
                controls(ended: ended, video: video)
                if !ended, call.videoAllowed, !calls.supportsScreenShare, call.phase == .active {
                    Text(CallText.shareOnComputer).font(.lexend(13)).foregroundStyle(muted)
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, screen.shortLandscape ? 12 : 28)
            if call.camera, !ended {
                Group {
                    if call.demo { DemoVideoView(name: L10n.Calls.you, seed: call.facing == .front ? 2 : 0) }
                    else { CallTrackView(track: media?.localCameraTrack, mirrored: call.facing == .front) }
                }
                .frame(width: screen.shortLandscape ? 160 : 112, height: screen.shortLandscape ? 110 : 150)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.65), lineWidth: 2))
                .shadow(color: .black.opacity(0.35), radius: 9, y: 6)
                .padding(.top, screen.shortLandscape ? 64 : 132).padding(.trailing, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .accessibilityLabel(L10n.Calls.a11yYourCamera)
                .accessibilityIdentifier("call-preview")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(L10n.Calls.a11yCallWith(name: call.title))
        .accessibilityIdentifier("call-screen")
        .onAppear { focusPrimary = true }
    }

    @ViewBuilder private func controls(ended: Bool, video: Bool) -> some View {
        if let offer = model.leaveMessages.offer(call) {
            LeaveMessageButton(kind: offer) { model.leaveMessage(call) }
        }
        callButtons(ended: ended, video: video)
    }

    @ViewBuilder private func callButtons(ended: Bool, video: Bool) -> some View {
        let size: CGFloat = video ? 56 : 68
        let labelInk: Color? = video ? .white : nil
        HStack(spacing: video ? 14 : 28) {
            if ended {
                RoundCallButton(label: L10n.Common.close, systemImage: "xmark", fill: theme.surface, ink: theme.ink, accessibility: L10n.Common.close, size: size) { calls.dismiss() }
            } else {
                RoundCallButton(label: call.muted ? L10n.Calls.unmute : L10n.Calls.mute, systemImage: call.muted ? "mic.slash.fill" : "mic",
                                fill: call.muted ? theme.ink : theme.surface, ink: call.muted ? theme.page : theme.ink,
                                accessibility: call.muted ? L10n.Calls.unmute : L10n.Calls.mute, size: size, labelInk: labelInk) { calls.toggleMute() }
                    .accessibilityAddTraits(call.muted ? [.isToggle, .isSelected] : [.isToggle])
                    .accessibilityIdentifier("call-mute")
                if call.videoAllowed {
                    RoundCallButton(label: L10n.Calls.camera, systemImage: call.camera ? "video" : "video.slash",
                                    fill: call.camera ? theme.surface : theme.ink, ink: call.camera ? theme.ink : theme.page,
                                    accessibility: call.camera ? L10n.Calls.a11yCameraOff : L10n.Calls.a11yCameraOn, size: size, labelInk: labelInk) {
                        model.toggleCallCamera(call, using: calls)
                    }
                    .accessibilityIdentifier("call-camera")
                }
                if call.camera && call.canSwitch {
                    RoundCallButton(label: L10n.Calls.flip, systemImage: "arrow.triangle.2.circlepath.camera", fill: theme.surface, ink: theme.ink,
                                    accessibility: L10n.Calls.a11ySwitchCamera, size: size, labelInk: labelInk) { Task { await calls.switchCamera() } }
                        .accessibilityIdentifier("call-flip")
                }
                if call.videoAllowed && call.phase == .active && calls.supportsScreenShare {
                    RoundCallButton(label: L10n.Calls.shareScreen, systemImage: "rectangle.on.rectangle", fill: call.screen ? theme.ink : theme.surface,
                                    ink: call.screen ? theme.page : theme.ink,
                                    accessibility: call.screen ? L10n.Calls.a11yStopScreen : L10n.Calls.a11yShareScreen, size: size, labelInk: labelInk) {
                        Task { await calls.setScreen(!call.screen) }
                    }
                    .accessibilityIdentifier("call-share")
                }
                if call.phase == .active, call.transcribe != nil {
                    CallTranscribeToggle(call: call, calls: calls, size: size, labelInk: labelInk)
                }
                RoundCallButton(label: L10n.Calls.endShort, systemImage: "phone.down.fill", fill: declineRed, ink: .white,
                                accessibility: L10n.Calls.endCall, size: size, labelInk: labelInk) { Task { await calls.hangUp() } }
                    .accessibilityIdentifier("call-end")
                    .accessibilityFocused($focusPrimary)
            }
        }
    }
}

/// "Leave a voice message" / "Leave a video message" on an unanswered outgoing call (FaceTime;
/// LeaveMessage.swift; web `.call-leave-message`): an accent pill above the call buttons.
struct LeaveMessageButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let kind: LeaveMessageKind
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: kind == .video ? "video.fill" : "mic.fill").font(.system(size: 17, weight: .semibold))
                Text(kind == .video ? L10n.Calls.recordVideoMessage : L10n.Calls.leaveVoiceMessage)
                    .font(.lexend(15, .semibold))
            }
            .foregroundStyle(theme.inverse)
            .padding(.horizontal, 20).frame(minHeight: 44)
            .background(Capsule().fill(theme.accent))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 10)
        .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .accessibilityIdentifier("call-leave-message")
        .accessibilityValue(kind.rawValue)
    }
}

/// The compact prompt in the chat after an unanswered or cancelled outgoing call (the call screen
/// is already gone): one pill to open the chat's recorder, ✕ to dismiss. Web `.call-leave-prompt`.
struct LeaveMessagePrompt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let chatId: String
    var body: some View {
        if let offer = model.leaveOffer, offer.chatId == chatId {
            HStack(spacing: 8) {
                Button { model.leaveMessage(chatId: chatId, kind: offer.kind) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: offer.kind == .video ? "video.fill" : "mic.fill").font(.system(size: 15, weight: .semibold))
                        Text(offer.kind == .video ? L10n.Calls.recordVideoMessage : L10n.Calls.leaveVoiceMessage)
                            .font(.lexend(14, .semibold))
                    }
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("call-leave-message")
                Button { model.leaveOffer = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.muted)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("call-leave-message-dismiss")
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
        }
    }
}

private struct CallPulse: ViewModifier {
    let active: Bool
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .background(Circle().stroke(Color.accentColor.opacity(on ? 0 : 0.45), lineWidth: on ? 16 : 0).scaleEffect(on ? 1.25 : 1))
            .onAppear {
                guard active else { return }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: false)) { on = true }
            }
    }
}

/// The call screens' ••• menu. The screen around it is rebuilt every second for the running time;
/// a menu rebuilt under a finger drops the tap (Tier 1 run 51809825035), so this view never changes
/// with it: it only sets `verifying`.
struct CallOptionsMenu: View, Equatable {
    @Environment(\.theme) private var theme
    @Binding var verifying: Bool

    nonisolated static func == (_: Self, _: Self) -> Bool { true }

    var body: some View {
        Menu {
            Button { verifying = true } label: { Label(CallText.verify, systemImage: "lock") }
                .accessibilityIdentifier("call-verify")
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surface))
                .overlay(Circle().strokeBorder(theme.line))
        }
        .menuStyle(.button)
        .buttonStyle(.pressable)
        .foregroundStyle(theme.ink)
        .accessibilityLabel(L10n.Calls.a11yOptions)
        .accessibilityIdentifier("call-options")
    }
}

struct RoundCallButton: View {
    @Environment(\.theme) private var theme
    let label: String
    let systemImage: String
    let fill: Color
    let ink: Color
    let accessibility: String
    var size: CGFloat = 68
    var labelInk: Color? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage).font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(width: size, height: size)
                    .background(Circle().fill(fill))
                    .overlay(Circle().strokeBorder(theme.line))
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                Text(label).font(.lexend(14)).foregroundStyle(labelInk ?? theme.ink)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(accessibility)
    }
}

// MARK: - Minimised call: header control, top pill, list indicator

/// The voice and video call buttons at the end of a one-to-one chat's header (web `.chat-calls`);
/// while this chat's call is minimised, the compact control with the running time and end call.
struct ChatCallButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let conversation: Conversation
    /// While a press is held: the button fills and shows the camera (web `.chat-call.held`).
    @State private var held = false
    var body: some View {
        if let calls = model.calls, let call = calls.minimizedCall, call.chatId == conversation.id {
            CallHeaderControl(call: call, calls: calls)
        } else if conversation.group == nil, let reason = CallMet.lockedReason(conversation) {
            // Not met yet (owner, 6 Dec 2026; web `ChatCallButton` `lockedReason`). Group chats are
            // never locked: every member may call the group (docs/specs/calls.md "Group calls").
            LockedChatCallButton(name: conversation.title, reason: reason)
        } else {
            // One button (owner, 5 Dec 2026, like Telegram; web `ChatCallButton`): a tap starts a
            // voice call, press and hold starts a video call at once with a haptic tick. The camera
            // can still be switched on inside a voice call. On the Mac a right-click offers it too.
            let busy = model.calls?.current.map { $0.phase != .ended } ?? false
            let refined = RefinedDesign.isOn
            Group {
                if refined {
                    RefinedIcon(held ? .video : .phone, size: 20)
                } else {
                    Image(systemName: held ? "video.fill" : "phone.fill").font(.system(size: 17))
                }
            }
                .foregroundStyle(held ? theme.inverse : refined ? theme.ink : theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(held ? theme.accent : refined ? theme.surfaceStrong : theme.surface))
                .overlay(Circle().strokeBorder(refined ? .clear : theme.line))
                .shadow(color: refined ? .clear : .black.opacity(0.12), radius: 4, y: 2)
                .scaleEffect(held ? 1.08 : 1)
                .animation(.easeOut(duration: 0.14), value: held)
                .contentShape(Circle())
                .onTapGesture { if !busy { model.startCall(conversation.id, media: .audio) } }
                .onLongPressGesture(minimumDuration: ChatCallHold.seconds, maximumDistance: 12) {
                    guard !busy else { return }
                    held = false
                    Haptics.like()
                    model.startCall(conversation.id, media: .video)
                } onPressingChanged: { pressing in held = pressing && !busy }
                #if os(macOS)
                .contextMenu {
                    Button { model.startCall(conversation.id, media: .video) } label: {
                        Label(L10n.Calls.videoCall, systemImage: "video")
                    }
                    .disabled(busy)
                }
                #endif
                .opacity(busy ? 0.45 : 1)
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(L10n.Calls.a11yCallPerson(name: conversation.title))
                .accessibilityHint(L10n.Calls.a11yCallButtonHintTouch)
                .accessibilityAction { if !busy { model.startCall(conversation.id, media: .audio) } }
                .accessibilityAction(named: L10n.Calls.videoCall) { if !busy { model.startCall(conversation.id, media: .video) } }
                .accessibilityIdentifier("chat-call")
        }
    }
}

/// The call button for someone not marked as met (docs/specs/calls.md "Who can call whom"): it
/// stays in place with a dimmed icon, starts nothing, and explains why under it for about 3 s
/// after a tap and while a pointer hovers (web `.chat-call-hint`, the composer's locked attach).
struct LockedChatCallButton: View {
    @Environment(\.theme) private var theme
    let name: String
    let reason: String
    @State private var hint = false
    @State private var hovering = false
    var body: some View {
        Button {
            withAnimation(Motion.fade) { hint = true }
            AccessibilityNotification.Announcement(reason).post()
        } label: {
            Group {
                if RefinedDesign.isOn { RefinedIcon(.phone, size: 20) } else { Image(systemName: "phone.fill").font(.system(size: 17)) }
            }
                .foregroundStyle(RefinedDesign.isOn ? theme.ink : theme.accent)
                .opacity(0.45)
                .frame(width: 44, height: 44)
                .background(Circle().fill(theme.surfaceStrong))
                .overlay(Circle().strokeBorder(RefinedDesign.isOn ? .clear : theme.line))
                .shadow(color: RefinedDesign.isOn ? .clear : .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(.pressable)
        .overlay(alignment: .topTrailing) {
            if hint {
                Text(reason)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.inverse)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 240, alignment: .leading)
                    .padding(.vertical, 7).padding(.horizontal, 11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.ink))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                    .offset(y: 50)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("chat-call-hint")
            }
        }
        .zIndex(5)
        .accessibilityLabel(L10n.Calls.a11yCallPerson(name: name))
        .accessibilityValue(L10n.Calls.a11yNotAvailable)
        .accessibilityHint(reason)
        .accessibilityIdentifier("chat-call")
        .onHover { inside in
            hovering = inside
            withAnimation(Motion.fade) { hint = inside }
        }
        .task(id: hint) {
            guard hint else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !hovering else { return }
            withAnimation(Motion.fade) { hint = false }
        }
    }
}

/// In the call's chat while it is minimised: the running time (tap: back to the call) and end call.
/// In the call's chat header while minimised (owner, 13 Dec 2026; web `CallHeaderControl`): one
/// round green button in the call button's place and size (44 pt), a subtle pulsing ring, the
/// running time just below it; it returns to the full-screen call. No end button here: the call
/// screen, CallKit, the lock screen and Picture in Picture end the call. Group chats too.
struct CallHeaderControl: View {
    let call: CallView
    let calls: any CallSurface
    @Environment(\.reducedMotion) private var reduced
    @State private var pulse = false
    private let green = Color(red: 0.12, green: 0.62, blue: 0.28)
    private let ring = Color(red: 0.19, green: 0.82, blue: 0.35)
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = CallText.status(call, now: context.date)
            ZStack {
                Button { calls.restore() } label: {
                    Image(systemName: call.media == .video ? "video.fill" : "phone.fill").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(green))
                        .background(
                            Circle().strokeBorder(calls.transcribing ? Color.accentColor : ring, lineWidth: 2)
                                .scaleEffect(pulse ? 1.45 : 1).opacity(pulse ? 0 : 0.7)
                        )
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(calls.transcribing ? L10n.Calls.a11yReturnTranscribed(status: status) : L10n.Calls.a11yReturn(status: status))
                .accessibilityIdentifier("call-header-time")
            }
            // Below the button, outside its 44 pt, so the header keeps its height and the name its room.
            .overlay(alignment: .bottom) {
                Text(status).font(.lexend(11, .bold)).monospacedDigit().foregroundStyle(green)
                    .fixedSize()
                    .offset(y: 14)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("call-header-timer")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Calls.a11yCallWith(name: call.title))
            .accessibilityIdentifier("call-header-control")
        }
        .onAppear {
            guard !reduced else { return }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

/// Everywhere except the call's chat: a pill centred at the top (between ••• and the share and
/// profile buttons) with a pulsing dot and the running time; tapping it opens the chat.
struct CallPillView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    var body: some View {
        if let calls = model.calls, let call = calls.minimizedCall, !model.isChatOnScreen(call.chatId) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let status = CallText.status(call, now: context.date)
                Button { model.openCallChat(call.chatId) } label: {
                    HStack(spacing: 6) {
                        PulsingDot(color: Color(red: 0.19, green: 0.82, blue: 0.35))
                        Text(status).font(.lexend(12.8, .semibold)).monospacedDigit()
                        Text("· \(call.title)").font(.lexend(12.8)).lineLimit(1)
                        if call.screen {
                            Text(L10n.Calls.pillSharing).font(.lexend(11, .semibold)).padding(.horizontal, 6).padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 6).fill(declineRed))
                        }
                        // The call is being transcribed: the reminder stays while minimised.
                        if calls.transcribing {
                            Text(CallTranscribeText.labelOn).font(.lexend(11, .semibold)).padding(.horizontal, 6).padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor))
                                .accessibilityIdentifier("call-pill-transcribing")
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 10).padding(.trailing, 12)
                    .frame(height: 34)
                    .background(Capsule().fill(pillDark))
                    .shadow(color: .black.opacity(0.22), radius: 7, y: 4)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(calls.transcribing ? L10n.Calls.a11yPillTranscribed(name: call.title, status: status) : L10n.Calls.a11yPill(name: call.title, status: status))

                .accessibilityIdentifier("call-pill")
            }
            .frame(maxWidth: 304)
            .padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
    }
}

private struct PulsingDot: View {
    @Environment(\.reducedMotion) private var reduced
    let color: Color
    @State private var dim = false
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9).opacity(dim ? 0.35 : 1)
            .onAppear {
                guard !reduced else { return }
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { dim = true }
            }
            .accessibilityHidden(true)
    }
}

/// The chat list's sign of a running call (web `.row-call`): a pulsing green phone.
struct ChatRowCallIndicator: View {
    @Environment(\.reducedMotion) private var reduced
    @State private var pulse = false
    var body: some View {
        Image(systemName: "phone.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(acceptGreen))
            .background(Circle().stroke(acceptGreen.opacity(pulse ? 0 : 0.45), lineWidth: pulse ? 6 : 0).scaleEffect(pulse ? 1.4 : 1))
            .onAppear {
                guard !reduced else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
            .accessibilityHidden(true)
            .accessibilityIdentifier("chat-row-call")
    }
}

// MARK: - History and settings

/// Encrypted call history follows incoming and outgoing message alignment (web CallLine).
struct CallLineView: View {
    @Environment(\.theme) private var theme
    let message: Message
    /// In group chats, who started a call you didn't start ("Lena · 14:05"; web `CallLine` `by`).
    var by: String? = nil
    var body: some View {
        let record = message.call
        let outgoing = record?.outgoing == true
        let text = record.map { CallText.line($0) } ?? message.text
        HStack(spacing: 9) {
            Image(systemName: record?.media == "video" ? "video.fill" : "phone.fill")
                .font(.system(size: 16)).foregroundStyle(record?.missed == true ? theme.accent : theme.ink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                Text(record.map { r in r.group == true && !r.outgoing && by != nil ? "\(by!) · \(ChatMessages.sentTime(message))" : CallText.detail(r, time: ChatMessages.sentTime(message)) }
                     ?? CallText.detail(outgoing: outgoing, time: ChatMessages.sentTime(message)))
                    .font(.lexend(11.5)).foregroundStyle(theme.muted)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14).fill(outgoing ? theme.accent.opacity(0.18) : theme.surfaceStrong))
        .frame(maxWidth: .infinity, alignment: outgoing ? .trailing : .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("call-line")
    }
}

/// Settings → Privacy and security (web `CallRelaySetting`).
struct CallRelaySettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let on = model.calls?.alwaysRelay ?? model.alwaysRelayCalls
        VStack(alignment: .leading, spacing: 6) {
            Button { model.setAlwaysRelayCalls(!on) } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(on ? theme.accent : theme.page)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inverse) } }
                        .frame(width: 20, height: 20)
                    Text(CallText.relaySetting).font(.lexend(13.6)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(CallText.relaySetting)
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
            .accessibilityIdentifier("call-always-relay")
            Text(CallText.relayNote).font(.lexend(10.4)).foregroundStyle(theme.muted)
        }
        .padding(.top, 10)
    }
}

#if os(iOS)
/// Settings → Privacy and security (iPhone and iPad only, CallKit): "Show calls in iPhone Recents",
/// off by default like Signal; the note says iOS syncs Recents to iCloud (CallKitController).
struct CallRecentsSettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    private var label: String {
        UIDevice.current.userInterfaceIdiom == .pad ? L10n.Calls.recentsToggleIpad : L10n.Calls.recentsToggleIphone
    }
    var body: some View {
        let on = model.callsInRecents
        VStack(alignment: .leading, spacing: 6) {
            Button { model.setCallsInRecents(!on) } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(on ? theme.accent : theme.page)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(on ? theme.accent : theme.muted, lineWidth: 1.5))
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inverse) } }
                        .frame(width: 20, height: 20)
                    Text(label).font(.lexend(13.6)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(label)
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : [.isToggle])
            .accessibilityIdentifier("calls-in-recents")
            Text(L10n.Calls.recentsNote).font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("calls-in-recents-note")
        }
        .padding(.top, 10)
    }
}
#endif

/// Ends any text editing in the app, so the keyboard does not cover the call screen (web
/// `CallScreen` blurs the focused text field the same way).
@MainActor func dismissKeyboardForCall() {
    #if os(iOS)
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #elseif os(macOS)
    NSApp.keyWindow?.makeFirstResponder(nil)
    #endif
}

/// Live UI test builds only (SH_LIVE_UI_TESTS=1): an invisible element whose value says whether
/// audio flows, "captured=<s> energy=<x> played=<s>", read by LiveCallPairUITests.
struct CallAudioProbe: View {
    static let enabled = ProcessInfo.processInfo.environment["SH_LIVE_UI_TESTS"] == "1"
    let media: WebRTCCallMedia
    @State private var value = ""
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier("call-audio-flow")
            .accessibilityValue(value)
            .task {
                while !Task.isCancelled {
                    let flow = await media.audioFlow()
                    value = String(format: "captured=%.1f energy=%.4f played=%.1f", flow.captured, flow.energy, flow.played) // i18n-ignore: test probe
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}
