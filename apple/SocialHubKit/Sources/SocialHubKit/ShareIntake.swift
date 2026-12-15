// Sharing into SocialHub from other apps (docs/specs/share-extension.md): what the system share
// sheet hands over, classified into a link, text, photos, videos, PDFs and other files; where it
// may go (a chat, a new post, a new event for links); and the chats the share sheet offers.
// Used by the Share Extension (SocialHubShare) and by the app, which finishes every share.
// Web counterpart: frontend/src/lib/share-intake.ts (the PWA share target).
import Foundation
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// One shared item's kind.
public enum SharedItemKind: String, Codable, Sendable, CaseIterable {
    case link, text, image, video, pdf, file
}

/// A file the extension copied next to the share's manifest (`path` is relative to the share's
/// folder, never absolute: the app and the extension see the App Group at different paths).
public struct IncomingShareFile: Codable, Equatable, Sendable {
    public var name: String
    public var kind: SharedItemKind
    public var mimeType: String
    public var byteCount: Int
    public var path: String

    public init(name: String, kind: SharedItemKind, mimeType: String, byteCount: Int, path: String) {
        self.name = name
        self.kind = kind
        self.mimeType = mimeType
        self.byteCount = byteCount
        self.path = path
    }
}

/// Everything one share carries, after parsing.
public struct IncomingShare: Codable, Equatable, Sendable {
    public var title: String?
    public var text: String?
    public var url: URL?
    public var files: [IncomingShareFile]
    /// The link's preview picture as the sharing app gave it (Safari's page image), already a
    /// small JPEG for the card (base64, `ChatLinkPreview.thumbnail`). Made on this device.
    public var linkThumbnail: String?

    public init(title: String? = nil, text: String? = nil, url: URL? = nil, files: [IncomingShareFile] = [],
                linkThumbnail: String? = nil) {
        self.title = title
        self.text = text
        self.url = url
        self.files = files
        self.linkThumbnail = linkThumbnail
    }

    public var isEmpty: Bool { url == nil && (text ?? "").isEmpty && files.isEmpty }

    /// The kinds in display order: link, text, then each file's kind once.
    public var kinds: [SharedItemKind] {
        var kinds: [SharedItemKind] = []
        if files.isEmpty {
            if url != nil { kinds.append(.link) }
            if let text, !text.isEmpty { kinds.append(.text) }
        }
        for file in files where !kinds.contains(file.kind) { kinds.append(file.kind) }
        return kinds
    }

    /// Item count shown in the sheet's header (the link and the text count once each).
    public var itemCount: Int {
        files.isEmpty ? (url == nil ? 0 : 1) + ((text ?? "").isEmpty ? 0 : 1) : files.count
    }

    /// Events are made from links only.
    public var allowsEvent: Bool {
        guard files.isEmpty, let url else { return false }
        let name = url.lastPathComponent
        return ShareIntake.kind(typeIdentifiers: [], name: name) == .file
            && !ChatFilesLogic.isDocument(name)
            && !["svg", "avif", "ico", "mp3", "m4a", "wav", "flac", "ogg", "aac", "zip", "gz", "7z"]
                .contains(url.pathExtension.lowercased())
    }

    /// The link looks like a page on a known event platform (the event choice is offered first).
    public var isEventPage: Bool { allowsEvent && (url.map(EventLinks.isEventPage) ?? false) }

    /// The text a new post or chat message starts with: the text, then the link (once).
    public var composedText: String {
        guard files.isEmpty else { return "" }
        var parts: [String] = []
        if let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { parts.append(text) }
        if let url, !parts.contains(where: { $0.contains(url.absoluteString) }) { parts.append(url.absoluteString) }
        return parts.joined(separator: "\n")
    }

