// Media sync (docs/specs/media-sync.md): media lives on the devices, the server only relays.
// The Foundation-only part of the Apple side: how stored files are named, which sizes an item
// needs before it is acknowledged, the auto-download settings (the decision itself is the core's
// `media_policy`), the unknown-sender rule, the storage screen's sums, the transfer progress text
// and the copy shared by the bubbles, the viewer and Settings → Storage & data.
//
// Web counterparts: frontend/src/lib/media-store.ts, frontend/src/lib/media-sync.ts (copy,
// progress, "N more days"), the Storage settings page; core crates/socialhub-client-core/src/
// media_sync.rs (`media_policy`, `default_settings`, `item_key`, `PARTS`).
import Foundation

public enum MediaSyncLogic {
    /// Larger files always wait for a tap (core `BIG_FILE`).
    public static let bigFile = 100 * 1024 * 1024
    /// The auto-download choices on this device (UserDefaults; `socialhub…` keys are wiped on sign-out).
    public static let settingsKey = "socialhub.mediaAutoDownload"

    // MARK: Copy (the same sentences as the web)

    public enum Copy {
        public static var notAvailable: String { L10n.MediaSync.notAvailable }
        public static var request: String { L10n.MediaSync.request }
        public static var requested: String { L10n.MediaSync.requested }
        public static var tapToDownload: String { L10n.MediaSync.tapToDownload }
        public static var download: String { L10n.MediaSync.download }
        public static var downloading: String { L10n.MediaSync.downloading }
        /// Settings group and page title.
        public static var settingsTitle: String { L10n.Settings.groupStorage }
        public static var autoDownload: String { L10n.Settings.autoDownload }
        public static var wifi: String { L10n.Settings.networkWifi }
        public static var cellular: String { L10n.Settings.networkCellular }
        public static var bigFileNote: String { L10n.Settings.bigFileNote }
        public static var unknownNote: String { L10n.Settings.unknownSenderNote }
        public static var storage: String { L10n.Settings.storageAppleTitle }
        public static var byChat: String { L10n.Settings.byChat }
        public static var largest: String { L10n.Settings.largestFiles }
        public static var deleteChat: String { L10n.Settings.deleteChatMedia }
        public static var deleteFile: String { L10n.Common.delete }
        public static var empty: String { L10n.Settings.storageEmptyApple }
        public static var storageNote: String { L10n.Settings.storageAppleNote }
        public static var choicesNote: String { L10n.Settings.choicesNoteApple }
        public static var deleteNote: String { L10n.Settings.deleteNoteApple }
        public static var deleteChatTitle: String { L10n.Settings.deleteChatTitle }
        public static var cancel: String { L10n.Common.cancel }
        /// "3 files (4.2 MB) from Lena leave this device. Messages stay, and other people and your
        /// other devices keep their copies."
        public static func deleteChatBody(files count: Int, bytes: Int, title: String) -> String {
            L10n.Settings.deleteChatBodyApple(files: files(count), size: MediaSyncLogic.format(bytes), chat: title)
        }
        public static var deletedToast: String { L10n.Settings.deletedFromDevice }
        public static var requestFailed: String { L10n.MediaSync.requestFailed }
        /// The composer's default retention line (was "Kept for 7 days").
        public static var keptDefault: String { L10n.MediaSync.keptDefault }
        public static var transferPrefix: String { L10n.MediaSync.transferring }

        /// "Transferring chats and media from your other device · 34 %".
        public static func transfer(percent: Int) -> String { L10n.MediaSync.transferringPercent(percent: percent) }
        /// "1 file", "12 files".
        public static func files(_ count: Int) -> String { L10n.Settings.storageFiles(count: count) }
        /// "4.2 MB used by 12 files".
        public static func total(_ bytes: Int, files count: Int) -> String {
            L10n.plain(L10n.Settings.storageUsedBy(count: count, size: MediaSyncLogic.format(bytes)))
        }
        /// Web only (no native app paired): "Available for 3 more days · Get the app to keep it".
        public static func moreDays(_ days: Int) -> String {
            days <= 0 ? L10n.MediaSync.availableUntilToday : L10n.MediaSync.availableDays(count: days)
        }
    }

    // MARK: Types and settings

