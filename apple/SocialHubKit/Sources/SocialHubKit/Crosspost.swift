// Cross-posting public posts to the author's other social media through Buffer
// (docs/specs/crossposting.md). Models and copy only: the Buffer connection (the key, channels,
// defaults, mode), the per-platform limit checks and sending live in the shared Rust core
// (`crosspost.rs`), reached through the live session's ops (LiveCrosspost.swift). The key goes
// into the core once and never comes back out: the app sees only its last four characters.
//
// Web counterparts: frontend/src/lib/crosspost.ts, frontend/src/lib/components/CrosspostPicker.tsx
// (`crosspostSummary`), BufferSettings.tsx, CrosspostStatus.tsx.
import Foundation

public struct PublicCrosspostLink: Codable, Hashable, Sendable {
    public var service: String
    public var url: String

    public init(service: String, url: String) {
        self.service = service
        self.url = url
    }
}

/// One Buffer channel (a connected Instagram, Mastodon, … profile).
public struct BufferChannel: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var organizationId: String
    public var accountHint: String?
    public var service: String
    public var type: String?
    public var name: String?
    public var handle: String?
    public var disconnected: Bool
    public var locked: Bool
    public var paused: Bool
    /// Instagram personal profiles and Facebook groups: Buffer reminds you to publish by hand.
    public var notificationOnly: Bool
    /// SocialHub can post to this kind of channel.
    public var supported: Bool

    public init(id: String, organizationId: String = "", service: String, type: String? = nil, name: String? = nil,
                handle: String? = nil, disconnected: Bool = false, locked: Bool = false, paused: Bool = false,
                notificationOnly: Bool = false, supported: Bool = true, accountHint: String? = nil) {
        self.id = id
        self.organizationId = organizationId
        self.service = service
        self.accountHint = accountHint
        self.type = type
        self.name = name
        self.handle = handle
        self.disconnected = disconnected
        self.locked = locked
        self.paused = paused
        self.notificationOnly = notificationOnly
        self.supported = supported
    }

    public init?(_ json: JSONValue) {
        guard let id = json["id"].text, let service = json["service"].text else { return nil }
        self.init(id: id, organizationId: json["organization_id"].string ?? "", service: service,
                  type: json["type"].text, name: json["name"].text, handle: json["handle"].text,
                  disconnected: json["disconnected"].bool ?? false, locked: json["locked"].bool ?? false,
                  paused: json["paused"].bool ?? false, notificationOnly: json["notification_only"].bool ?? false,
                  supported: json["supported"].bool ?? false, accountHint: json["account_hint"].text)
    }

    /// The channel's name, else its handle, else the network (web `channelName`).
    public var displayName: String { name ?? handle ?? Crosspost.serviceName(service) }
    /// The author can choose it (web `usable`).
    public var usable: Bool { supported && !disconnected && !locked }
}

/// "Post now" or "Add to queue" in Buffer.
public enum CrosspostMode: String, Codable, CaseIterable, Sendable {
    case now, queue
}

public enum CrosspostProvider: String, Sendable {
    case buffer, discord, telegram
    public var name: String { Crosspost.serviceName(rawValue) }
}

public struct BufferAccount: Equatable, Identifiable, Sendable {
    public let id: String
    public let keyHint: String
    public let provider: CrosspostProvider
    public let name: String?

    public init(id: String, keyHint: String, provider: CrosspostProvider = .buffer, name: String? = nil) {
        self.id = id
        self.keyHint = keyHint
        self.provider = provider
        self.name = name
    }

    init?(_ json: JSONValue) {
        guard let id = json["id"].text else { return nil }
        self.init(id: id, keyHint: json["key_hint"].string ?? "",
                  provider: CrosspostProvider(rawValue: json["provider"].string ?? "") ?? .buffer, name: json["name"].text)
    }
}

/// The connection as the core shows it (never the key).
public struct BufferConnection: Equatable, Sendable {
    public var connected: Bool
    public var keyHint: String
    public var accounts: [BufferAccount]
    public var channels: [BufferChannel]
    public var defaults: [String]
    public var mode: CrosspostMode