    /// What a share sends to a chat, in order: the person's message and the shared text, the link
    /// as its own message. A file share carries only the user-entered caption and its files.
    public func chatParts(message: String?, hasFiles: Bool) -> (text: String, link: URL?) {
        let message = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if hasFiles || !files.isEmpty { return (message, nil) }
        guard let url else {
            return ([message, composedText].filter { !$0.isEmpty }.joined(separator: "\n"), nil)
        }
        // Hosts often repeat the link in the text: it goes once, as the card's message.
        let shared = (text ?? "").replacingOccurrences(of: url.absoluteString, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ([message, shared].filter { !$0.isEmpty }.joined(separator: "\n"), url)
    }

    /// The card the sharing app already gave: its title and preview picture.
    public var sharedLinkPreview: ChatLinkPreview? {
        ChatLinkPreview(title: title, thumbnail: linkThumbnail)
    }
}

/// Where the person sends a share.
public enum ShareDestination: Codable, Equatable, Sendable {
    /// A chat (1:1, group or community channel), with an optional message and a voice message
    /// recorded in the sheet (the file's name in the share's folder).
    case chat(id: String, message: String?, voice: String? = nil)
    case chats(ids: [String], message: String?, voice: String? = nil)
    /// The post composer, prefilled; the audience is chosen there.
    case post
    case publishPost(text: String, audience: String)
    /// The event composer, prefilled from the link (title, date and place read on this device).
    case event
    case publishEvent(body: EventBody, audience: ItemAudience)

    /// The voice message's file name in the share's folder, if one was recorded.
    public var voice: String? {
        switch self {
        case let .chat(_, _, voice), let .chats(_, _, voice): voice
        case .post, .event, .publishPost, .publishEvent: nil
        }
    }
}

/// A finished choice in the extension, handed to the app.
public struct ShareRequest: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let createdAt: Date
    public var share: IncomingShare
    public var destination: ShareDestination
    /// Per-recipient message ids and confirmations for shares submitted by the system extension.
    public var delivery: ShareDeliveryState?

    public init(id: UUID = UUID(), createdAt: Date = Date(), share: IncomingShare, destination: ShareDestination, delivery: ShareDeliveryState? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.share = share
        self.destination = destination
        self.delivery = delivery
    }

    /// Shares older than a day are dropped instead of sent by surprise.
    public static let lifetime: TimeInterval = 24 * 60 * 60

    public func expired(at now: Date = Date()) -> Bool { now.timeIntervalSince(createdAt) > Self.lifetime }

    /// `socialhub://share/<id>`: opens the app on this share.
    public var appURL: URL { URL(string: "socialhub://share/\(id.uuidString.lowercased())")! }

    /// The share id in `socialhub://share/<id>`, else nil.
    public static func id(from url: URL) -> UUID? {
        guard url.scheme == "socialhub", url.host == "share" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 1 else { return nil }
        return UUID(uuidString: parts[0])
    }
}

/// A share can be interrupted between recipients or between the text, link, and voice
/// messages of one recipient. Record the id before sending so a retry uses the same core id.
public struct ShareDeliveryState: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable {
        public let id: String
        public var sent: Bool
    }

    public var parts: [String: [String: Part]] = [:]
    public var needsRetry = false
    public var staged: [String: [JSONValue]]?
    public var accountID: String?
    public init() {}

    public mutating func prepare(recipient: String, part: String) -> Part {
        if let pending = parts[recipient]?[part] { return pending }
        let pending = Part(id: UUID().uuidString.lowercased(), sent: false)
        parts[recipient, default: [:]][part] = pending
        return pending
    }

    public mutating func acknowledge(recipient: String, part: String) {
        parts[recipient]?[part]?.sent = true
    }
}

/// What a share provider offered for one attachment, before it is read.
public enum RawSharedItem: Equatable, Sendable {
    /// A web (or other non-file) URL.
    case url(URL)
    /// Plain text.
    case text(String)
    /// A file: its name, the type identifiers it was offered as, size and where it was copied.
    case file(name: String, typeIdentifiers: [String], byteCount: Int, path: String)
}

public enum ShareIntake {
    /// At most this many files per share (the share sheet's activation rule says the same).
    public static let maxFiles = 10
    /// The same source limits as the chat composer.
    public static func fileSizeLimit(name: String, kind: SharedItemKind) -> Int {
        switch kind {
        case .image: PostMediaLimits.maxFileBytes
        case .video: Int(clamping: PostMediaLimits.maxVideoSourceBytes)
        case .pdf: ChatFilesLogic.maxDocumentBytes
        default: ChatFilesLogic.isDocument(name) ? ChatFilesLogic.maxDocumentBytes : ChatFilesLogic.maxBytes
        }
    }

