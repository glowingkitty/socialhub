// Where a connected account's own page is, built from its public handle; none when that is unclear.
//
// Web counterpart: frontend/src/lib/network-profile.ts.
import Foundation

public enum NetworkProfile {
    private static let nameMarks = CharacterSet(charactersIn: "._-")
    private static let hostLetters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")

    private static func isName(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy {
            $0.properties.isAlphabetic || $0.properties.numericType != nil || nameMarks.contains($0)
        }
    }

    private static func isHost(_ text: String) -> Bool {
        let labels = text.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        return labels.count > 1 && labels.allSatisfy { label in
            !label.isEmpty && label.unicodeScalars.allSatisfy(hostLetters.contains)
        }
    }

    public static func url(service: String, handle: String?) -> URL? {
        guard var name = handle?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        if name.hasPrefix("@") { name.removeFirst() }
        if service == "mastodon" {
            let parts = name.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, isName(parts[0]), isHost(parts[1]) else { return nil }
            return page("https://\(parts[1])/@", parts[0])
        }
        guard isName(name) else { return nil }
        switch service {
        case "bluesky": return page("https://bsky.app/profile/", name)
        case "instagram": return page("https://www.instagram.com/", name, end: "/")
        case "threads": return page("https://www.threads.net/@", name)
        case "twitter": return page("https://x.com/", name)
        case "tiktok": return page("https://www.tiktok.com/@", name)
        case "youtube": return page("https://www.youtube.com/@", name)
        // Facebook and LinkedIn handles don't say whether they are a person's or a page's.
        default: return nil
        }
    }

    private static func page(_ start: String, _ name: String, end: String = "") -> URL? {
        guard let safe = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: start + safe + end)
    }
}