    /// The settings type of a chat media item (core `setting_type`).
    public enum MediaType: String, CaseIterable, Codable, Sendable, Identifiable {
        case voice, photo, video, file
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .voice: L10n.Settings.mediaVoice
            case .photo: L10n.Settings.mediaPhotos
            case .video: L10n.Settings.mediaVideos
            case .file: L10n.Settings.mediaFiles
            }
        }
        public init(_ kind: ChatMedia.Kind) {
            switch kind {
            case .audio: self = .voice
            case .image: self = .photo
            case .video: self = .video
            case .file: self = .file
            }
        }
    }

    public enum Network: String, Codable, Sendable, CaseIterable {
        case wifi, cellular, offline
    }

    /// Auto-download per type and network (`true` = downloads by itself). Missing values use the
    /// defaults, like the core.
    public struct Settings: Codable, Equatable, Sendable {
        public var values: [String: [String: Bool]]
        public init(values: [String: [String: Bool]] = [:]) { self.values = values }

        /// Voice and photos always; videos and files on Wi-Fi only (core `default_settings`).
        public static let defaults: [MediaType: (wifi: Bool, cellular: Bool)] = [
            .voice: (true, true), .photo: (true, true), .video: (true, false), .file: (true, false),
        ]

        public func isOn(_ type: MediaType, _ network: Network) -> Bool {
            guard network != .offline else { return false }
            if let value = values[type.rawValue]?[network.rawValue] { return value }
            let base = Settings.defaults[type] ?? (true, false)
            return network == .wifi ? base.wifi : base.cellular
        }

        public mutating func set(_ type: MediaType, _ network: Network, _ on: Bool) {
            guard network != .offline else { return }
            values[type.rawValue, default: [:]][network.rawValue] = on
        }

        /// `settings` for the core's `media_policy`: every type and network spelled out.
        public var json: JSONValue {
            var out: [String: JSONValue] = [:]
            for type in MediaType.allCases {
                out[type.rawValue] = .object(["wifi": .bool(isOn(type, .wifi)), "cellular": .bool(isOn(type, .cellular))])
            }
            return .object(out)
        }

        public static func load(_ defaults: UserDefaults = .standard) -> Settings {
            guard let data = defaults.data(forKey: MediaSyncLogic.settingsKey),
                  let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
            return settings
        }

        public func save(_ defaults: UserDefaults = .standard) {
            if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: MediaSyncLogic.settingsKey) }
        }
    }

    // MARK: Keys and parts

    /// `chat/message/index`: how the core, the store and requests name one item (core `item_key`).
    public static func itemKey(chat: String, message: String, index: Int) -> String { "\(chat)/\(message)/\(index)" } // i18n-ignore: storage key

    /// A folder name for a chat or message id: kept when it is plain (letters, digits, `-`, `_`,
    /// `.`), else `x` + its UTF-8 bytes in hex, so no id can leave its folder.
    public static func pathComponent(_ id: String) -> String {
        let plain = !id.isEmpty && id != "." && id != ".." && !id.hasPrefix("x")
            && id.unicodeScalars.allSatisfy { ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || "-_.".unicodeScalars.contains($0) }
        if plain { return id }
        return "x" + id.utf8.map { String(format: "%02x", $0) }.joined()
    }

    /// One size's file in an item's folder: `<index>-<part>`.
    public static func fileName(index: Int, part: ChatMediaLogic.Part) -> String { "\(index)-\(part.rawValue)" }

    /// The sizes an item needs on this device before it is acknowledged (spec §1): photos thumb,
    /// feed and full; videos thumb, poster and full; voice messages and files the file itself.
    public static func neededParts(_ kind: ChatMedia.Kind, thumbnail: Bool = false) -> [ChatMediaLogic.Part] {
        switch kind {
        case .image: [.thumb, .feed, .full]
        case .video: [.thumb, .poster, .full]
        case .audio: [.full]
        case .file: thumbnail ? [.thumb, .full] : [.full]
        }
    }

    /// Where a size is read from in the store, best first: a video's feed is its poster, a
    /// photo's feed may be the full photo (the core serves the same fallbacks).
    public static func readOrder(_ kind: ChatMedia.Kind, _ part: ChatMediaLogic.Part) -> [ChatMediaLogic.Part] {
        switch (kind, part) {
        case (.image, .feed): [.feed, .full]
        case (.image, .poster): [.feed, .full]
        case (.video, .feed): [.feed, .poster]
        case (.video, .poster): [.poster, .feed]
        default: [part]
        }
    }

    /// The sizes a refill sends, in order: thumb, feed and poster first (those stored), full last
    /// (full triggers the upload). Empty without the full file: nothing can be sent.
    public static func refillOrder(_ stored: Set<ChatMediaLogic.Part>) -> [ChatMediaLogic.Part] {
        guard stored.contains(.full) else { return [] }
        return [ChatMediaLogic.Part.thumb, .feed, .poster].filter(stored.contains) + [.full]
    }

    /// Unknown senders (spec §1): message requests and link chats with someone not met or
    /// accepted. Their media never downloads by itself, whatever the settings.
    public static func isKnown(_ chat: Conversation, people: [Person]) -> Bool {
        if RequestChats.isRequestChat(chat) || chat.request != nil { return false }
        if chat.link != nil, chat.group == nil {
            guard let id = chat.personIds.first else { return false }
            return people.first { $0.id == id }?.connected == true
        }
        return true
    }

    /// A download that can't succeed because the server copy is gone (expired or deleted after
    /// every device acknowledged it): "Not available on this device" instead of a retry.
    public static func isGone(_ error: Error) -> Bool {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.hasPrefix("410") || raw.hasPrefix("404") || raw.contains("expired")
            || raw.contains("media_not_found") || raw.contains("object_not_found") || raw.contains("not_found")
    }

    // MARK: Progress and days

    /// 0…100, rounded down; a finished transfer is 100, nothing to do yet 0.
    public static func percent(received: Int, total: Int) -> Int {
        guard total > 0 else { return 0 }
        return min(100, max(0, received * 100 / total))
    }

    /// Whole days left until `until` (a part of a day counts as one), never below 0 (web-only line).
    public static func moreDays(until: Date, now: Date = Date()) -> Int {
        let seconds = until.timeIntervalSince(now)
        guard seconds > 0 else { return 0 }
        return Int((seconds / 86_400).rounded(.up))
    }

    /// The core's `at` (milliseconds since 1970; seconds for older values).
    public static func date(_ value: Double?) -> Date? {
        guard let value, value > 0 else { return nil }
        return Date(timeIntervalSince1970: value > 100_000_000_000 ? value / 1000 : value)
    }

    /// "820 KB", "4.2 MB", "1.3 GB".
    public static func format(_ bytes: Int) -> String {
        format(Int64(bytes))
    }

    public static func format(_ bytes: Int64) -> String {
        let gb = MediaCacheCap.gb
        if bytes >= gb { return "\(L10nFormat.number(Double(bytes) / Double(gb), fractionDigits: 1)) GB" } // i18n-ignore: unit
        return ChatFilesLogic.format(Int(clamping: bytes))
    }

    // MARK: Storage screen

    /// One stored size (the store's index; the demo's fixture list).
    public struct StoredFile: Codable, Hashable, Sendable {
        public var chat: String
        public var message: String
        public var index: Int
        public var part: String
        public var size: Int
        public var kind: ChatMedia.Kind
        /// When the message was sent (the storage screen's date).
        public var at: Date
        public init(chat: String, message: String, index: Int, part: String, size: Int, kind: ChatMedia.Kind, at: Date) {
            self.chat = chat; self.message = message; self.index = index; self.part = part
            self.size = size; self.kind = kind; self.at = at
        }
        public var itemKey: String { MediaSyncLogic.itemKey(chat: chat, message: message, index: index) }
    }

    /// One file as the storage screen lists it: every size of one item together.
    public struct UsageItem: Hashable, Sendable, Identifiable {
        public var chat: String
        public var message: String
        public var index: Int
        public var kind: ChatMedia.Kind
        public var size: Int
        public var at: Date
        public var id: String { MediaSyncLogic.itemKey(chat: chat, message: message, index: index) }
    }

    public struct ChatUsage: Hashable, Sendable, Identifiable {
        public var chat: String
        public var size: Int
        public var files: Int
        public var id: String { chat }
    }

    public struct Usage: Hashable, Sendable {
        public var total: Int
        /// Largest first.
        public var chats: [ChatUsage]
        /// Largest first, across chats.
        public var largest: [UsageItem]
        public var isEmpty: Bool { total == 0 && chats.isEmpty }
    }

    /// Total, per chat (largest first, with file counts) and the largest files.
    public static func usage(_ files: [StoredFile], largest limit: Int = 20) -> Usage {
        var items: [String: UsageItem] = [:]
        for file in files {
            let key = file.itemKey
            if var item = items[key] {
                item.size += file.size
                items[key] = item
            } else {
                items[key] = UsageItem(chat: file.chat, message: file.message, index: file.index, kind: file.kind, size: file.size, at: file.at)
            }
        }
        var chats: [String: ChatUsage] = [:]
        for item in items.values {
            chats[item.chat, default: ChatUsage(chat: item.chat, size: 0, files: 0)].size += item.size
            chats[item.chat]?.files += 1
        }
        let order: (UsageItem, UsageItem) -> Bool = { $0.size != $1.size ? $0.size > $1.size : $0.id < $1.id }
        return Usage(total: items.values.reduce(0) { $0 + $1.size },
                     chats: chats.values.sorted { $0.size != $1.size ? $0.size > $1.size : $0.chat < $1.chat },
                     largest: Array(items.values.sorted(by: order).prefix(limit)))
    }
}

