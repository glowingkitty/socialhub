// Web counterparts: PostAudioPlayer.tsx, ChatFiles.tsx (spoken-word highlighting).
import AVFoundation
#if os(macOS)
import CoreAudio
#endif
import SocialHubKit
import SwiftUI

@MainActor
private enum PostAudioOutput {
    static weak var current: AVAudioPlayer?

    private static func namedHeadphones(_ name: String) -> Bool {
        ["headphones", "headset", "airpods", "earbuds"].contains { name.localizedCaseInsensitiveContains($0) }
    }

    static var headphones: Bool {
        #if os(iOS)
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return !outputs.isEmpty && outputs.allSatisfy {
            $0.portType == .headphones ||
                ([.bluetoothA2DP, .bluetoothLE, .bluetoothHFP].contains($0.portType) && namedHeadphones($0.portName))
        }
        #else
        var defaultOutput = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                       mScope: kAudioObjectPropertyScopeGlobal,
                                                       mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultOutput, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var audioSource = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource,
                                                      mScope: kAudioDevicePropertyScopeOutput,
                                                      mElement: kAudioObjectPropertyElementMain)
        var source: UInt32 = 0
        if AudioObjectGetPropertyData(device, &audioSource, 0, nil, &size, &source) == noErr,
           source == 0x6864706E { return true } // hdpn
        var deviceName = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &deviceName, 0, nil, &size, &name) == noErr, let name else { return false }
        return namedHeadphones(name.takeRetainedValue() as String)
        #endif
    }
}

struct PostsLoudMode: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        Button {
            model.postsLoudMode.toggle()
        } label: {
            Image(systemName: model.postsLoudMode ? "speaker.wave.2" : "speaker.slash")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(model.postsLoudMode ? theme.accent : theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .background(theme.surfaceSoft, in: Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Composer.loudMode)
        .accessibilityAddTraits(model.postsLoudMode ? .isSelected : [])
        .accessibilityIdentifier("posts-loud-mode")
    }
}