    /// The kind of a file from the type identifiers it was offered as, else its extension.
    public static func kind(typeIdentifiers: [String], name: String) -> SharedItemKind {
        #if canImport(UniformTypeIdentifiers)
        let types = typeIdentifiers.compactMap { UTType($0) }
        if types.contains(where: { $0.conforms(to: .pdf) }) { return .pdf }
        if types.contains(where: { $0.conforms(to: .image) }) { return .image }
        if types.contains(where: { $0.conforms(to: .movie) || $0.conforms(to: .video) }) { return .video }
        #endif
        let ids = typeIdentifiers.map { $0.lowercased() }
        if ids.contains("com.adobe.pdf") { return .pdf }
        if ids.contains(where: imageTypes.contains) { return .image }
        if ids.contains(where: videoTypes.contains) { return .video }
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        return .file
    }

    /// The MIME type for a file of this kind and name.
    public static func mimeType(name: String, kind: SharedItemKind) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if let known = mimeTypes[ext] { return known }
        switch kind {
        case .image: return "image/jpeg"
        case .video: return "video/mp4"
        case .pdf: return "application/pdf"
        default: return "application/octet-stream"
        }
    }

    /// Builds the share from the provider items. `title` is the host's title for the content
    /// (Safari: the page title). A text that is only a web link becomes the link; the first web
    /// link wins and later ones stay in the text; a title equal to a text is dropped.
    public static func parse(_ items: [RawSharedItem], title: String? = nil) -> IncomingShare {
        var share = IncomingShare()
        var texts: [String] = []
        for item in items {
            switch item {
            case .url(let url):
                if url.isFileURL { continue }
                if share.url == nil, webLink(url) != nil { share.url = url } else { texts.append(url.absoluteString) }
            case .text(let raw):
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                if let only = singleLink(text) {
                    if share.url == nil { share.url = only } else if only != share.url { texts.append(text) }
                } else {
                    texts.append(text)
                }
            case let .file(name, typeIdentifiers, byteCount, path):
                guard share.files.count < maxFiles else { continue }
                let kind = kind(typeIdentifiers: typeIdentifiers, name: name)
                share.files.append(IncomingShareFile(name: name.isEmpty ? "file" : name, kind: kind,
                                                     mimeType: mimeType(name: name, kind: kind),
                                                     byteCount: byteCount, path: path))
            }
        }
        if !share.files.isEmpty { return IncomingShare(files: share.files) }
        if share.url == nil, let text = texts.first, let found = firstLink(in: text) { share.url = found }
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        // Some apps pass the text itself as the title: keep the text, drop the title.
        share.title = (cleanTitle?.isEmpty ?? true) || texts.contains(cleanTitle ?? "") ? nil : cleanTitle
        let joined = texts.filter { $0 != share.url?.absoluteString }
        share.text = joined.isEmpty ? nil : joined.joined(separator: "\n")
        return share
    }

    /// The URL if it is an http(s) link with a host.
    public static func webLink(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// The text is exactly one web link (spaces around allowed).
    public static func singleLink(_ text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text) else { return nil }
        return webLink(url)
    }

    /// The first http(s) link inside a text (trailing punctuation stays out of it).
    public static func firstLink(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: #"https?://[^\s<>"']+"#, options: [.caseInsensitive]) else { return nil }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            var candidate = String(text[range])
            while let last = candidate.last, ".,;:!?)]}»”’".contains(last) {
                // Keep a closing bracket that belongs to the link ("…/Foo_(bar)").
                if last == ")", candidate.filter({ $0 == "(" }).count >= candidate.filter({ $0 == ")" }).count { break }
                candidate.removeLast()
            }
            if let url = URL(string: candidate), webLink(url) != nil { return url }
        }
        return nil
    }

    private static let imageTypes: Set<String> = [
        "public.image", "public.jpeg", "public.png", "public.heic", "public.heif", "com.compuserve.gif",
        "org.webmproject.webp", "public.tiff", "com.microsoft.bmp",
    ]
    private static let videoTypes: Set<String> = [
        "public.movie", "public.video", "public.mpeg-4", "com.apple.quicktime-movie", "public.avi",
        "public.3gpp", "com.apple.m4v-video",
    ]
    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp"]
    private static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "avi", "3gp", "webm"]
    private static let mimeTypes: [String: String] = [
        "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "heic": "image/heic", "heif": "image/heif",
        "gif": "image/gif", "webp": "image/webp", "tif": "image/tiff", "tiff": "image/tiff", "bmp": "image/bmp",
        "mov": "video/quicktime", "mp4": "video/mp4", "m4v": "video/x-m4v", "webm": "video/webm", "3gp": "video/3gpp",
        "avi": "video/x-msvideo", "pdf": "application/pdf", "txt": "text/plain", "zip": "application/zip",
        "doc": "application/msword", "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
        "key": "application/vnd.apple.keynote", "pages": "application/vnd.apple.pages", "csv": "text/csv",
        "ics": "text/calendar", "vcf": "text/vcard", "mp3": "audio/mpeg", "m4a": "audio/mp4",
    ]
}

