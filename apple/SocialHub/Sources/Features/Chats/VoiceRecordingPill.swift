// The recording pill (docs/specs/chat-files.md "Recording while you move around"): while a voice
// message is being recorded and you are somewhere else in the app, a compact pill at the top of
// every screen shows a red dot, the running time and the chat ("● 0:42 · Anna"). Tapping it goes
// back to that chat with the recording controls; pause, Stop (the recording waits in the chat to be
// sent) and Cancel work from the pill too. On phones the screen moves down to make room (the
// shell's top safe-area inset), so it never covers the ••• or share buttons and never hides with
// the bars; on wide screens it floats in the free middle of the top edge. Also the "finish your
// voice message first" dialog (a call, or a recording in another chat).
//
// Web counterparts: frontend/src/lib/components/VoiceRecordingPill.tsx, VoiceRecordingPill.css
import SwiftUI
import SocialHubKit

struct VoiceRecordingPill: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    private static let red = Color(red: 1, green: 0.271, blue: 0.227)

    var body: some View {
        let voice = model.voice
        if voice.pillVisible, let live = voice.live {
            let paused = live.phase == .paused
            HStack(spacing: 2) {
                Button { model.openChat(live.chatId) } label: {
                    HStack(spacing: 6) {
                        Circle().fill(Self.red).frame(width: 9, height: 9).opacity(paused ? 0.5 : 1)
                        Text(ChatMediaLogic.clock(live.elapsed)).font(.lexend(13, .semibold)).monospacedDigit()
                            .voiceMinutePulse(elapsed: live.elapsed)
                        Text("· \(live.title)").font(.lexend(13)).opacity(0.85).lineLimit(1).truncationMode(.tail)
                    }
                    .padding(.leading, 8).padding(.trailing, 6)
                    .frame(height: 34)
                    .contentShape(Capsule())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(VoiceSessionLogic.pillLabel(title: live.title, elapsed: live.elapsed, paused: paused))
                .accessibilityIdentifier("voice-pill-open")
                if live.phase == .recording || paused {
                    pillButton(paused ? "record.circle" : "pause.fill", label: paused ? L10n.Voice.resumeRecording : L10n.Voice.pauseRecording, id: "voice-pill-pause") {
                        paused ? voice.resume() : voice.pause()
                    }
                    pillButton("stop.fill", label: L10n.Voice.stopRecording, id: "voice-pill-stop", fill: Self.red) {
                        let title = live.title
                        Task {
                            await voice.stop()
                            model.notify(VoiceSessionLogic.readyToSend(title: title))
                        }
                    }
                }
                pillButton("xmark", label: L10n.Voice.cancelRecording, id: "voice-pill-cancel") { voice.cancel() }
            }
            .foregroundStyle(.white)
            .padding(.leading, 4).padding(.trailing, 3)
            .frame(height: 34)
            .frame(maxWidth: 304)
            .background(Capsule().fill(Color(red: 0.114, green: 0.114, blue: 0.122)))
            .shadow(color: .black.opacity(0.22), radius: 7, x: 0, y: 4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Voice.a11yRecordingFor(name: live.title))
            .accessibilityIdentifier("voice-pill")
            .padding(.top, 6).padding(.bottom, 4)
            .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
    }

    private func pillButton(_ symbol: String, label: String, id: String, fill: Color = .white.opacity(0.14), action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold))
                .frame(width: 28, height: 28).background(Circle().fill(fill))
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// "Finish your voice message first": a call or a second recording waits for the running one.
struct VoiceBlockAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        let voice = model.voice
        content.alert(VoiceSessionLogic.blockTitle, isPresented: Binding(get: { voice.blocked != nil && voice.live != nil },
                                                                         set: { if !$0 { voice.blocked = nil } })) {
            if let live = voice.live, voice.shown.contains(live.chatId) {
                // Already in that chat: its controls are right there.
                Button(L10n.Common.ok, role: .cancel) { voice.blocked = nil }
            } else {
                Button(L10n.Voice.notNow, role: .cancel) { voice.blocked = nil }
                Button(L10n.Voice.goToRecording) {
                    voice.blocked = nil
                    if let live = voice.live { model.openChat(live.chatId) }
                }
            }
        } message: {
            if let live = voice.live, let block = voice.blocked {
                Text(VoiceSessionLogic.blockMessage(title: live.title, block))
            }
        }
    }
}
