import Foundation

/// Contacts in system search and Siri (apple `ContactIntents.swift`, `SpotlightSearch.swift`):
/// name matching for the App Intents entity query and the `socialhub://contact/…` deep link.
///
/// The deep link opens a contact's profile or their chat. It never starts a call: any app or web
/// page can open a URL, so calls start only from the system's own Call action (an App Intent
/// or a CallKit call-back), where the person asked for the call.
public enum ContactShortcuts {
    public enum Action: Equatable, Sendable {
        case open(String)
        case message(String)
        case call(String, video: Bool)

        public var personId: String {
            switch self {
            case .open(let id), .message(let id), .call(let id, _): id
            }
        }
    }

    public static let scheme = "socialhub"
    public static let host = "contact"

    /// `socialhub://contact/<id>` (profile) or `socialhub://contact/<id>/message` (chat).
    public static func url(_ action: Action) -> URL? {
        let verb: String
        switch action {
        case .open: verb = ""
        case .message: verb = "/message"
        case .call: return nil
        }
        guard let id = encode(action.personId) else { return nil }
        return URL(string: "\(scheme)://\(host)/\(id)\(verb)")
    }

    public static func action(from url: URL) -> Action? {
        guard url.scheme?.lowercased() == scheme, url.host?.lowercased() == host else { return nil }
        // The id is percent-encoded as a single path segment; decode it from the raw path.
        let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        let parts = raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard (1...2).contains(parts.count), let id = parts[0].removingPercentEncoding,
              !id.isEmpty, id.count <= 200 else { return nil }
        if parts.count == 1 { return .open(id) }
        return parts[1] == "message" ? .message(id) : nil
    }

    private static func encode(_ id: String) -> String? {
        guard !id.isEmpty else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%")
        return id.addingPercentEncoding(withAllowedCharacters: allowed)
    }

    /// Case- and accent-insensitive form used for matching.
    public static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Contacts whose name or nickname matches `query`, best first: the whole name, then a
    /// name starting with it, then a word starting with it, then anywhere in a name.
    public static func matches(_ entries: [SpotlightEntry], query: String, limit: Int = 20) -> [SpotlightEntry] {
        let needle = folded(query).replacingOccurrences(of: "@", with: "")
        guard !needle.isEmpty else { return suggested(entries, limit: limit) }
        func rank(_ entry: SpotlightEntry) -> Int? {
            var best: Int?
            for name in [entry.title] + entry.alternateNames {
                let hay = folded(name)
                let score: Int?
                if hay == needle { score = 0 }
                else if hay.hasPrefix(needle) { score = 1 }
                else if hay.split(whereSeparator: { $0.isWhitespace || $0 == "-" }).contains(where: { $0.hasPrefix(needle) }) { score = 2 }
                else if hay.contains(needle) { score = 3 }
                else { score = nil }
                if let score, score < (best ?? .max) { best = score }
            }
            return best
        }
        return entries.filter { $0.kind == .contact }
            .compactMap { entry in rank(entry).map { (entry, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : order($0.0, $1.0) }
            .prefix(limit).map(\.0)
    }

    /// Contacts in name order, for pickers that show suggestions before anything is typed.
    public static func suggested(_ entries: [SpotlightEntry], limit: Int = 20) -> [SpotlightEntry] {
        Array(entries.filter { $0.kind == .contact }.sorted(by: order).prefix(limit))
    }

    private static func order(_ a: SpotlightEntry, _ b: SpotlightEntry) -> Bool {
        let left = folded(a.title), right = folded(b.title)
        return left != right ? left < right : a.id < b.id
    }
}
