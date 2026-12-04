import Foundation

/// Metadata fetched explicitly on the sender's device. The link still comes from the message.
public struct ChatLinkPreview: Codable, Hashable, Sendable {
    public var title: String?
    public var thumbnail: String?

    public init?(wire: JSONValue) {
        title = wire["title"].text
        thumbnail = wire["thumbnail"].text
        guard title != nil || thumbnail != nil else { return nil }
    }

    public var wire: JSONValue {
        ["title": title.map(JSONValue.string) ?? .null, "thumbnail": thumbnail.map(JSONValue.string) ?? .null]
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