/// The demo's media sync fixtures (launch argument `-SHMediaSyncPreview`, like the web's
/// `?media-demo=native`; off by default so the regular demo and its tests stay as they are). The
/// same seeds as the web (frontend/src/lib/demo-media-sync.ts): pictures are drawn by the app's own
/// code (no external or licensed media), so they also work in media-off mode.
///
/// - Lena: a photo from 32 days ago whose server copy is gone ("Not available on this device",
///   "Request from your other device"; the demo's other device answers), and one from 3 days ago
///   the demo's stand-in server serves (then kept on this device).
/// - Christopher and Friday Makers: photos already kept on this device (the Storage screen).
/// - A profile-link chat from someone you haven't met (spokeandsteel.cc): a photo, a video and a
///   voice message that never load by themselves ("Tap to download").
public enum MediaSyncDemo {
    public static let previewArgument = "-SHMediaSyncPreview"
    /// Launch argument: the transfer banner at 34 % (49 items, 16 received, history received).
    public static let transferArgument = "-SHMediaTransferPreview"
    public static let linkChatId = "media-demo-link"
    public static let goneMessageId = "media-demo-lena-old"

    public struct Picture: Hashable, Sendable {
        public var seed: Int
        public var width: Int
        public var height: Int
    }

    public struct Seed: Hashable, Sendable {
        public var chat: String
        public var id: String
        public var authorId: String
        public var text: String
        public var daysAgo: Double
        public var pictures: [Picture]
        public var video = false
        public var voice = false
        /// The server copy is gone (older than 30 days).
        public var gone = false
        /// Already kept on this device when the demo starts.
        public var kept = false
    }

