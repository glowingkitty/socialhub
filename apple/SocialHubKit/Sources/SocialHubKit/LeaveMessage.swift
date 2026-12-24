// "Leave a message" when a call isn't answered, like FaceTime (docs/specs/calls.md "Leave a
// message"; Marco, 12 Dec 2026). On an outgoing call nobody has answered after 5 seconds (at once
// when it was declined, busy or couldn't connect) the call screen offers "Leave a voice message"
// (voice calls) or "Record a video message" (video calls); a group call only while nobody has
// joined. Tapping it ends the call attempt and records in the chat: the voice recorder starts at
// once (pause, resume, cancel, send), or the camera records a video message (front camera, at most
// 60 seconds) that goes to the media preview.
// Web counterpart: frontend/src/lib/calls/leave-message.ts (same rules).
import Foundation

public enum LeaveMessageKind: String, Equatable, Sendable { case voice, video }

public final class LeaveMessage {
    /// How long an outgoing call rings before the button shows.
    public static let after: TimeInterval = 5
    /// The longest video message.
    public static let videoSeconds = 60
    /// Ends that mean the other side was never reached: the button shows at once.
    static let unreached: Set<CallEnd> = [.declined, .busy, .failed, .missed, .nobodyJoined, .networkServer, .networkPeer]

    /// When each outgoing call started dialling (by chat, the live call's id arrives later), and
    /// group calls someone joined.
    private var dialled: [String: Date] = [:]
    private var joined = Set<String>()
    /// Calls seen ended: the next call in that chat starts its own 5 seconds.
    private var finished = Set<String>()

    public init() {}

    /// The button the call screen shows now, or nil.
    public func offer(_ call: CallView, now: Date = Date()) -> LeaveMessageKind? {
        guard !call.incoming, call.phase != .incoming else { return nil }
        let kind: LeaveMessageKind = call.media == .video ? .video : .voice
        let key = call.chatId.isEmpty ? call.id : call.chatId
        if call.phase == .ended {
            finished.insert(key)
        } else if finished.remove(key) != nil {
            dialled[key] = nil
            joined.remove(key)
        }
        if call.phase != .ended, dialled[key] == nil { dialled[key] = now }
        let waited = now.timeIntervalSince(dialled[key] ?? now) >= Self.after
        if let group = call.group {
            if group.participants.contains(where: { !$0.isSelf }) { joined.insert(key) }
            if joined.contains(key) { return nil }
            if call.phase == .ended { return call.ended == .nobodyJoined || call.ended == .failed ? kind : nil }
            return waited ? kind : nil
        }
        if call.startedAt != nil { return nil }
        // Cancelled after it rang for a while (the offer was already on the call screen) still
        // offers the message, now as the compact prompt in the chat (the call screen is gone).
        if call.phase == .ended { return call.ended.map { Self.unreached.contains($0) || ($0 == .cancelled && waited) } == true ? kind : nil }
        if call.phase == .calling || call.phase == .ringing { return waited ? kind : nil }
        return nil
    }

    /// A new call in this chat starts fresh (after the message was left or the screen closed).
    public func forget(_ call: CallView) {
        let key = call.chatId.isEmpty ? call.id : call.chatId
        dialled[key] = nil
        joined.remove(key)
        finished.remove(key)
    }
}

public extension CallView {
    /// An outgoing call that ended without reaching anyone (declined, busy, failed, missed; a
    /// group call nobody joined) stays on screen until you choose: "Leave a message" or Close,
    /// like FaceTime. Every other ended call clears itself after 2.5 seconds (web `keepsEndedScreen`).
    var keepsEndedScreen: Bool {
        // A call the network kept from connecting stays with its reason on both sides until closed.
        if phase == .ended, startedAt == nil, ended?.keepsReason == true { return true }
        guard !incoming, phase == .ended, startedAt == nil else { return false }
        if let group {
            return !group.participants.contains { !$0.isSelf } && (ended == .nobodyJoined || ended == .failed)
        }
        return ended == .declined || ended == .busy || ended == .failed || ended == .missed
    }
}
