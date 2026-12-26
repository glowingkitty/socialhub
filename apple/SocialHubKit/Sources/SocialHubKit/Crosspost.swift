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
    /// Text too long (`constraint == "text"`): the platform's limit, how far over, and the UTF-16
    /// offset where it stops counting (the core's `overflow_start`).
    public var limit: Int?
    public var overBy: Int?
    public var overFrom: Int?

    public init(blocks: Bool, text: String, constraint: String? = nil, attachment: Int? = nil,
                limit: Int? = nil, overBy: Int? = nil, overFrom: Int? = nil) {
        self.blocks = blocks
        self.text = text
        self.constraint = constraint
        self.attachment = attachment
        self.limit = limit
        self.overBy = overBy
        self.overFrom = overFrom
    }

    /// The core's `crosspost_check` answer: `{channel id: [{level, text}]}`.
    public static func parse(_ json: JSONValue) -> [String: [CrosspostProblem]] {
        var out: [String: [CrosspostProblem]] = [:]
        for (id, list) in json.object ?? [:] {
            out[id] = (list.array ?? []).compactMap { item in
                item["text"].text.map { CrosspostProblem(blocks: item["level"].string == "block", text: $0,
                                                         constraint: item["constraint"].text, attachment: item["attachment"].int,
                                                         limit: item["limit"].int, overBy: item["over_by"].int, overFrom: item["over_from"].int) }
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
        "bluesky": "Bluesky", "facebook": "Facebook", "instagram": "Instagram", "linkedin": "LinkedIn", // i18n-ignore: brand names
        "mastodon": "Mastodon", "threads": "Threads", "twitter": "X", "pinterest": "Pinterest", "youtube": "YouTube", // i18n-ignore: brand names
        "tiktok": "TikTok", "googlebusiness": "Google Business", "substack": "Substack", "startPage": "Start Page", // i18n-ignore: brand names
        "whatsapp": "WhatsApp", // i18n-ignore: brand names
    ]
    public static func isDirect(_ service: String) -> Bool { service == "discord" || service == "telegram" }

    public static func serviceName(_ service: String) -> String { serviceNames[service] ?? CrosspostProvider(rawValue: service).map { $0.rawValue.capitalized } ?? service }
    /// The letter on the original badge (no platform logos).
    public static func badge(_ service: String) -> String {
        let name = serviceName(service)
        return name == "X" ? "X" : String(name.prefix(1))
    }

    // Settings (web BufferSettings.tsx).
    public static var settingsTitle: String { L10n.Crosspost.title }
    public static var intro: String { L10n.Crosspost.intro }
    public static var steps: [String] { [L10n.Crosspost.step1Plain, L10n.Crosspost.step2, L10n.Crosspost.step3] }
    public static var notice: String { L10n.Crosspost.noticePlain }
    public static var unavailableIntro: String { L10n.Crosspost.unavailableIntro }
    public static var needsAccount: String { L10n.Crosspost.needsAccount }
    public static var notInDemo: String { L10n.Crosspost.notInDemo }
    public static var defaultsHint: String { L10n.Crosspost.defaultsHint }
    public static var noChannels: String { L10n.Crosspost.noChannels }
    public static var disconnectNote: String { L10n.Crosspost.disconnectNote }
    public static var disconnected: String { L10n.Crosspost.disconnected }

    public static func channelNetwork(_ channel: BufferChannel) -> String {
        serviceName(channel.service) + (channel.accountHint.map { " · " + L10n.Crosspost.accountKeyEnding(hint: $0) } ?? "")
    }

    /// "Mastodon · reminder in the Buffer app", "Pinterest · not supported yet".
    public static func channelDetail(_ channel: BufferChannel) -> String {
        var parts = [channelNetwork(channel)]
        if !channel.usable {
            parts.append(!channel.supported ? L10n.Crosspost.detailUnsupported
                : channel.disconnected ? L10n.Crosspost.detailDisconnected : L10n.Crosspost.detailLocked)
            return parts.joined(separator: " · ")
        }
        if channel.notificationOnly { parts.append(L10n.Crosspost.detailReminder) }
        if channel.paused { parts.append(L10n.Crosspost.detailPaused) }
        return parts.joined(separator: " · ")
    }

    public static func modeLabel(_ mode: CrosspostMode) -> String {
        switch mode {
        case .now: L10n.Crosspost.modeNow
        case .queue: L10n.Crosspost.modeQueue
        }
    }

    // Composer (web PostComposer.tsx, CrosspostPicker.tsx).
    public static var buttonLabel: String { L10n.Crosspost.buttonLabel }
    public static var pickerTitle: String { L10n.Crosspost.pickerTitle }
    public static var pickerNote: String { L10n.Crosspost.pickerNote }
    public static var pickerEmpty: String { L10n.Crosspost.pickerEmpty }
    public static var privateReason: String { L10n.Crosspost.privateReason }

    /// "Also post to: 2 Buffer channels" once channels are chosen.
    public static func buttonAccessibility(_ count: Int) -> String {
        count > 0 ? L10n.Crosspost.buttonCount(count: count) : buttonLabel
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
            let service = serviceName(channel.service)
            let number = String(index + 1)
            return media[index].isVideo
                ? L10n.Crosspost.turnedOffVideo(service: service, problem: issue.text)
                : L10n.Crosspost.turnedOffPhoto(service: service, problem: issue.text, number: number)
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
            let services = sending.map { serviceName($0.service) }.joined(separator: ", ")
            parts.append(mode == .queue ? L10n.Composer.alsoPostingToQueue(services: services) : L10n.Composer.alsoPostingTo(services: services))
        }
        if skipped > 0 { parts.append(L10n.Crosspost.skipped(count: skipped)) }
        return parts.joined(separator: " ")
    }

    /// Toggling a channel in the picker (at most 10).
    public static func toggled(_ selected: [String], _ channel: String, on: Bool) -> [String] {
        on ? Array((selected.filter { $0 != channel } + [channel]).prefix(maxTargets)) : selected.filter { $0 != channel }
    }

    // Results (web CrosspostStatus.tsx, `statusText`, `sendCrossposts`).
    public static var statusTitle: String { L10n.Crosspost.statusTitle }
    public static var statusOnlyYou: String { L10n.Crosspost.statusOnlyYou }

    public static func accountLabel(_ row: CrosspostRow) -> String? {
        let platform = serviceName(row.service)
        let prefix = "\(platform) · "
        let label = row.label.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.isEmpty || label == platform || label == row.service { return nil }
        return label.hasPrefix(prefix) ? String(label.dropFirst(prefix.count)) : label
    }

    public static func postPermalink(_ raw: String?) -> URL? {
        guard let raw, let parts = URLComponents(string: raw),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return nil }
        return parts.url
    }

    public static func statusText(_ row: CrosspostRow, timeZone: TimeZone = .current) -> String? {
        switch row.status {
        case .sent: return nil
        case .queued:
            if let message = row.message { return message }
            guard let due = row.dueAt else { return row.mode == .now ? L10n.Crosspost.statusPublishing : L10n.Crosspost.statusQueued }
            return L10n.Crosspost.statusQueuedFor(date: dueText(due, timeZone: timeZone))
        case .failed: return row.message.map { L10n.Crosspost.statusFailedReason(reason: $0) } ?? L10n.Crosspost.statusFailed
        case .sending: return L10n.Crosspost.statusSending
        case .pending: return L10n.Crosspost.statusWaiting
        }
    }

    /// "6 Dec, 09:00" (web `toLocaleString("en-GB", {day, month: short, hour, minute})`); other
    /// languages use their own order.
    public static func dueText(_ date: Date, timeZone: TimeZone = .current) -> String {
        if L10n.language == "en" {
            return SharedFormatters.string(date, .format("d MMM, HH:mm"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
        }
        return SharedFormatters.string(date, .template("dMMMHHmm"), locale: L10n.locale, timeZone: timeZone)
    }

    /// The toast after sending (web `sendCrossposts`).
    public static func sentMessage(_ result: CrosspostResult, mode: CrosspostMode) -> String {
        if result.waiting { return L10n.Crosspost.sendWaiting }
        if result.rows.contains(where: { $0.status == .pending || $0.status == .sending }) {
            return L10n.Crosspost.sendSomeWaiting
        }
        let failed = result.rows.filter { $0.status == .failed }.count
        let count = result.rows.count
        let direct = result.rows.contains { isDirect($0.service) }
        if failed > 0 {
            return direct ? L10n.Crosspost.sendFailedDirect(total: count, failed: L10nFormat.number(failed))
                : L10n.Crosspost.sendFailed(total: count, failed: L10nFormat.number(failed))
        }
        if result.rows.contains(where: { $0.status == .queued && $0.mode == .now }) {
            return L10n.Crosspost.sendPublishing
        }
        if direct { return L10n.Crosspost.sendDirect(count: count) }
        return mode == .queue ? L10n.Crosspost.sendQueued(count: count) : L10n.Crosspost.sendSent(count: count)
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
            return L10n.Crosspost.keyHasSpaces
        }
        if !key.unicodeScalars.allSatisfy({ (0x21...0x7e).contains($0.value) }) {
            return L10n.Crosspost.keyBadChars
        }
        if key.count < 8 { return L10n.Crosspost.keyTooShort }
        if key.count > 512 { return L10n.Crosspost.keyTooLong }
        return ""
    }

    public static func errorText(_ error: Error, fallback: String = L10n.Crosspost.errorReach) -> String {
        errorText(String(describing: error), fallback: fallback)
    }

    public static func errorText(_ code: String, fallback: String = L10n.Crosspost.errorReach) -> String {
        if code.contains("buffer_key_invalid") { return L10n.Crosspost.errorKeyInvalid }
        if code.contains("buffer_key_scope") { return L10n.Crosspost.errorKeyScope }
        if code.contains("buffer_rate_limited") { return L10n.Crosspost.errorRateLimitedBuffer }
        if code.contains("buffer_account_limit") { return L10n.Crosspost.errorAccountLimit }
        if code.contains("crosspost_destination_invalid") { return L10n.Crosspost.errorDirectCredential }
        if code.contains("crosspost_destination_now_only") { return L10n.Crosspost.errorDirectNowOnly }
        if code.contains("crosspost_destination_rate_limited") { return L10n.Crosspost.errorDirectRateLimited }
        if code.contains("buffer_not_connected") { return L10n.Crosspost.errorNotConnected }
        if code.contains("account_required") { return L10n.Crosspost.errorAccountRequired }
        if code.contains("crosspost_public_only") { return L10n.Crosspost.errorPublicOnly }
        if code.contains("rate_limited") { return L10n.Crosspost.errorRateLimited }
        return fallback
    }

    static func httpsURL(_ text: String) -> String? { text.hasPrefix("https://") ? text : nil }

    static func date(_ text: String) -> Date? { SharedFormatters.parseISO(text) }
}