struct PostAudioPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme
    let clip: PostAudioClip
    let postID: String
    var autoplay = true
    var covered = false
    var draftURL: URL? = nil
    var onPlaying: ((Bool) -> Void)? = nil

    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var loading = false
    @State private var visible = false
    @State private var headphones = false
    @State private var automatic = false
    @State private var failed = false
    @State private var time = 0.0
    @State private var bars: [Int] = []
    @State private var opened = false
    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0
    @State private var attempt = UUID()

    private var active: Bool { visible && !covered && scenePhase == .active }
    private var permitted: Bool { model.postsLoudMode || headphones }
    private var shouldAutoplay: Bool { autoplay && permitted && active }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Button {
                    if playing { pause() } else { Task { await play(auto: false) } }
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inverse)
                        .frame(width: 44, height: 44)
                        .background(theme.accent, in: Circle())
                }
                .buttonStyle(.pressable)
                .disabled(loading)
                .accessibilityLabel(playing ? L10n.Composer.pauseAudio : L10n.Composer.playAudio)
                .accessibilityIdentifier("post-audio-play")
                waveform
                Text(PostMediaPreparation.durationLabel(time > 0 ? time : clip.duration))
                    .font(.lexend(12))
                    .foregroundStyle(theme.muted)
                    .monospacedDigit()
            }
            if draftURL == nil && !clip.transcript.text.isEmpty {
                transcript.lineLimit(opened || playing ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                    .overlay(alignment: .topLeading) {
                        Text(clip.transcript.text).font(.lexend(13))
                            .fixedSize(horizontal: false, vertical: true)
                            .hidden().accessibilityHidden(true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                    }
                if !playing && (opened || fullHeight > shownHeight + 1) { transcriptToggle }
            }
            if failed { Text(L10n.Composer.audioPlaybackError).font(.lexend(13)) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onScrollVisibilityChange(threshold: 0.15) { visible = $0 }
        .onAppear { headphones = PostAudioOutput.headphones }
        .onChange(of: active) { _, value in if !value { pause() } }
        .onChange(of: shouldAutoplay, initial: true) { _, value in
            if value { Task { await play(auto: true) } }
            else if automatic { pause() }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
            headphones = PostAudioOutput.headphones
            if automatic && !permitted { pause() }
        }
        #else
        .task(id: active) {
            guard active else { return }
            while !Task.isCancelled {
                headphones = PostAudioOutput.headphones
                if automatic && !permitted { pause() }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        #endif
        .task(id: playing) {
            guard playing else { return }
            while !Task.isCancelled {
                guard let player, player.isPlaying else { pause(); break }
                time = player.currentTime
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
        .task(id: draftURL) {
            guard let draftURL else { return }
            let result = await Task.detached {
                (try? Data(contentsOf: draftURL)).map(PostAudioPCM.waveform) ?? []
            }.value
            if !Task.isCancelled { bars = result }
        }
        .onDisappear { pause(); player = nil }
    }

    private var waveform: some View {
        GeometryReader { proxy in
            let source = bars.isEmpty ? Array(repeating: 40, count: 64) : bars
            let fitted = ChatFilesLogic.fit(source, count: max(8, Int((proxy.size.width + 2) / 5)))
            VoiceWaveformBars(bars: fitted, progress: clip.duration > 0 ? min(1, time / clip.duration) : 0)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged {
                    seek(Double($0.location.x / max(1, proxy.size.width)) * clip.duration)
                })
        }
        .frame(height: 30)
        .accessibilityElement()
        .accessibilityLabel(L10n.Chats.a11yVoicePosition)
        .accessibilityValue(L10n.Chats.voicePositionValue(time: ChatMediaLogic.clock(time), duration: ChatMediaLogic.clock(clip.duration)))
        .accessibilityAdjustableAction { direction in
            seek(time + (direction == .increment ? 5 : -5))
        }
        .accessibilityIdentifier("post-audio-waveform")
    }

    private func seek(_ seconds: Double) {
        guard let player else { return }
        player.currentTime = min(max(0, seconds), clip.duration)
        time = player.currentTime
    }

    private var transcript: some View {
        Text(highlighted)
            .font(.lexend(13))
            .accessibilityLabel(L10n.Composer.audioTranscript)
            .accessibilityValue(clip.transcript.text)
            .accessibilityIdentifier("post-clip-transcript")
    }
    private var transcriptToggle: some View {
        Button(opened ? L10n.Common.showLess : L10n.Common.showMore) { opened.toggle() }
            .buttonStyle(.pressableFlat)
            .font(.lexend(12))
    }

    private var highlighted: AttributedString {
        let text = clip.transcript.text
        guard playing, let words = clip.transcript.words,
              let ranges = SpokenWord.alignedRanges(in: text, words: words),
              let index = words.firstIndex(where: { $0.start <= time && time < $0.end }) else {
            return AttributedString(text)
        }
        let range = ranges[index]
        var activeWord = AttributedString(String(text[range]))
        activeWord.backgroundColor = theme.accent.opacity(0.25)
        return AttributedString(String(text[..<range.lowerBound])) + activeWord
            + AttributedString(String(text[range.upperBound...]))
    }

    private func play(auto: Bool) async {
        guard !covered, scenePhase == .active, !loading, !playing,
              !auto || (shouldAutoplay && PostAudioOutput.current?.isPlaying != true) else { return }
        let run = UUID()
        attempt = run
        automatic = auto
        loading = true
        failed = false
        defer { if attempt == run { loading = false } }
        do {
            let sound: AVAudioPlayer
            if let player { sound = player }
            else {
                let bytes: Data
                if let draftURL {
                    bytes = try await Task.detached { try Data(contentsOf: draftURL) }.value
                } else {
                    bytes = try await model.audioData(for: clip, postID: postID)
                }
                if bars.isEmpty { bars = await Task.detached { PostAudioPCM.waveform(bytes) }.value }
                sound = try AVAudioPlayer(data: bytes, fileTypeHint: AVFileType.wav.rawValue)
            }
            guard attempt == run else { return }
            if auto && !model.postsLoudMode && !PostAudioOutput.headphones { return }
            await AudioSessionGate.prepare(.voice)
            guard attempt == run, !auto || ((model.postsLoudMode || PostAudioOutput.headphones)
                    && PostAudioOutput.current?.isPlaying != true) else { return }
            // Starting by itself never interrupts a voice message or read-aloud in the background;
            // a tap pauses them (Marco, 15 Dec 2026).
            if auto && (VoicePlaybackModel.shared.isPlaying
                        || (ReadAloudPlayer.shared.currentChat != nil && !ReadAloudPlayer.shared.isPaused)) { return }
            if !auto {
                VoicePlaybackModel.shared.pauseHeld()
                ReadAloudPlayer.shared.pauseFromMiniPlayer()
            }
            if PostAudioOutput.current !== sound { PostAudioOutput.current?.pause() }
            if sound.currentTime >= sound.duration { sound.currentTime = 0 }
            guard sound.play() else { throw CoreError("audio_playback_failed") }
            PostAudioOutput.current = sound
            player = sound
            playing = true
            onPlaying?(true)
        } catch {
            if attempt == run { failed = true }
        }
    }

    private func pause() {
        attempt = UUID()
        player?.pause()
        if PostAudioOutput.current === player { PostAudioOutput.current = nil }
        if playing { onPlaying?(false) }
        playing = false
        loading = false
    }
}