    public static let disconnected = BufferConnection(connected: false)

    public init(connected: Bool, keyHint: String = "", channels: [BufferChannel] = [], defaults: [String] = [],
                mode: CrosspostMode = .now, accounts: [BufferAccount]? = nil) {
        self.connected = connected
        self.keyHint = keyHint
        self.accounts = accounts ?? (connected ? [BufferAccount(id: "", keyHint: keyHint)] : [])
        self.channels = channels
        self.defaults = defaults
        self.mode = mode
    }

    public init(_ json: JSONValue) {
        self.init(connected: json["connected"].bool ?? false, keyHint: json["key_hint"].string ?? "",
                  channels: (json["channels"].array ?? []).compactMap(BufferChannel.init),
                  defaults: (json["defaults"].array ?? []).compactMap(\.text),
                  mode: CrosspostMode(rawValue: json["mode"].string ?? "") ?? .now,
                  accounts: json["accounts"].array?.compactMap(BufferAccount.init))
    }

    /// Channels the author can choose, and the rest (unsupported, disconnected or locked in Buffer).
    public var choosable: [BufferChannel] { channels.filter(\.usable) }
    public var other: [BufferChannel] { channels.filter { !$0.usable } }
    /// The defaults that are still choosable.
    public var usableDefaults: [String] { defaults.filter { id in choosable.contains { $0.id == id } } }
}

/// What a platform would refuse (`block`: the channel is skipped) or might change (`warn`).
public struct CrosspostProblem: Hashable, Sendable {
    public var blocks: Bool
    public var text: String
    public var constraint: String?
    public var attachment: Int?

    public init(blocks: Bool, text: String, constraint: String? = nil, attachment: Int? = nil) {
        self.blocks = blocks
        self.text = text
        self.constraint = constraint
        self.attachment = attachment
    }

    /// The core's `crosspost_check` answer: `{channel id: [{level, text}]}`.
    public static func parse(_ json: JSONValue) -> [String: [CrosspostProblem]] {
        var out: [String: [CrosspostProblem]] = [:]
        for (id, list) in json.object ?? [:] {
            out[id] = (list.array ?? []).compactMap { item in
                item["text"].text.map { CrosspostProblem(blocks: item["level"].string == "block", text: $0,
                                                         constraint: item["constraint"].text, attachment: item["attachment"].int) }
            }
        }
        return out
    }
}

/// One channel's result on a post (author only).
public struct CrosspostRow: Codable, Hashable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case pending, sending, sent, queued, failed }
    public var channelId: String
    public var service: String
    public var label: String
    public var mode: CrosspostMode
    public var status: Status
    public var message: String?
    public var url: String?
    public var dueAt: Date?
    public var id: String { channelId }

    public init(channelId: String, service: String, label: String, mode: CrosspostMode = .now, status: Status,
                message: String? = nil, url: String? = nil, dueAt: Date? = nil) {
        self.channelId = channelId
        self.service = service
        self.label = label
        self.mode = mode
        self.status = status
        self.message = message
        self.url = url
        self.dueAt = dueAt
    }

    public init?(_ json: JSONValue) {
        guard let channel = json["channel_id"].text else { return nil }
        self.init(channelId: channel, service: json["service"].string ?? "", label: json["label"].string ?? channel,
                  mode: CrosspostMode(rawValue: json["mode"].string ?? "") ?? .now,
                  status: Status(rawValue: json["status"].string ?? "") ?? .pending,
                  message: json["message"].text, url: json["url"].text.flatMap(Crosspost.httpsURL),
                  dueAt: json["due_at"].text.flatMap(Crosspost.date))
    }

    public static func list(_ json: JSONValue) -> [CrosspostRow] { (json.array ?? []).compactMap(CrosspostRow.init) }
}

