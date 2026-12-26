// The part of a post that is too long for a Buffer account (owner, 23 Dec 2026): marked inside
// the text field while typing, with "Bluesky: 88 characters too many". The counting is the core's
// (`crosspost::overflow_start`, per network), so the mark matches what would really be refused.
//
// Web counterpart: frontend/src/lib/text-overflow.ts.
import Foundation

public struct TextOverflow: Hashable, Sendable {
    /// UTF-16 offset where the chosen account stops accepting the text.
    public var from: Int
    public var overBy: Int
    public var channel: BufferChannel
    public var limit: Int

    public init(from: Int, overBy: Int, channel: BufferChannel, limit: Int) {
        self.from = from; self.overBy = overBy; self.channel = channel; self.limit = limit
    }

    /// The earliest point where one of the chosen accounts stops accepting the text.
    public static func of(channels: [BufferChannel], selected: [String], problems: [String: [CrosspostProblem]]) -> TextOverflow? {
        var best: TextOverflow?
        for channel in channels where selected.contains(channel.id) {
            guard let issue = problems[channel.id]?.first(where: { $0.constraint == "text" && $0.overFrom != nil }),
                  let from = issue.overFrom else { continue }
            let candidate = TextOverflow(from: from, overBy: issue.overBy ?? 0, channel: channel, limit: issue.limit ?? 0)
            if let current = best, !(candidate.from < current.from || (candidate.from == current.from && candidate.overBy > current.overBy)) { continue }
            best = candidate
        }
        return best
    }

    /// "Bluesky (ada.example.org)" for the line under the field.
    public var account: String {
        let service = Crosspost.serviceName(channel.service)
        return channel.displayName == service ? service : "\(service) (\(channel.displayName))"
    }

    /// "Bluesky (ada.example.org): 88 characters too many".
    public var note: String { L10n.Crosspost.overBy(count: overBy, account: account) }

    /// The text split where the account stops counting (UTF-16 offset, clamped to the text).
    public func split(_ text: String) -> (kept: String, over: String) { Self.split(text, at: from) }

    public static func split(_ text: String, at from: Int) -> (kept: String, over: String) {
        // An offset inside a character (a surrogate pair, a joined emoji) moves back to its start.
        var boundary = text.endIndex
        var count = 0
        for index in text.indices {
            let next = count + text[index].utf16.count
            if next > from { boundary = index; break }
            count = next
        }
        return (String(text[..<boundary]), String(text[boundary...]))
    }
}
