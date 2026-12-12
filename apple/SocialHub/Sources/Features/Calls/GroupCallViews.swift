// Group calls (docs/specs/calls.md "Group calls"): the incoming sheet ("Lena is calling the group",
// Join, Join with camera off, or Join with audio when the video seats are full), the call view (a
// grid with a tile per person: camera or picture, name, muted, connecting, a ring while they speak)
// and the chat header's Join button. Up to 3 people share video, up to 6 are in a call. Same states,
// wording and controls as the web.
//
// Web counterparts: frontend/src/lib/components/GroupCallScreen.tsx, GroupCallScreen.css,
// JoinCallButton.tsx
import SwiftUI
import SocialHubKit
import LiveKitWebRTC

private let declineRed = Color(red: 0.851, green: 0.212, blue: 0.212)
private let acceptGreen = Color(red: 0.122, green: 0.616, blue: 0.333)
private let speakingGreen = Color(red: 0.122, green: 0.616, blue: 0.333)

struct GroupCallScreenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let call: CallView
    let calls: any CallSurface
    @AccessibilityFocusState private var focusPrimary: Bool
    @State private var verifying = false
    /// The camera button was pressed while every video seat is taken: say why.
    @State private var seatNote = false

    private var group: GroupCallState { call.group ?? GroupCallState(starterId: "", starterName: "") }
    private var media: WebRTCGroupMedia? { (calls as? CallEngine)?.currentGroupMedia as? WebRTCGroupMedia }
    private var conversation: Conversation? { model.state.conversations.first { $0.id == call.chatId } }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = CallText.status(call, now: context.date)
            Group {
                if call.phase == .incoming { incoming } else { full(status) }
            }
        }
        .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    @ViewBuilder private func groupPhoto(_ size: CGFloat) -> some View {
        if let conversation { GroupAvatar(conversation: conversation, size: size) } else { Avatar(path: nil, size: size) }
    }
    private func face(_ personId: String, _ size: CGFloat) -> some View {
        PersonPhotoOrGlyph(person: model.person(personId), size: size).clipShape(Circle())
    }
    private func accept(video: Bool) {
        guard model.voice.callAllowed() else { return }
        Task { await calls.accept(video: video) }
    }

    // MARK: incoming

    private var incoming: some View {
        let video = call.media == .video
        let audioOnly = video && group.videoFull
        let others = group.participants.filter { !$0.isSelf }
        return ZStack(alignment: .bottom) {
            theme.page.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 8) {
                groupPhoto(96)
                Text(call.title).font(.lexend(28, .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.center)
                Text(GroupCallText.caller(call)).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("group-call-caller")
                Label { Text(GroupCallText.kind(call)) } icon: { Image(systemName: "lock") }
                    .font(.lexend(14)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    .accessibilityIdentifier("call-incoming-kind")
                    .accessibilityValue(EncryptionLabel.state(postQuantum: call.postQuantum))
                if !others.isEmpty {
                    HStack(spacing: 8) {
                        HStack(spacing: -8) {
                            ForEach(others.prefix(4)) { p in
                                face(p.personId, 26).overlay(Circle().strokeBorder(theme.surface, lineWidth: 2))
                            }
                        }
                        .accessibilityHidden(true)
                        Text(GroupCallText.inCall(others.map(\.name))).font(.lexend(14)).foregroundStyle(theme.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
                if audioOnly {
                    Text(GroupCallText.videoFull(group.videoSeats)).font(.lexend(14)).foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 14).fill(theme.surfaceSoft))
                        .padding(.top, 4)
                        .accessibilityIdentifier("group-call-video-full")
                }
                HStack(spacing: 40) {
                    RoundCallButton(label: audioOnly ? L10n.Calls.groupNotNow : L10n.Calls.decline, systemImage: "phone.down.fill", fill: declineRed, ink: .white,
                                    accessibility: audioOnly ? L10n.Calls.groupNotNow : GroupCallText.declineLabel(call.title)) { Task { await calls.decline() } }
                        .accessibilityIdentifier("call-decline")
                    RoundCallButton(label: audioOnly ? L10n.Calls.groupJoinAudio : L10n.Calls.groupJoin, systemImage: video && !audioOnly ? "video.fill" : "phone.fill",
                                    fill: acceptGreen, ink: .white,
                                    accessibility: GroupCallText.joinLabel(call.title, video: video, audioOnly: audioOnly)) { accept(video: true) }
                        .accessibilityIdentifier("call-accept")
                        .accessibilityFocused($focusPrimary)
                }
                .padding(.top, 16)
                if video && !audioOnly {
                    Button { accept(video: false) } label: {
                        Text(L10n.Calls.groupJoinCameraOff).font(.lexend(14)).foregroundStyle(theme.ink)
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
            .accessibilityLabel(call.title)
            .accessibilityIdentifier("group-call-incoming")
        }
        .onAppear { focusPrimary = true }
    }

    // MARK: in the call

    private func full(_ status: String) -> some View {
        let ended = call.phase == .ended
        let active = call.phase == .active
        let me = group.participants.first { $0.isSelf }
        let cameraAvailable = group.cameraAvailable
        let audioOnly = call.media == .video && me != nil && !(me?.video ?? false) && !cameraAvailable
        return ZStack {
            theme.page.ignoresSafeArea()
            #if os(iOS)
            // Picture in Picture for a group video call: the first other camera that is on, else
            // the group's name (CallPictureInPicture.swift).
            if !call.demo, active, call.media == .video {
                let shown = group.participants.first { !$0.isSelf && $0.camera }
                CallPiPSource(track: shown.flatMap { media?.remoteCameraTrack($0.id) }, name: shown?.name ?? call.title,
                              fill: true, engine: calls as? CallEngine)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            #endif
            VStack(spacing: 12) {
                HStack {
                    if !ended {
                        Button { calls.minimize() } label: {
                            Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.ink)
                                .frame(width: 44, height: 44).background(Circle().fill(theme.surface))
                                .overlay(Circle().strokeBorder(theme.line))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(L10n.Calls.a11yMinimize)
                        .accessibilityIdentifier("call-minimize")
                    } else { Color.clear.frame(width: 44, height: 44) }
                    Spacer()
                    Label { Text(EncryptionLabel.label(postQuantum: call.postQuantum)) } icon: { Image(systemName: "lock") }
                        .font(.lexend(13)).foregroundStyle(theme.muted)
                        .accessibilityLabel(EncryptionLabel.sentence(.call, postQuantum: call.postQuantum))
                        .accessibilityValue(EncryptionLabel.state(postQuantum: call.postQuantum))
                        .accessibilityIdentifier("call-encryption")
                    Spacer()
                    if !ended, call.code != nil {
                        Menu {
                            Button { verifying = true } label: { Label(CallText.verify, systemImage: "lock") }
                                .accessibilityIdentifier("call-verify")
                        } label: {
                            Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 44).background(Circle().fill(theme.surface))
                                .overlay(Circle().strokeBorder(theme.line))
                        }
                        .menuStyle(.button)
                        .buttonStyle(.pressable)
                        .foregroundStyle(theme.ink)
                        .accessibilityLabel(L10n.Calls.a11yOptions)
                        .accessibilityIdentifier("call-options")
                    } else { Color.clear.frame(width: 44, height: 44) }
                }
                HStack(spacing: 12) {
                    groupPhoto(48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(call.title).font(.lexend(22, .bold)).foregroundStyle(theme.ink).lineLimit(2)
                        Text(status).font(.lexend(16)).foregroundStyle(theme.muted).monospacedDigit()
                            .accessibilityIdentifier("call-status")
                    }
                }
                if active, call.relayed == true {
                    Label { Text(GroupCallText.relayed) } icon: { Image(systemName: "arrow.triangle.branch") }
                        .font(.lexend(12)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                        .accessibilityIdentifier("call-relayed")
                }
                if ended {
                    groupPhoto(160).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    grid
                }
                if verifying, let code = call.code, !ended { verify(code) }
                if !ended, audioOnly || seatNote {
                    Text(GroupCallText.seatNote(group.videoSeats, audioOnly: audioOnly)).font(.lexend(13)).foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("group-call-seat-note")
                }
                if let offer = model.leaveMessages.offer(call) {
                    LeaveMessageButton(kind: offer) { model.leaveMessage(call) }
                }
                // Call transcription: the consent prompt or the status line, as in one-to-one calls.
                if !ended { CallTranscribeArea(call: call, calls: calls, video: false) }
                controls(ended: ended, cameraAvailable: cameraAvailable)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel(GroupCallText.screenLabel(call.title))
        .accessibilityIdentifier("group-call-screen")
        .onAppear { focusPrimary = true }
    }

    /// 1–2 people stack, 3–4 make a 2×2 grid, 5–6 a 2×3 grid (3×2 on wide screens).
    private var grid: some View {
        let people = group.participants
        return GeometryReader { geo in
            let wide = geo.size.width >= 900
            let columns = people.count <= 2 ? (wide ? max(1, people.count) : 1) : (wide && people.count >= 5 ? 3 : 2)
            let rows = Int(ceil(Double(max(1, people.count)) / Double(columns)))
            let spacing: CGFloat = 10
            let height = (geo.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
                ForEach(people) { p in tile(p).frame(height: max(80, height)) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Calls.groupParticipants)
        .accessibilityIdentifier("group-call-grid")
    }

    private func tile(_ p: CallParticipant) -> some View {
        let _ = calls.mediaRevision
        let state: String? = p.state == .connecting ? L10n.Calls.statusConnecting : p.state == .reconnecting ? L10n.Calls.groupReconnecting : nil
        let showsVideo = p.camera
        return ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface)
            if showsVideo {
                Group {
                    if call.demo {
                        DemoTileVideo(name: p.name, seed: abs(p.personId.hashValue) % 3)
                    } else if p.isSelf {
                        CallTrackView(track: media?.localCameraTrack, mirrored: call.facing == .front)
                    } else {
                        CallTrackView(track: media?.remoteCameraTrack(p.id))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityIdentifier("group-tile-video")
            } else {
                face(p.personId, 96).opacity(state == nil ? 1 : 0.55)
            }
            VStack {
                if let state {
                    Text(state).font(.lexend(12)).foregroundStyle(theme.muted)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(theme.surfaceSoft))
                }
                Spacer()
                HStack(spacing: 4) {
                    if p.muted { Image(systemName: "mic.slash.fill").font(.system(size: 11)) }
                    Text(p.isSelf ? L10n.Calls.groupSelf : p.name).font(.lexend(13)).lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(.black.opacity(0.55)))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(p.speaking ? speakingGreen : theme.line, lineWidth: p.speaking ? 3 : 1))
        .shadow(color: .black.opacity(0.1), radius: 6, y: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GroupCallText.tileLabel(p))
        .accessibilityIdentifier(p.isSelf ? "group-tile-self" : "group-tile")
    }

    private func verify(_ code: CallCode) -> some View {
        VStack(spacing: 8) {
            Text(CallText.verify).font(.lexend(14, .semibold)).foregroundStyle(theme.ink).accessibilityHidden(true)
            Text(EncryptionLabel.sentence(.call, postQuantum: call.postQuantum)).font(.lexend(13)).foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) { ForEach(Array(code.emoji.enumerated()), id: \.offset) { Text($0.element).font(.system(size: 34)) } }
                .accessibilityHidden(true)
            Text(GroupCallText.compare).font(.lexend(13)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            Button(L10n.Common.done) { verifying = false }.font(.lexend(14, .semibold)).buttonStyle(.pressable)
                .accessibilityIdentifier("call-verify-done")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CallText.codeLabel(code))
        .accessibilityIdentifier("call-code")
    }

    @ViewBuilder private func controls(ended: Bool, cameraAvailable: Bool) -> some View {
        HStack(spacing: 28) {
            if ended {
                RoundCallButton(label: L10n.Common.close, systemImage: "xmark", fill: theme.surface, ink: theme.ink, accessibility: L10n.Common.close) { calls.dismiss() }
            } else {
                RoundCallButton(label: call.muted ? L10n.Calls.unmute : L10n.Calls.mute, systemImage: call.muted ? "mic.slash.fill" : "mic",
                                fill: call.muted ? theme.ink : theme.surface, ink: call.muted ? theme.page : theme.ink,
                                accessibility: call.muted ? L10n.Calls.unmute : L10n.Calls.mute) { calls.toggleMute() }
                    .accessibilityAddTraits(call.muted ? [.isToggle, .isSelected] : [.isToggle])
                    .accessibilityIdentifier("call-mute")
                RoundCallButton(label: L10n.Calls.camera, systemImage: call.camera ? "video" : "video.slash",
                                fill: call.camera ? theme.surface : theme.ink, ink: call.camera ? theme.ink : theme.page,
                                accessibility: call.camera ? L10n.Calls.a11yCameraOff : cameraAvailable ? L10n.Calls.a11yCameraOn : L10n.Calls.groupCameraUnavailable) {
                    if call.camera || cameraAvailable { Task { await calls.setCamera(!call.camera) } } else { seatNote = true }
                }
                .accessibilityIdentifier("call-camera")
                if call.camera && call.canSwitch {
                    RoundCallButton(label: L10n.Calls.flip, systemImage: "arrow.triangle.2.circlepath.camera", fill: theme.surface, ink: theme.ink,
                                    accessibility: L10n.Calls.a11ySwitchCamera) { Task { await calls.switchCamera() } }
                        .accessibilityIdentifier("call-flip")
                }
                if call.phase == .active, call.transcribe != nil {
                    CallTranscribeToggle(call: call, calls: calls)
                }
                RoundCallButton(label: L10n.Calls.groupLeave, systemImage: "phone.down.fill", fill: declineRed, ink: .white, accessibility: L10n.Calls.groupLeaveA11y) {
                    Task { await calls.hangUp() }
                }
                .accessibilityIdentifier("call-end")
                .accessibilityFocused($focusPrimary)
            }
        }
    }
}

/// The demo's generated tile video (no camera): the person's initial on a drifting gradient.
private struct DemoTileVideo: View {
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
                               startRadius: 10, endRadius: 320)
                Text(String(name.prefix(1)).uppercased()).font(.system(size: 72, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
            }
        }
    }
}

/// The group chat header's Join button while a group call runs that you're not in: a green pill
/// with a pulsing dot (web `JoinCallButton`).
struct JoinCallButton: View {
    @Environment(\.reducedMotion) private var reduced
    let call: RunningGroupCall
    let title: String
    let join: (CallMediaKind) -> Void
    @State private var dim = false
    var body: some View {
        Button { join(call.media) } label: {
            HStack(spacing: 6) {
                Circle().fill(.white).frame(width: 8, height: 8).opacity(dim ? 0.35 : 1)
                Image(systemName: call.media == .video ? "video.fill" : "phone.fill").font(.system(size: 14, weight: .semibold))
                Text(L10n.Calls.groupJoin).font(.lexend(14, .semibold))
            }
            .foregroundStyle(.white)
            .padding(.leading, 10).padding(.trailing, 14)
            .frame(height: 36)
            .background(Capsule().fill(acceptGreen))
            .overlay(Capsule().strokeBorder(Color(red: 0.094, green: 0.502, blue: 0.275)))
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        }
        .buttonStyle(.pressable)
        .onAppear {
            guard !reduced else { return }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { dim = true }
        }
        .accessibilityLabel(GroupCallText.joinButtonLabel(call, title: title))
        .accessibilityIdentifier("chat-join-call")
    }
}
