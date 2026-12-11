// What the chat info page lists (owner, 5 Dec 2026; ChatInfoView.swift): everything shared in a
// chat, newest first, from the messages on this device (accounts: decrypted by the core).
// Deleted messages, view-once/timed media and call or group lines are left out.
//
// Web counterparts: frontend/src/lib/chat-info.ts (CHAT_INFO_TABS, CHAT_INFO_EMPTY,
// chatInfoItems, chatInfoLinks, linksIn); tests: frontend/tests/flows/chat-info.spec.ts
import Foundation

public enum ChatInfoTab: String, CaseIterable, Sendable, Hashable {
    case media, files, voice, links

    public var label: String {
        switch self {
        case .media: L10n.Chats.infoTabMedia
        case .files: L10n.Chats.infoTabFiles
        case .voice: L10n.Chats.infoTabVoice
        case .links: L10n.Chats.infoTabLinks
        }
    }

    /// The tab's empty state (web `CHAT_INFO_EMPTY`).
    public var empty: (title: String, body: String) {
        switch self {
        case .media: (L10n.Chats.infoEmptyMediaTitle, L10n.Chats.infoEmptyMediaBody)
        case .files: (L10n.Chats.infoEmptyFilesTitle, L10n.Chats.infoEmptyFilesBody)
        case .voice: (L10n.Chats.infoEmptyVoiceTitle, L10n.Chats.infoEmptyVoiceBody)
        case .links: (L10n.Chats.infoEmptyLinksTitle, L10n.Chats.infoEmptyLinksBody)
        }
    }
}

/// One shared item: the message and the index of the item in `message.media`.
public struct ChatInfoEntry: Hashable, Sendable, Identifiable {
    public let message: Message
    public let index: Int
    public var id: String { "\(message.id):\(index)" }
    public var item: ChatMedia? { message.media.flatMap { $0.indices.contains(index) ? $0[index] : nil } }
}

/// One link from a message text.
public struct ChatInfoLink: Hashable, Sendable, Identifiable {
    public let message: Message
    /// The parsed link's `href` (web `url.href`).
    public let href: String
    /// The host without a leading "www." (web `url.hostname.replace(/^www\./, "")`).
    public let host: String
    public var id: String { "\(message.id):\(href)" }
    public var url: URL? { URL(string: href) }
    /// The letter in the link's icon.
    public var initial: String { host.first.map { String($0).uppercased() } ?? "" }
}

public struct ChatInfoItems: Equatable, Sendable {
    public var media: [ChatInfoEntry] = []
    public var files: [ChatInfoEntry] = []
    public var voice: [ChatInfoEntry] = []
}

public enum ChatInfoLogic {
    public static let tabs = ChatInfoTab.allCases

    /// Shown in the lists: not deleted, no expiry (view once / timed), not a call or group line.
    public static func listed(_ message: Message) -> Bool {
        message.details?.deleted != true && message.details?.expiry == nil && message.call == nil && message.system == nil
    }

    /// Media (photos and videos), files (PDFs included) and voice messages, newest first.
    public static func items(_ chat: Conversation) -> ChatInfoItems {
        var out = ChatInfoItems()
        for message in chat.messages where listed(message) {
            for (index, item) in (message.media ?? []).enumerated() {
                let entry = ChatInfoEntry(message: message, index: index)
                switch item.kind {
                case .image, .video: out.media.append(entry)
                case .audio: out.voice.append(entry)
                case .file: out.files.append(entry)
                }
            }
        }
        out.media.reverse(); out.files.reverse(); out.voice.reverse()
        return out
    }

    /// `http(s)` links in message texts, newest first, each once per message.
    public static func links(_ chat: Conversation) -> [ChatInfoLink] {
        var out: [ChatInfoLink] = []
        for message in chat.messages.reversed() where listed(message) {
            var seen = Set<String>()
            for raw in linksIn(message.text) {
                guard let url = WebURL.parse(raw), url.scheme == "https" || url.scheme == "http" else { continue }
                guard seen.insert(url.href).inserted else { continue }
                let host = url.hostname.hasPrefix("www.") ? String(url.hostname.dropFirst(4)) : url.hostname
                out.append(ChatInfoLink(message: message, href: url.href, host: host))
            }
        }
        return out
    }

    /// The counts shown in the tabs.
    public static func counts(_ chat: Conversation) -> [ChatInfoTab: Int] {
        let items = items(chat)
        return [.media: items.media.count, .files: items.files.count, .voice: items.voice.count, .links: links(chat).count]
    }

    private static let linkPattern = try? NSRegularExpression(pattern: #"\b(?:https?://|www\.)[^\s<>"]+"#, options: [.caseInsensitive])
    private static let trailing = try? NSRegularExpression(pattern: #"[.,;:!?)\]}'’"»]+$"#)

    /// The links in a text: `http(s)://…` and bare `www.…`, without trailing punctuation.
    public static func linksIn(_ text: String) -> [String] {
        guard let linkPattern, let trailing else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return linkPattern.matches(in: text, range: range).compactMap { match -> String? in
            guard let found = Range(match.range, in: text) else { return nil }
            let link = String(text[found])
            let whole = NSRange(link.startIndex..., in: link)
            var value = trailing.stringByReplacingMatches(in: link, range: whole, withTemplate: "")
            // Keep a closing bracket that belongs to the link ("…/Foo_(bar)").
            if value.contains("("), link.dropFirst(value.count).hasPrefix(")") { value += ")" }
            return value.lowercased().hasPrefix("www.") ? "https://\(value)" : value
        }
    }

    /// "You · 12:04" or "Lena · 12:04" (web `metaLine`).
    public static func meta(_ message: Message, name: (String) -> String) -> String {
        let author = message.authorId == "me" ? L10n.Calls.groupSelf : (name(message.authorId).split(separator: " ").first.map(String.init) ?? L10n.Chats.someone)
        return "\(author) · \(message.time)"
    }

    /// The first word of a chat's title (web `first`).
    public static func firstName(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? title
    }

    /// "Block Lena?" and its body (web ChatInfo ConfirmSheet).
    public static func blockQuestion(_ first: String) -> String { L10n.Chats.blockTitle(name: first) }
    public static func blockBody(_ first: String) -> String {
        L10n.Chats.blockBody(name: first)
    }
    /// The note in place of the composer in a blocked chat (web `.chat-blocked`).
    public static func blockedNote(_ first: String) -> String { L10n.Chats.blockedBanner(name: first) }
    public static func blocked(_ first: String) -> String { L10n.Chats.blocked(name: first) }
    public static func unblocked(_ first: String) -> String { L10n.Chats.unblocked(name: first) }
    public static var blockFailed: String { L10n.Chats.blockError }
    public static var unblockFailed: String { L10n.Chats.unblockError }
}

/// Settings → Privacy and security → Blocked people (web ConnectionSettings `BlockedPeople`).
public enum BlockedPeopleCopy {
    public static var title: String { L10n.Requests.blockedTitle }
    public static var note: String { L10n.Requests.blockedNote }
    public static var empty: String { L10n.Requests.blockedEmpty }
    public static func unblocked(_ name: String) -> String {
        L10n.Requests.unblocked(name: name)
    }
    public static func unblockLabel(_ name: String) -> String { L10n.Chats.unblockName(name: name) }
}

extension BlockedPeople {
    public static func removing(_ id: String, from list: [String]) -> [String] { list.filter { $0 != id } }
}
