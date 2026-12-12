import Foundation

/// Input handling for on-device voice summaries. Neither the transcript nor the summary is stored here.
public enum VoiceSummary {
    public enum Presentation: Equatable {
        case full
        case summary
        case expanded

        public init(summaryReady: Bool, prefersFull: Bool?, followingPlayback: Bool) {
            guard summaryReady else {
                self = .full
                return
            }
            self = (prefersFull ?? followingPlayback) ? .expanded : .summary
        }
    }

    public static func isEligible(text: String, duration: TimeInterval, exceedsFiveLines: Bool) -> Bool {
        guard text.contains(where: { !$0.isWhitespace }) else { return false }
        return exceedsFiveLines || duration >= 600
    }

    /// Keep a generous context margin for instructions and generated bullets. Prefer whitespace
    /// boundaries, including for German compound words, but split even unbroken input when needed.
    public static func chunks(_ text: String) -> [String] {
        let byteLimit = 1_800
        var chunks: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            var end = start
            var bytes = 0
            var boundary: String.Index?
            while end < text.endIndex {
                let next = text.index(after: end)
                let size = text[end..<next].utf8.count
                guard bytes + size <= byteLimit || end == start else { break }
                bytes += size
                if text[end].isWhitespace, bytes >= byteLimit / 2 { boundary = next }
                end = next
            }
            if end < text.endIndex, let boundary { end = boundary }
            chunks.append(String(text[start..<end]))
            start = end
        }
        return chunks
    }

    public static func bullets(_ output: [String]) -> [String] {
        var seen = Set<String>()
        return output.compactMap { bullet -> String? in
            let line = bullet.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !line.isEmpty, line.utf8.count <= 200, seen.insert(line).inserted else { return nil }
            return line
        }.prefix(4).map { $0 }
    }
}
