// The one voice recorder: waveform, timer, pause/resume, playback, delete. The chat composer and
// the post composer both show this strip over a VoiceSession; the send button belongs to the host.
// Web counterparts: frontend/src/lib/components/VoiceStrip.tsx.
import AVFoundation
import SocialHubKit
import SwiftUI

struct VoiceStrip: View {
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    let session: VoiceSession?
    let chatId: String
    /// Set while the host works on a finished recording (the post composer transcribing it).
    var busyLabel: String? = nil
    /// The chat's recorder in the refined design: larger buttons, inside the composer's box.
    var large = false
    let discard: () -> Void
    @State private var previewPlayer: AVAudioPlayer?
    @State private var previewPlaying = false
    @State private var previewStarting = false
    private let meter = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var live: VoiceSession.Live? { session?.live.flatMap { $0.chatId == chatId ? $0 : nil } }
    private var preview: VoiceSession.Preview? { session?.previews[chatId] }
    private var voice: ChatFileUpload? { preview?.upload }
    private var playbackUpload: ChatFileUpload? {
        voice ?? (live?.phase == .paused ? session?.pausedPlayback : nil)
    }

    var body: some View {
        HStack(spacing: large ? 12 : 7) {
            Button(action: discard) {
                if large {
                    RefinedIcon(.x, size: 24).foregroundStyle(theme.ink)
                        .frame(width: 56, height: 56).background(Circle().fill(theme.surfaceStrong))
                } else {
                    Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(theme.ink).frame(width: 34, height: 34)
                }
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(voice == nil ? L10n.Chats.a11yCancelRecording : L10n.Chats.a11yDeleteRecording)
            .accessibilityIdentifier("voice-cancel")
            if let busyLabel {
                Text(busyLabel)
                    .font(.lexend(11, .semibold)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("voice-busy")
            } else if let voice {
                previewPlayButton
                bars((voice.waveform ?? []).map { Double($0) / 255 })
                Text(ChatMediaLogic.clock(voice.duration)).font(large ? .lexend(17, .semibold) : .lexend(12)).monospacedDigit()
                    .foregroundStyle(large ? theme.ink : theme.muted)
                if preview?.recovered == true {
                    Text(L10n.Chats.voiceRecovered).font(.lexend(11, .semibold)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("voice-recovered")
                }
            } else if live?.phase == .finishing {
                Text(L10n.Chats.voiceShortening)
                    .font(.lexend(11, .semibold)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("voice-shortening")
            } else if let live {
                let paused = live.phase == .paused
                if !large {
                    Circle().fill(Color.hex(0xc0392b)).frame(width: 9, height: 9).opacity(paused ? 0.45 : 1).accessibilityHidden(true)
                }
                if paused { previewPlayButton }
                bars(live.levels).accessibilityLabel(L10n.Chats.a11yRecordingLevel)
                    .accessibilityValue(paused ? (live.interrupted ? L10n.Chats.voicePausedInterrupted : L10n.Chats.voicePaused) : "")
                let timer = VoiceSessionLogic.timerText(elapsed: live.elapsed)
                let pulse = VoiceSessionLogic.pulseMinute(elapsed: live.elapsed) != nil
                let quiet = large ? theme.ink : theme.muted
                Text(timer.text).font(large ? .lexend(17, .semibold) : .lexend(12, timer.warn ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(timer.warn ? Color.hex(0xc0392b) : pulse ? theme.accent : quiet)
                .voiceMinutePulse(elapsed: live.elapsed)
                    .accessibilityLabel(L10n.Chats.a11yRecordingTime).accessibilityValue(timer.text)
                    .accessibilityIdentifier("voice-timer")
                if live.phase == .recording || paused {
                    Button {
                        if paused {
                            resetPreviewPlayback()
                            session?.resume()
                        } else {
                            session?.pause()
                        }
                    } label: {
                        Image(systemName: paused ? "record.circle" : "pause.fill").font(.system(size: 13)).foregroundStyle(paused ? Color.hex(0xc0392b) : theme.ink)
                            .frame(width: control, height: control).background(Circle().fill(theme.ink.opacity(0.09)))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(paused ? L10n.Chats.a11yResumeRecording : L10n.Chats.a11yPauseRecording)
                    .accessibilityIdentifier("voice-pause")
                }

            }
        }
        .padding(.horizontal, large ? 0 : 5).frame(minHeight: large ? 56 : 44)
        .background(RoundedRectangle(cornerRadius: 20.8, style: .continuous).fill(large ? .clear : theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 20.8, style: .continuous).strokeBorder(large ? .clear : theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-strip")
        .onReceive(meter) { _ in
            if let previewPlayer, previewPlaying, !previewStarting, !previewPlayer.isPlaying { previewPlaying = false }
        }
        .onChange(of: playbackUpload, initial: true) { _, upload in
            resetPreviewPlayback()
            previewPlayer = upload.flatMap { try? AVAudioPlayer(data: $0.data) }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { resetPreviewPlayback() } }
        .onDisappear { resetPreviewPlayback() }
    }

    private var control: CGFloat { large ? 44 : 34 }

    private var previewPlayButton: some View {
        Button(action: togglePreview) {
            Image(systemName: previewPlaying ? "pause.fill" : "play.fill").font(.system(size: 13)).foregroundStyle(theme.inverse)
                .frame(width: control, height: control).background(Circle().fill(theme.accent))
        }
        .buttonStyle(.pressable)
        .disabled(previewPlayer == nil)
        .accessibilityLabel(previewPlaying ? L10n.Chats.a11yPausePlayback : L10n.Chats.a11yPlayRecording)
        .accessibilityIdentifier("voice-preview-play")
    }

    private func bars(_ values: [Double]) -> some View {
        let step: CGFloat = large ? 8 : 5
        let full: CGFloat = large ? 36 : 26
        let color = large ? theme.accent : theme.accent.opacity(0.75)
        return Canvas { context, size in
            let count = min(values.count, Int(size.width / step))
            guard count > 0 else { return }
            for index in 0..<count {
                let sample = values[index * values.count / count]
                let height = max(3, full * (0.12 + 0.88 * sample))
                let x = size.width - CGFloat(count - index) * step + 2
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: step == 8 ? 4 : 3, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: step == 8 ? 2 : 1.5), with: .color(color))
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: large ? 36 : 28, maxHeight: large ? 36 : 28)
        .clipped()
    }

    private func resetPreviewPlayback() {
        previewPlayer?.stop()
        previewPlaying = false
        previewStarting = false
    }

    private func togglePreview() {
        guard let previewPlayer else { return }
        if previewPlaying { previewPlayer.pause(); previewPlaying = false; return }
        // Optimistic, and the session is activated off the main thread first: calling play()
        // straight away activated it synchronously and hung the UI for ~1 s (Marco, 5 Dec 2026,
        // TestFlight 202612041029, this button right after recording).
        previewPlaying = true
        previewStarting = true
        Task { @MainActor in
            await AudioSessionGate.prepare(.voice)
            guard self.previewPlayer === previewPlayer else { return }
            previewStarting = false
            if previewPlaying { previewPlaying = previewPlayer.play() }
        }
    }
}