    public static let videoPicture = Picture(seed: 5, width: 1280, height: 720)

    public static let seeds: [Seed] = [
        Seed(chat: "lena", id: goneMessageId, authorId: "lena", text: "From the summer picnic", daysAgo: 32,
             pictures: [Picture(seed: 3, width: 1200, height: 900)], gone: true),
        Seed(chat: "lena", id: "media-demo-lena-recent", authorId: "lena", text: "The colours from Sunday", daysAgo: 3,
             pictures: [Picture(seed: 7, width: 1200, height: 1500)]),
        Seed(chat: "christopher", id: "media-demo-chris", authorId: "christopher", text: "The lamp, finished!", daysAgo: 9,
             pictures: [Picture(seed: 11, width: 1600, height: 1200), Picture(seed: 12, width: 1200, height: 1600),
                        Picture(seed: 13, width: 1400, height: 1400)], kept: true),
        Seed(chat: "makers", id: "media-demo-makers", authorId: "ellie", text: "Before and after the repair", daysAgo: 12,
             pictures: [Picture(seed: 21, width: 1600, height: 1000), Picture(seed: 22, width: 1600, height: 1000)], kept: true),
        Seed(chat: linkChatId, id: "media-demo-link-media", authorId: "jonas",
             text: "Here’s our route and a short clip from last week’s ride.", daysAgo: 1, // i18n-ignore: demo chat content
             pictures: [Picture(seed: 31, width: 1600, height: 1100)], video: true),
        Seed(chat: linkChatId, id: "media-demo-link-voice", authorId: "jonas", text: "", daysAgo: 1, pictures: [], voice: true),
    ]

    public static func isDemoMessage(_ id: String) -> Bool { id.hasPrefix("media-demo-") }

