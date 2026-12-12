import Foundation

/// Which voice message plays (docs/specs/chat-files.md "Playback"; Marco, 5 Dec 2026, like
/// Telegram): one at a time, and when one ends the next message plays by itself if it is a voice
/// message from the same sender. A message from someone else, any other message or the end of the
/// chat stops it. Web: frontend/src/lib/voice-playback.ts (same rule).
public struct VoiceSlot: Hashable, Sendable {
    public var chatId: String
    public var messageId: String
    public var index: Int
    public init(chatId: String, messageId: String, index: Int) {
        self.chatId = chatId; self.messageId = messageId; self.index = index
    }
}

public enum VoicePlaybackRule {
    /// The voice message after `slot`, if the next message is one from the same sender.
    public static func next(in messages: [Message], after slot: VoiceSlot) -> VoiceSlot? {
        guard let at = messages.firstIndex(where: { $0.id == slot.messageId }) else { return nil }
        func voices(_ m: Message) -> [Int] {
            (m.media ?? []).enumerated().filter { $0.element.kind == .audio }.map(\.offset)
        }
        // A second voice message in the same message comes first.
        if let later = voices(messages[at]).first(where: { $0 > slot.index }) {
            return VoiceSlot(chatId: slot.chatId, messageId: slot.messageId, index: later)
        }
        let author = messages[at].authorId
        guard messages.indices.contains(at + 1) else { return nil }
        let next = messages[at + 1]
        guard next.authorId == author, next.system == nil, next.call == nil, next.details?.deleted != true,
              next.details?.expiry.map({ $0.status == .opened }) ?? true,
              let first = voices(next).first else { return nil }
        return VoiceSlot(chatId: slot.chatId, messageId: next.id, index: first)
    }
}

/// The playing voice message, shared by every bubble (one at a time). `auto` is set when `current`
/// was started by the previous message ending, not by a tap.
@MainActor public final class VoicePlayback {
    public static let shared = VoicePlayback()
    public private(set) var current: VoiceSlot?
    public private(set) var auto = false
    /// Called after every change (the app's observable wrapper republishes it).
    public var onChange: (() -> Void)?
    public init() {}

    /// This voice message started (a tap): every other one pauses.
    public func playing(_ slot: VoiceSlot) {
        if current != slot || auto { set(slot, auto: false) }
    }
    public func startAutomatically(_ slot: VoiceSlot) { set(slot, auto: true) }

    /// It was paused by hand: nothing follows.
    public func paused(_ slot: VoiceSlot) {
        if current == slot { set(nil, auto: false) }
    }
    /// It played to the end: the next voice message from the same sender starts by itself.
    public func ended(_ slot: VoiceSlot, messages: [Message]) {
        guard current == slot else { return }
        let next = VoicePlaybackRule.next(in: messages, after: slot)
        set(next, auto: next != nil)
    }
    private func set(_ slot: VoiceSlot?, auto: Bool) {
        current = slot; self.auto = auto; onChange?()
    }
}