/// The result of sending or retrying: the post's rows; `waiting` while the post isn't published yet.
public struct CrosspostResult: Sendable {
    public var rows: [CrosspostRow]
    public var waiting: Bool
    public init(rows: [CrosspostRow], waiting: Bool = false) {
        self.rows = rows
        self.waiting = waiting
    }
    public init(_ json: JSONValue) {
        self.init(rows: CrosspostRow.list(json["crossposts"]), waiting: json["waiting"].bool ?? false)
    }
}

/// Copy and small presentation rules, the same as the web's.
public enum Crosspost {
    public static let maxTargets = 10
    public static let keyURL = URL(string: "https://publish.buffer.com/settings/api")!
    /// At most this often, pending cross-posts are sent after the app comes back (web `resumeSoon`).
    public static let resumeInterval: TimeInterval = 120

    public static let serviceNames: [String: String] = [
        "bluesky": "Bluesky", "facebook": "Facebook", "instagram": "Instagram", "linkedin": "LinkedIn",
        "mastodon": "Mastodon", "threads": "Threads", "twitter": "X", "pinterest": "Pinterest", "youtube": "YouTube",
        "tiktok": "TikTok", "googlebusiness": "Google Business", "substack": "Substack", "startPage": "Start Page",
        "whatsapp": "WhatsApp",
    ]
    public static func isDirect(_ service: String) -> Bool { service == "discord" || service == "telegram" }

    public static func serviceName(_ service: String) -> String { serviceNames[service] ?? CrosspostProvider(rawValue: service).map { $0.rawValue.capitalized } ?? service }
    /// The letter on the original badge (no platform logos).
    public static func badge(_ service: String) -> String {
        let name = serviceName(service)
        return name == "X" ? "X" : String(name.prefix(1))
    }

    // Settings (web BufferSettings.tsx).
    public static let settingsTitle = "Cross-posting"
    public static let intro = "Also post your public posts to your other social media through your own Buffer account (Instagram, Mastodon, Bluesky, LinkedIn, X, Threads, Facebook)."
    public static let steps = [
        "In Buffer, open Settings → API and create a new key.",
        "Give it the permissions for posts, assets (media) and account.",
        "Paste the key here. Buffer shows it only once.",
    ]
    public static let notice = "When you choose Buffer channels for a public post, SocialHub sends the post’s text and its photos or video (full quality, without metadata such as location) to Buffer, which publishes them on the platforms you chose under their own rules. Met and close-friends posts are never sent. Your keys are stored end-to-end encrypted with your settings; SocialHub’s server passes the matching key to Buffer for each request and never stores it."
    public static let unavailableIntro = "Cross-post your public posts to Instagram, Mastodon, Bluesky, LinkedIn, X, Threads and Facebook through your own Buffer account."
    public static let needsAccount = "Buffer needs a SocialHub account. Log in or create one first."
    public static let notInDemo = "Not available in this demo: public posts and Buffer need a SocialHub account."
    public static let defaultsHint = "Chosen for every new public post. The composer remembers your last choice here."
    public static let noChannels = "No channels SocialHub can post to yet. Connect Instagram, Mastodon, Bluesky, LinkedIn, X, Threads or Facebook in Buffer, then refresh."
    public static let disconnectNote = "Disconnecting removes the key from all your devices. Posts already sent stay on the other platforms."
    public static let disconnected = "Buffer account disconnected."

    public static func channelNetwork(_ channel: BufferChannel) -> String {
        serviceName(channel.service) + (channel.accountHint.map { " · Buffer key ending \($0)" } ?? "")
    }

    /// "Mastodon · reminder in the Buffer app", "Pinterest · not supported yet".
    public static func channelDetail(_ channel: BufferChannel) -> String {
        var text = channelNetwork(channel)
        if !channel.usable {
            text += " · " + (!channel.supported ? "not supported yet" : channel.disconnected ? "disconnected in Buffer" : "locked in Buffer")
            return text
        }
        if channel.notificationOnly { text += " · reminder in the Buffer app" }
        if channel.paused { text += " · queue paused" }
        return text
    }

    public static func modeLabel(_ mode: CrosspostMode) -> String {
        switch mode {
        case .now: "Post immediately"
        case .queue: "Add to Buffer queue"
        }
    }

