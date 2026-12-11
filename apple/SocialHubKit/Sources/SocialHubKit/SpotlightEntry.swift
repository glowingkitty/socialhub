import Foundation

/// A route and the limited text that may appear in the system's on-device search.
public struct SpotlightEntry: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case profile = "Profile"
        case event = "Event"
        case community = "Community"
        case post = "Post"
    }

    public let kind: Kind
    public let id: String
    public let title: String
    public let text: String
    public var identifier: String { "\(kind.rawValue):\(id)" }

    public init?(kind: Kind, id: String, title: String, text: String = "") {
        guard !id.isEmpty else { return nil }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        self.kind = kind
        self.id = id
        self.title = String(title.prefix(120))
        self.text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(512))
    }

    public static func route(for identifier: String) -> (kind: Kind, id: String)? {
        let parts = identifier.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty, let kind = Kind(rawValue: String(parts[0])) else { return nil }
        return (kind, String(parts[1]))
    }
}
