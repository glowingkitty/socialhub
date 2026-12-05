// Fixture search shared by Apple screens. Web counterpart: frontend/src/lib/search-text.ts.
import Foundation

public enum SearchText {
    private static let letters = try! NSRegularExpression(pattern: #"\p{L}\p{M}*"#)
    private static let diacritic = try! NSRegularExpression(pattern: #"\p{Diacritic}"#)
    private static let options: String.CompareOptions = [.caseInsensitive, .literal]

    /// Folded non-ASCII texts. A search folds every field of every listing on every keystroke, on
    /// the main thread; NSCache is thread-safe.
    nonisolated(unsafe) private static let folded = NSCache<NSString, NSString>()

    public static func fold(_ text: String) -> String {
        // ASCII has no ß, ς or combining marks: lowercasing is the whole folding.
        if text.utf8.allSatisfy({ $0 < 128 }) { return text.lowercased() }
        let key = text as NSString
        if let known = folded.object(forKey: key) { return known as String }
        let result = foldFully(text)
        folded.setObject(result as NSString, forKey: key)
        return result
    }

    private static func foldFully(_ text: String) -> String {
        var text = text.lowercased().replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "ς", with: "σ")
        let matches = letters.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            let letter = String(text[range]).decomposedStringWithCanonicalMapping
            text.replaceSubrange(range, with: diacritic.stringByReplacingMatches(
                in: letter, range: NSRange(letter.startIndex..., in: letter), withTemplate: ""))
        }
        return text.precomposedStringWithCanonicalMapping
    }

    public static func matches(_ query: String, _ fields: String?...) -> Bool {
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        return needle.isEmpty || fields.contains { field in
            field.map { fold($0).range(of: needle, options: options) != nil } ?? false
        }
    }

    public static func matchesPost(_ query: String, post: Post, author: String) -> Bool {
        matches(query, post.text, author, post.location.map(PostLocations.text))
    }

    public static func chunks(_ text: String, query: String) -> [(text: String, matched: Bool)] {
        let needle = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return [(text, false)] }

        let segments = text.map(String.init)
        var folded = ""
        var offsets = [0]
        for segment in segments {
            folded += fold(segment)
            offsets.append(folded.utf16.count)
        }
        // NSRange supplies offsets in the folded copy. The original output is
        // built exclusively from whole Swift Characters.
        let lookup = folded as NSString
        var result: [(String, Bool)] = []
        var previous = 0
        while offsets[previous] < lookup.length {
            let tail = NSRange(location: offsets[previous], length: lookup.length - offsets[previous])
            let match = lookup.range(of: needle, options: options, range: tail)
            if match.location == NSNotFound { break }
            var first = previous
            while offsets[first + 1] <= match.location { first += 1 }
            var last = first + 1
            while offsets[last] < NSMaxRange(match) { last += 1 }
            if first > previous { result.append((segments[previous..<first].joined(), false)) }
            result.append((segments[first..<last].joined(), true))
            previous = last
        }
        if previous < segments.count { result.append((segments[previous...].joined(), false)) }
        return result
    }
}
