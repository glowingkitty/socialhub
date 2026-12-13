// Web counterpart: frontend/src/lib/voice-silence.ts.
import Foundation

public struct VoiceSilence: Codable, Equatable, Sendable {
    public struct Cut: Codable, Equatable, Sendable {
        public let start: Double
        public let end: Double

        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    public static let minimumPause = 1.5
    public static let retainedPause = 0.5
    private static let windowSeconds = 0.02

    public let cuts: [Cut]

    public init(cuts: [Cut] = []) {
        self.cuts = cuts
    }

    public func originalTime(_ compact: Double) -> Double {
        var time = compact
        for cut in cuts {
            if time < cut.start { break }
            time += cut.end - cut.start
        }
        return time
    }

    public func compactTime(_ original: Double) -> Double {
        var time = original
        for cut in cuts {
            if original <= cut.start { break }
            time -= min(original, cut.end) - cut.start
        }
        return time
    }

    public static func detect(channels: [UnsafeBufferPointer<Float>], rate: Double) -> VoiceSilence {
        guard let size = channels.first?.count, size > 0 else { return VoiceSilence() }
        let frame = max(1, Int((windowSeconds * rate).rounded()))
        let count = (size + frame - 1) / frame
        var levels = [Double](repeating: 0, count: count)
        var peaks = [Double](repeating: 0, count: count)
        for i in 0..<count {
            let start = i * frame
            let end = min(start + frame, size)
            for samples in channels {
                var sum = 0.0, squares = 0.0, low = 1.0, high = -1.0
                for j in start..<end {
                    let sample = Double(samples[j])
                    sum += sample
                    squares += sample * sample
                    low = min(low, sample)
                    high = max(high, sample)
                }
                let length = Double(end - start)
                let mean = sum / length
                levels[i] = max(levels[i], sqrt(max(0, squares / length - mean * mean)))
                peaks[i] = max(peaks[i], (high - low) / 2)
            }
        }

        // Match the web detector's conservative, adaptive room-noise floor and transient guard.
        let floor = max(0.0006, min(0.004, levels.sorted()[Int(Double(count) * 0.2)] * 2.7))
        let margin = Int((retainedPause * rate / 2).rounded())
        var cuts: [Cut] = []
        var quietSince = 0
        for i in 0...count {
            if i < count, levels[i] <= floor, peaks[i] <= floor * 5 { continue }
            let end = min(i * frame, size)
            if Double(end - quietSince) / rate > minimumPause {
                cuts.append(Cut(start: Double(quietSince + margin) / rate, end: Double(end - margin) / rate))
            }
            quietSince = end + frame
        }
        return VoiceSilence(cuts: cuts)
    }
}