    /// The bubble items of a seed (`blur`: the blurred preview of a picture, a data URL).
    public static func media(_ seed: Seed, blur: (Picture) -> String?) -> [ChatMedia] {
        var out = seed.pictures.enumerated().map { offset, picture -> ChatMedia in
            var item = ChatMedia(kind: .image, width: picture.width, height: picture.height, blur: blur(picture),
                                 filename: "\(seed.id)-\(offset + 1).jpg", mime: "image/jpeg") // i18n-ignore: file name
            item.size = 180_000 + picture.seed * 9_000
            return item
        }
        if seed.video {
            var video = ChatMedia(kind: .video, width: videoPicture.width, height: videoPicture.height, duration: 14,
                                  blur: blur(videoPicture), filename: "ride.mp4", mime: "video/mp4")
            video.size = 8_400_000
            out.append(video)
        }
        if seed.voice {
            var voice = ChatMedia(kind: .audio, width: 1, height: 1, duration: 2, filename: "voice.wav", mime: "audio/wav")
            voice.size = 32_044
            voice.waveform = (0..<64).map { 60 + Int((abs(sin(Double($0) / 3)) * 160).rounded()) }
            out.append(voice)
        }
        return out
    }

    /// Adds the fixture chat and messages (once). Returns the pictures to keep in the store now
    /// (`kept` seeds), with when their message was sent.
    @discardableResult
    public static func seed(_ state: inout DemoState, now: Date = Date(), blur: (Picture) -> String?)
        -> [(chat: String, message: String, index: Int, picture: Picture, at: Date)] {
        let day: TimeInterval = 86_400
        if !state.conversations.contains(where: { $0.id == linkChatId }), let person = state.people.first(where: { $0.id == "jonas" }) {
            let at = now.addingTimeInterval(-day)
            var chat = Conversation(id: linkChatId, personIds: ["jonas"], title: person.name, unread: 1, messages: [
                Message(id: "media-demo-link-hello", authorId: "jonas", text: "Hi! I found your profile link at the repair café.",
                        time: "Yesterday", sentAt: at),
            ])
            chat.link = "received"
            state.conversations.append(chat)
        }
        var kept: [(chat: String, message: String, index: Int, picture: Picture, at: Date)] = []
        for seed in seeds {
            guard let c = state.conversations.firstIndex(where: { $0.id == seed.chat }),
                  !state.conversations[c].messages.contains(where: { $0.id == seed.id }) else { continue }
            let at = now.addingTimeInterval(-seed.daysAgo * day)
            let message = Message(id: seed.id, authorId: seed.authorId, text: seed.text,
                                  time: SharedFormatters.string(at, .template("dMMM")), sentAt: at, media: media(seed, blur: blur))
            // Older than the chat's own messages (the link chat: after its hello).
            let position = seed.chat == linkChatId ? state.conversations[c].messages.count
                : (state.conversations[c].messages.firstIndex { !isDemoMessage($0.id) } ?? state.conversations[c].messages.count)
            state.conversations[c].messages.insert(message, at: position)
            if seed.kept {
                for (index, picture) in seed.pictures.enumerated() { kept.append((seed.chat, seed.id, index, picture, at)) }
            }
        }
        return kept
    }

    /// The demo's stand-in server: what a size of a fixture item is, or why there is none.
    public enum Served: Equatable, Sendable {
        case picture(Picture, longest: Int)
        case tone
        /// `410`: the server copy is gone.
        case gone
        case missing
    }

    public static func served(chat: String, message: String, index: Int, part: ChatMediaLogic.Part) -> Served {
        guard let seed = seeds.first(where: { $0.id == message && $0.chat == chat }) else { return .missing }
        if seed.gone { return .gone }
        let longest = part == .thumb ? 480 : part == .full ? 2560 : 1280
        if index < seed.pictures.count { return .picture(seed.pictures[index], longest: longest) }
        if seed.voice { return .tone }
        // The demo video: its poster only (the demo has no generated clip).
        if part == .full { return .missing }
        return .picture(videoPicture, longest: longest)
    }

    /// A two-second 440 Hz tone (WAV, 8 kHz mono 16-bit): the demo voice message.
    public static func tone() -> Data {
        let rate = 8000, samples = rate * 2
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: Array(value.utf8)) }
        func u32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); u32(36 + samples * 2); text("WAVE"); text("fmt ")
        u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        text("data"); u32(samples * 2)
        for i in 0..<samples {
            let fade = min(1, Double(samples - i) / 800)
            let value = Int16(sin(Double(i) / Double(rate) * .pi * 2 * 440) * 6000 * fade)
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}