/// Known event platforms: a shared link to one of them offers "New event" first.
public enum EventLinks {
    public static func isEventPage(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = url.path.lowercased()
        switch bare {
        case "lu.ma", "luma.com": return path.count > 1
        case "meetup.com": return path.contains("/events/")
        case "ra.co", "residentadvisor.net": return path.hasPrefix("/events/")
        default:
            // eventbrite.com, eventbrite.de, eventbrite.co.uk, …
            let labels = bare.split(separator: ".")
            return labels.first == "eventbrite" && path.hasPrefix("/e/")
        }
    }
}

// MARK: Chats in the share sheet

/// A chat the share sheet can send to. The app writes these (sealed, ShareInbox) for the
/// extension; names and pictures stay on this device.
public struct ShareTarget: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case direct, group, channel }
    public var id: String
    public var title: String
    public var kind: Kind
    /// Community name for a channel (searchable, shown under the title).
    public var subtitle: String?
    /// The person in a 1:1 chat (generated avatar seed).
    public var personId: String?
    /// The chat's picture as this device already shows it (a small JPEG): the person's profile
    /// picture or the group's photo. Nil: the generated avatar.
    public var avatar: Data?

    public init(id: String, title: String, kind: Kind, subtitle: String? = nil, personId: String? = nil, avatar: Data? = nil) {
        self.id = id
        self.title = title
        self.kind = kind
        self.subtitle = subtitle
        self.personId = personId
        self.avatar = avatar
    }

    /// Every chat this device can send to (not enrolling, not pending groups, not requests, not
    /// archived) in one list, most recent message first (pinning doesn't apply here); chats
    /// without messages come last (web `shareTargets`).
    public static func from(_ chats: [Conversation], activity: (Conversation) -> Date? = ChatActions.activity) -> [ShareTarget] {
        let ordered = chats.enumerated().map { ($0.offset, $0.element, activity($0.element)) }
            .sorted { a, b in
                switch (a.2, b.2) {
                case let (x?, y?) where x != y: return x > y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.0 < b.0
                }
            }
            .map(\.1)
        return ordered.compactMap { chat in
            guard chat.enrolling != true, chat.group?.pending != true, chat.request == nil,
                  chat.archived != true, !chat.personIds.isEmpty || chat.community != nil else { return nil }
            let kind: Kind = chat.community != nil ? .channel : GroupChats.isGroup(chat) ? .group : .direct
            return ShareTarget(id: chat.id, title: chat.title, kind: kind,
                               subtitle: chat.community?.title,
                               personId: kind == .direct ? chat.personIds.first : nil)
        }
    }
}

/// The sheet's one list (web `shareList`): every chat in order, or the ones matching the search.
public enum ShareTargetList {
    public static func list(_ targets: [ShareTarget], query: String = "") -> [ShareTarget] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? targets : targets.filter { SearchText.matches(query, $0.title, $0.subtitle) }
    }
}
