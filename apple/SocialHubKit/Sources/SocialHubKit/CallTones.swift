// Call sounds (docs/specs/calls.md "Call sounds"; Marco, 12 Dec 2026), generated in code: no audio
// files, no copyrighted tones. Same tones and timing as the web (frontend/src/lib/calls/ringtone.ts):
// - ringback while your outgoing call rings: 425 Hz, 1 s on and 4 s off, until it is answered,
//   declined, fails or the ring time runs out;
// - ring for an incoming call where the system doesn't ring (the Mac, the demo; iPhone and iPad
//   ring through CallKit with the system ringtone, which follows the silent switch and Focus);
// - connect: a soft rising two-note chime;
// - end: busy is three 425 Hz pulses, declined and failed three falling notes, anything else a
//   short falling pair.
// `cue` decides from the call's change what to play; the app's CallTonePlayer plays the PCM.
import Foundation

public enum CallTone: String, Equatable, Sendable {
    case ringback, ring, connect, busy, unreached, ended

    /// One note: sine waves of these frequencies, from `start` for `length` seconds.
    public struct Note: Equatable, Sendable {
        public let frequencies: [Double]
        public let start: Double
        public let length: Double
        public let volume: Double
    }

    public var notes: [Note] {
        switch self {
        case .ringback: [Note(frequencies: [425], start: 0, length: 1, volume: 0.12)]
        case .ring: [Note(frequencies: [659, 880], start: 0, length: 0.35, volume: 0.18),
                     Note(frequencies: [659, 988], start: 0.45, length: 0.35, volume: 0.18)]
        case .connect: [Note(frequencies: [660], start: 0, length: 0.12, volume: 0.08),
                        Note(frequencies: [880], start: 0.13, length: 0.18, volume: 0.08)]
        case .busy: (0..<3).map { Note(frequencies: [425], start: Double($0), length: 0.5, volume: 0.1) }
        case .unreached: [Note(frequencies: [660], start: 0, length: 0.16, volume: 0.1),
                          Note(frequencies: [550], start: 0.19, length: 0.16, volume: 0.1),
                          Note(frequencies: [440], start: 0.38, length: 0.3, volume: 0.1)]
        case .ended: [Note(frequencies: [480], start: 0, length: 0.15, volume: 0.08),
                      Note(frequencies: [380], start: 0.18, length: 0.2, volume: 0.08)]
        }
    }

    /// Repeating tones start again after this many seconds (nil: plays once).
    public var period: Double? {
        switch self {
        case .ringback: 5
        case .ring: 2.2
        default: nil
        }
    }

    /// The sound for how a call ended.
    public static func end(_ reason: CallEnd?) -> CallTone {
        switch reason {
        case .busy: .busy
        case .declined, .failed: .unreached
        default: .ended
        }
    }

    /// Mono samples at `sampleRate` (one period for repeating tones), 20 ms fade in, 50 ms out.
    public func samples(sampleRate: Double = 48_000) -> [Float] {
        let duration = period ?? notes.map { $0.start + $0.length }.max() ?? 0
        var out = [Float](repeating: 0, count: Int((duration * sampleRate).rounded()))
        for note in notes {
            let first = Int(note.start * sampleRate), count = Int(note.length * sampleRate)
            for i in 0..<count where first + i < out.count {
                let t = Double(i) / sampleRate
                let envelope = min(1, t / 0.02, max(0, (note.length - t) / 0.05))
                var sum = 0.0
                for f in note.frequencies { sum += sin(2 * .pi * f * t) }
                out[first + i] += Float(sum * note.volume * envelope)
            }
        }
        return out
    }
}

/// What the call's sounds do now.
public enum CallToneCue: Equatable, Sendable {
    /// Repeat this tone until told otherwise.
    case loop(CallTone)
    /// Play once (stops a repeating tone).
    case play(CallTone)
    case stop
}

public extension CallTone {
    /// The cue for a change of the current call from `old` to `new`; nil: nothing changes.
    /// `systemRings`: the system rings for incoming calls (CallKit on iPhone and iPad).
    static func cue(from old: CallView?, to new: CallView?, systemRings: Bool) -> CallToneCue? {
        guard let new else {
            guard let old, old.phase != .ended else { return nil }
            return .stop
        }
        let same = old?.id == new.id || (old != nil && old!.chatId == new.chatId && old!.incoming == new.incoming && old!.phase != .ended)
        let before = same ? old?.phase : nil
        if new.phase == before {
            return new.phase == .active && old?.camera == false && new.camera ? .play(.connect) : nil
        }
        switch new.phase {
        case .calling, .ringing:
            guard !new.incoming else { return nil }
            return before == .calling || before == .ringing ? nil : .loop(.ringback)
        case .incoming:
            return systemRings ? nil : .loop(.ring)
        case .connecting:
            if new.incoming { return .stop }
            return before == .calling || before == .ringing ? nil : .loop(.ringback)
        case .active:
            return .play(.connect)
        case .ended:
            return .play(end(new.ended))
        }
    }
}
