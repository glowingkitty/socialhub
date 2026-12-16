// The mini-player (Marco, 15 Dec 2026): a voice message (or the run after it) or a message being
// read aloud keeps playing when you leave its chat, and this small bar above the tab bar shows it
// on every other screen: the sender's picture and name, play/pause, stop and the progress. Tapping
// it opens the chat at that message. The audio lives at app level (`VoicePlaybackModel.shared`,
// `ReadAloudPlayer.shared`), never in the chat view.
//
// Web counterpart: frontend/src/lib/components/VoiceMiniPlayer.tsx, VoiceMiniPlayer.css
import SwiftUI
import SocialHubKit

struct VoiceMiniPlayer: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var widthLimit: CGFloat = BottomNav.maxWidth

    static let height: CGFloat = 52
    static let gap: CGFloat = 8

    private var voice: VoicePlaybackModel { .shared }
    private var readAloud: ReadAloudPlayer { .shared }

    private struct Target: Equatable {
        enum Kind { case voice, readAloud }
        let kind: Kind
        let chat: String
        let message: String
        let senderId: String
        let name: String
    }

    private var target: Target? {
        if let slot = voice.active {
            return Target(kind: .voice, chat: slot.chatId, message: slot.messageId,
                          senderId: voice.senderId ?? "", name: voice.senderName ?? L10n.Chats.someone)
        }
        if let chat = readAloud.currentChat, let message = readAloud.currentMessage, let sender = readAloud.speakingSender {
            return Target(kind: .readAloud, chat: chat, message: message, senderId: sender.id, name: sender.name)
        }
        return nil
    }

    /// Individual recordings already have controls in their chat.
    static func visible() -> Bool {
        let voice = VoicePlaybackModel.shared
        if let slot = voice.active { return !voice.shownChats.contains(slot.chatId) }
        if ReadAloudPlayer.shared.currentMessage != nil { return true }
        return false
    }

    var body: some View {
        if let target, Self.visible() {
            bar(target)
        }
    }

    private func bar(_ target: Target) -> some View {
        let playing = target.kind == .voice ? voice.isPlaying : !readAloud.isPaused
        return HStack(spacing: 2) {
            Button { open(target) } label: {
                HStack(spacing: 10) {
                    Avatar(path: model.person(target.senderId)?.avatar,
                           size: 36, id: target.senderId, name: target.name)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(target.name).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(target.kind == .voice ? L10n.Voice.miniVoice : L10n.Voice.miniReadAloud)
                            .font(.lexend(12)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 2)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Voice.a11yMiniOpen(name: target.name))
            .accessibilityIdentifier("voice-mini-open")

            if target.kind == .readAloud { skipButton(forward: false) }

            Button {
                if target.kind == .voice { voice.togglePlayback() } else { readAloud.togglePause() }
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 17))
                    .foregroundStyle(theme.accent).frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(playing ? L10n.Voice.miniPause : L10n.Voice.miniPlay)
            .accessibilityIdentifier("voice-mini-toggle")

            if target.kind == .readAloud { skipButton(forward: true) }

            Button {
                if target.kind == .voice { voice.stopHeld() } else { readAloud.stop() }
            } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accent).frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Voice.miniStop)
            .accessibilityIdentifier("voice-mini-stop")
        }
        .padding(.leading, 6).padding(.trailing, 4)
        .frame(maxWidth: widthLimit)
        .frame(height: Self.height)
        .overlay(alignment: .bottomLeading) { progress(target) }
        .background(Capsule().fill(theme.navBg).background(.ultraThinMaterial, in: Capsule()))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(theme.navBorder, lineWidth: 1))
        .shadow(color: theme.navShadow, radius: DesignTokens.navShadow.blur / 2, x: DesignTokens.navShadow.x, y: DesignTokens.navShadow.y)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Voice.miniPlayer(name: target.name))
        .accessibilityIdentifier("voice-mini-player")
    }

    private func skipButton(forward: Bool) -> some View {
        Button { readAloud.skip(forward) } label: {
            Image(systemName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(.system(size: 15))
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(!readAloud.canSkip(forward))
        .opacity(readAloud.canSkip(forward) ? 1 : 0.4)
        .accessibilityLabel(forward ? L10n.Voice.miniNext : L10n.Voice.miniPrevious)
        .accessibilityIdentifier(forward ? "voice-mini-next" : "voice-mini-previous")
    }

    private func progress(_ target: Target) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let share = target.kind == .voice
                ? (voice.duration > 0 ? min(1, voice.elapsed / voice.duration) : 0)
                : readAloud.progress
            GeometryReader { proxy in
                Rectangle().fill(theme.accent).frame(width: proxy.size.width * share, height: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .accessibilityElement()
            .accessibilityLabel(L10n.Voice.a11yMiniProgress)
            .accessibilityValue(Text(share, format: .percent.precision(.fractionLength(0))))
            .accessibilityIdentifier("voice-mini-progress")
        }
        .allowsHitTesting(false)
    }

    private func open(_ target: Target) {
        if target.kind == .voice, let slot = voice.active { voice.pendingJump = slot }
        else { voice.pendingJump = VoiceSlot(chatId: target.chat, messageId: target.message, index: 0) }
        if model.section != .chats { model.select(.chats) }
        model.openChat(target.chat)
    }
}
