import Foundation

/// Metadata fetched explicitly on the sender's device. The link still comes from the message.
public struct ChatLinkPreview: Codable, Hashable, Sendable {
    public static let maxTitle = 160
    public static let maxDescription = 240

    public var title: String?
    public var thumbnail: String?
    /// The page's summary, shown under the title (the domain comes from the message's link).
    public var description: String?

    public init?(wire: JSONValue) {
        self.init(title: wire["title"].text, thumbnail: wire["thumbnail"].text, description: wire["description"].text)
    }

    /// A card built on this device; text is cleaned like the core does (`attached_to`). Nil when
    /// there is neither a title nor a picture.
    public init?(title: String?, thumbnail: String?, description: String? = nil) {
        self.title = title.flatMap { Self.clean($0, max: Self.maxTitle) }
        self.thumbnail = thumbnail?.isEmpty == false ? thumbnail : nil
        self.description = description.flatMap { Self.clean($0, max: Self.maxDescription) }
        guard self.title != nil || self.thumbnail != nil else { return nil }
    }

    public var wire: JSONValue {
        var fields: [String: JSONValue] = ["title": title.map(JSONValue.string) ?? .null,
                                           "thumbnail": thumbnail.map(JSONValue.string) ?? .null]
        if let description { fields["description"] = .string(description) }
        return .object(fields)
    }

    /// One space between words, no control characters, at most `max` characters.
    public static func clean(_ text: String, max: Int) -> String? {
        let words = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let cleaned = String(String.UnicodeScalarView(words.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }).prefix(max))
        return cleaned.isEmpty ? nil : cleaned
    }

    /// The first card's parts win, the second fills the gaps (the sharing app's title before the page's).
    public func filled(from other: ChatLinkPreview?) -> ChatLinkPreview {
        var merged = self
        merged.title = title ?? other?.title
        merged.thumbnail = thumbnail ?? other?.thumbnail
        merged.description = description ?? other?.description
        return merged
    }

    public var thumbnailData: Data? {
        guard let thumbnail, thumbnail.count <= 10_924,
              let data = Data(base64Encoded: thumbnail), data.count <= 8_192 else { return nil }
        return data
    }

    public static func address(_ message: String) -> URL? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 2048, !text.unicodeScalars.contains(where: {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }) else { return nil }
        let lower = text.lowercased()
        guard lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("www.") else { return nil }
        guard let url = URL(string: lower.hasPrefix("www.") ? "https://" + text : text),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }

    public static func canFetch(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.port == nil || url.port == 443,
              let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else { return false }
        return host.range(of: #"\.[a-z][a-z0-9-]*$"#, options: .regularExpression) != nil
            && host.range(of: #"\.(localhost|local|internal|onion|home\.arpa)$"#, options: .regularExpression) == nil
    }
}