    // Composer (web PostComposer.tsx, CrosspostPicker.tsx).
    public static let buttonLabel = "Also post to…"
    public static let pickerTitle = "Also post to, through Buffer"
    public static let pickerNote = "Buffer gets the post’s text and its photos or video and publishes them under each platform’s rules."
    public static let pickerEmpty = "No Buffer channels SocialHub can post to. Add them in Buffer, then refresh in Settings → Connected accounts."
    public static let privateReason = "Also post to… is for public posts only: it would make this post public."

    /// "Also post to: 2 Buffer channels" once channels are chosen.
    public static func buttonAccessibility(_ count: Int) -> String {
        count > 0 ? "Also post to: \(count) Buffer \(count == 1 ? "channel" : "channels")" : buttonLabel
    }

    /// The channels that would be sent (a blocking problem skips one).
    public static func targets(_ selected: [String], problems: [String: [CrosspostProblem]]) -> [String] {
        selected.filter { !(problems[$0] ?? []).contains { $0.blocks && $0.constraint != "text" } }
    }

    public static func textIssue(_ selected: [String], problems: [String: [CrosspostProblem]]) -> CrosspostProblem? {
        targets(selected, problems: problems).flatMap { problems[$0] ?? [] }
            .first { $0.blocks && $0.constraint == "text" }
    }

    public static func attachmentNotes(channels: [BufferChannel], selected: [String],
                                       problems: [String: [CrosspostProblem]], media: [PreparedPostMedia]) -> [String] {
        channels.filter { selected.contains($0.id) }.compactMap { channel in
            guard let issue = problems[channel.id]?.first(where: { $0.attachment != nil }),
                  let index = issue.attachment, media.indices.contains(index) else { return nil }
            let file = media[index].isVideo ? "the video" : "photo \(index + 1)"
            return "\(serviceName(channel.service)) turned off: \(issue.text). Remove \(file) to post there too."
        }
    }

    /// The line under the composer's tools (web `crosspostSummary`).
    public static func summary(channels: [BufferChannel], selected: [String], problems: [String: [CrosspostProblem]],
                               mode: CrosspostMode) -> String {
        let chosen = channels.filter { selected.contains($0.id) }
        guard !chosen.isEmpty else { return "" }
        let sending = chosen.filter { !(problems[$0.id] ?? []).contains(where: \.blocks) }
        let skipped = chosen.count - sending.count
        var parts: [String] = []
        if !sending.isEmpty {
            parts.append("Also posting to \(sending.map { serviceName($0.service) }.joined(separator: ", ")) via Buffer\(mode == .queue ? " (queue)" : "").")
        }
        if skipped > 0 { parts.append("\(skipped) \(skipped == 1 ? "channel" : "channels") will be skipped: see Also post to.") }
        return parts.joined(separator: " ")
    }

    /// Toggling a channel in the picker (at most 10).
    public static func toggled(_ selected: [String], _ channel: String, on: Bool) -> [String] {
        on ? Array((selected.filter { $0 != channel } + [channel]).prefix(maxTargets)) : selected.filter { $0 != channel }
    }

    // Results (web CrosspostStatus.tsx, `statusText`, `sendCrossposts`).
    public static let statusTitle = "Also posted through Buffer"
    public static let statusOnlyYou = "only you see this"

    public static func statusText(_ row: CrosspostRow, timeZone: TimeZone = .current) -> String {
        switch row.status {
        case .sent:
            if isDirect(row.service) { return "Sent" }
            return row.mode == .now ? "Sent to Buffer to post now" : "Sent"
        case .queued:
            if let message = row.message { return message }
            guard let due = row.dueAt else { return row.mode == .now ? "Buffer is publishing this post…" : "In your Buffer queue" }
            return "In your Buffer queue for \(dueText(due, timeZone: timeZone))"
        case .failed: return row.message.map { "Failed: \($0)" } ?? "Failed"
        case .sending: return "Sending…"
        case .pending: return "Waiting until your post is published"
        }
    }

