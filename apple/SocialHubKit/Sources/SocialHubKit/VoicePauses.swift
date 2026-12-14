// Web counterpart: frontend/src/lib/voice-pauses.ts. Detector: crates/socialhub-vad (Silero VAD),
// through the core's `sh_voice_pause_cuts`.
import Foundation

/// Long pauses in a voice message, shortened on the sender's device before it is sent
/// (docs/specs/chat-files.md "Pauses"; Marco, 14 Dec 2026). Times are seconds on the original
/// recording. The detector decides where nobody speaks; this cuts the audio and maps times.
public struct VoicePauses: Equatable, Sendable {
    public struct Cut: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public init(start: Double, end: Double) { self.start = start; self.end = end }
    }

    /// Below this saving the original is kept (not worth a second encode).
    public static let minimumSaving = 1.0
    /// Fade at each join, so a cut never clicks.
    public static let fadeSeconds = 0.012

    public let duration: Double
    public let cuts: [Cut]

    public init(duration: Double, cuts: [Cut]) {
        self.duration = duration
        self.cuts = cuts.filter { $0.end > $0.start }
    }

    /// The detector's JSON (`{"duration","shortened","speech","cuts":[[s,e]…]}`).
    public init?(json: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let duration = object["duration"] as? Double, let pairs = object["cuts"] as? [[Double]] else { return nil }
        self.init(duration: duration, cuts: pairs.compactMap { $0.count == 2 ? Cut(start: $0[0], end: $0[1]) : nil })
    }

    public var shortened: Double { duration - cuts.reduce(0) { $0 + $1.end - $1.start } }
    /// Worth sending the shortened version instead of the original.
    public var worthShortening: Bool { duration - shortened >= Self.minimumSaving }

    /// A time on the original recording → the same moment in the shortened one.
    public func shortenedTime(_ time: Double) -> Double {
        var out = time
        for cut in cuts {
            if time <= cut.start { break }
            out -= min(time, cut.end) - cut.start
        }
        return out
    }

    /// Each channel without the cuts, with a short fade out and in at every join (web `cutChannels`).
    public func cut(_ channels: [[Float]], rate: Double) -> [[Float]] {
        let size = channels.first?.count ?? 0
        var keep: [Range<Int>] = []
        var at = 0
        for cut in cuts {
            let start = max(at, Int((cut.start * rate).rounded())), end = min(size, Int((cut.end * rate).rounded()))
            if start > at { keep.append(at..<start) }
            at = max(at, end)
        }
        if at < size { keep.append(at..<size) }
        let fade = max(1, Int((Self.fadeSeconds * rate).rounded()))
        return channels.map { samples in
            var out: [Float] = []
            out.reserveCapacity(keep.reduce(0) { $0 + $1.count })
            for (i, range) in keep.enumerated() {
                var piece = Array(samples[range])
                let n = min(fade, piece.count / 2)
                for j in 0..<n {
                    let gain = Float(j) / Float(n)
                    if i > 0 { piece[j] *= gain }
                    if i < keep.count - 1 { piece[piece.count - 1 - j] *= gain }
                }
                out.append(contentsOf: piece)
            }
            return out
        }
    }
}