    /// "6 Dec, 09:00" (web `toLocaleString("en-GB", {day, month: short, hour, minute})`).
    public static func dueText(_ date: Date, timeZone: TimeZone = .current) -> String {
        SharedFormatters.string(date, .format("d MMM, HH:mm"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
    }

    /// The toast after sending (web `sendCrossposts`).
    public static func sentMessage(_ result: CrosspostResult, mode: CrosspostMode) -> String {
        if result.waiting { return "Your post will be cross-posted once it’s published." }
        if result.rows.contains(where: { $0.status == .pending || $0.status == .sending }) {
            return "Some channels are still waiting. See your post for the results."
        }
        let failed = result.rows.filter { $0.status == .failed }.count
        let count = result.rows.count
        let channels = "\(count) \(count == 1 ? "channel" : "channels")"
        let direct = result.rows.contains { isDirect($0.service) }
        if failed > 0 { return "\(direct ? "" : "Buffer: ")\(failed) of \(channels) failed. See your post to retry." }
        if result.rows.contains(where: { $0.status == .queued && $0.mode == .now }) {
            return "Buffer is publishing your post. See your post for the result."
        }
        if direct { return "Sent to \(channels)." }
        return mode == .queue ? "Added to your Buffer queue for \(channels)." : "Sent to Buffer for \(channels)."
    }

    /// A sentence for a failed Buffer action (web `bufferError`), from the core's error text.
    /// A pasted or typed key cleaned up: surrounding whitespace, line breaks and quotes go (web
    /// `cleanKey`). The shared core checks the same format again before sending.
    public static func cleanKey(_ raw: String) -> String {
        let quotes = CharacterSet(charactersIn: "\"'“”‘’")
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: quotes)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Why a cleaned key can't be a Buffer API key (core `api_key`: 8–512 visible characters), or ""
    /// (web `keyProblem`).
    public static func keyProblem(_ key: String) -> String {
        if key.isEmpty { return "" }
        if key.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }) {
            return "This doesn’t look like a Buffer API key: it has spaces or line breaks in it. Copy just the key."
        }
        if !key.unicodeScalars.allSatisfy({ (0x21...0x7e).contains($0.value) }) {
            return "This doesn’t look like a Buffer API key: it has characters a key doesn’t use. Copy just the key."
        }
        if key.count < 8 { return "This key is too short. Copy the whole key from Buffer." }
        if key.count > 512 { return "This is too long for a Buffer API key. Copy just the key." }
        return ""
    }

    public static func errorText(_ error: Error, fallback: String = "Couldn’t reach Buffer. Try again.") -> String {
        errorText(String(describing: error), fallback: fallback)
    }

    public static func errorText(_ code: String, fallback: String = "Couldn’t reach Buffer. Try again.") -> String {
        if code.contains("buffer_key_invalid") { return "Buffer didn’t accept this API key. Check that you copied the whole key." }
        if code.contains("buffer_key_scope") { return "This key lacks a permission. Create a key with the posts, assets and account permissions." }
        if code.contains("buffer_rate_limited") { return "Buffer’s request limit is reached. Try again in a few minutes." }
        if code.contains("buffer_account_limit") { return "You can connect up to five accounts or channels." }
        if code.contains("crosspost_destination_invalid") { return "Check the webhook URL or bot token and channel’s posting permissions." }
        if code.contains("crosspost_destination_now_only") { return "Discord and Telegram require Post immediately in Connected accounts." }
        if code.contains("crosspost_destination_rate_limited") { return "This service is rate limiting the channel. Try again in a few minutes." }
        if code.contains("buffer_not_connected") { return "Connect Buffer in Settings → Connected accounts first." }
        if code.contains("account_required") { return "Buffer needs a SocialHub account." }
        if code.contains("crosspost_public_only") { return "Only public posts can be sent to Buffer." }
        if code.contains("rate_limited") { return "Too many requests. Try again in a minute." }
        return fallback
    }

    static func httpsURL(_ text: String) -> String? { text.hasPrefix("https://") ? text : nil }

    static func date(_ text: String) -> Date? { SharedFormatters.parseISO(text) }
}
