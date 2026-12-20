// The private sticker library (docs/specs/stickers.md): the built-in packs plus the person's own
// and Telegram-imported packs. Live accounts keep their packs end-to-end encrypted in the shared
// core (owner records synced between devices, `LiveStickerStore`); the fixture demo keeps them
// in files on this device (`LocalStickerStore`). Guests have only the built-in packs. Recently
// used stickers are remembered per device (UserDefaults in the app, up to 24).
//
// Image preparation (ImageIO/Core Graphics) lives in the app (Features/Chats/Stickers); this
// file holds the Foundation-only parts: models, the link parser, the first-bytes check, error
// texts, the recent list, the stores and the import loops.
//
// Web counterparts: frontend/src/lib/sticker-library.ts (models, ERRORS, recentStickers,
// addImages, importTelegramPack, demoStickerStore, telegramPackName),
// frontend/src/lib/sticker-convert.ts (sniff, animatedGif, STICKER_PX),
// frontend/src/lib/backend/stickers-real.ts (the core ops)
import Foundation

public enum StickerFormat: String, Codable, Equatable, Sendable, CaseIterable {
    case webp, png, apng, gif, tgs, webm

    public var mime: String {
        switch self {
        case .webp: "image/webp"
        case .png: "image/png"
        case .apng: "image/apng"
        case .gif: "image/gif"
        case .tgs: "application/x-tgsticker"
        case .webm: "video/webm"
        }
    }
}

public enum StickerPart: String, Codable, Equatable, Sendable { case main, still, anim }

/// Where a pack came from: `own` or `telegram` (with the attribution kept in the pack info).
public struct StickerPackSource: Codable, Equatable, Hashable, Sendable {
    public var kind: String
    public var name: String?
    public var title: String?
    public var link: String?
    public var stickerType: String?

    public static let own = StickerPackSource(kind: "own")
    public static func telegram(name: String, title: String, link: String, stickerType: String?) -> StickerPackSource {
        StickerPackSource(kind: "telegram", name: name, title: title, link: link, stickerType: stickerType)
    }
    public init(kind: String, name: String? = nil, title: String? = nil, link: String? = nil, stickerType: String? = nil) {
        self.kind = kind; self.name = name; self.title = title; self.link = link; self.stickerType = stickerType
    }
    public var isTelegram: Bool { kind == "telegram" }

    enum CodingKeys: String, CodingKey { case kind, name, title, link, stickerType = "sticker_type" }

    var json: JSONValue {
        var value: JSONValue = ["kind": .string(kind)]
        if let name { value["name"] = .string(name) }
        if let title { value["title"] = .string(title) }
        if let link { value["link"] = .string(link) }
        if let stickerType { value["sticker_type"] = .string(stickerType) }
        return value
    }
    init(json: JSONValue) {
        self.init(kind: json["kind"].string ?? "own", name: json["name"].string, title: json["title"].string,
                  link: json["link"].string, stickerType: json["sticker_type"].string)
    }
}

/// An own-pack sticker in a message (docs/specs/stickers.md "Sending"; web `OwnMessageSticker`).
public struct OwnMessageSticker: Codable, Equatable, Hashable, Sendable {
    public struct Pack: Codable, Equatable, Hashable, Sendable {
        public var title: String
        public var link: String
        public init(title: String, link: String) { self.title = title; self.link = link }
    }
    public var format: StickerFormat
    public var emoji: String
    public var still: Bool
    public var anim: Bool
    /// The pack's Telegram link, only when the sender shares it.
    public var pack: Pack?
    /// Demo: the library sticker that draws it (accounts: the message's own attachments).
    public var libraryId: String?
    public init(format: StickerFormat, emoji: String = "", still: Bool = false, anim: Bool = false, pack: Pack? = nil, libraryId: String? = nil) {
        self.format = format; self.emoji = emoji; self.still = still; self.anim = anim; self.pack = pack; self.libraryId = libraryId
    }
}

public struct OwnSticker: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var packId: String
    public var emoji: String
    public var format: StickerFormat
    public var width: Int
    public var height: Int
    public var hasStill: Bool
    public var hasAnim: Bool
    public init(id: String, packId: String, emoji: String, format: StickerFormat, width: Int = 512, height: Int = 512,
                hasStill: Bool = false, hasAnim: Bool = false) {
        self.id = id; self.packId = packId; self.emoji = emoji; self.format = format
        self.width = width; self.height = height; self.hasStill = hasStill; self.hasAnim = hasAnim
    }
}

public struct OwnPack: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var source: StickerPackSource
    /// Send the Telegram link with stickers from this pack (opt-in).
    public var share: Bool
    public var stickers: [OwnSticker]
    public init(id: String, title: String, source: StickerPackSource = .own, share: Bool = false, stickers: [OwnSticker] = []) {
        self.id = id; self.title = title; self.source = source; self.share = share; self.stickers = stickers
    }
}

/// What the picker hands to the chat: a built-in sticker or one from an own pack.
public enum PickedSticker: Equatable, Hashable, Sendable, Identifiable {
    case builtin(MessageSticker)
    case own(OwnSticker, OwnPack)

    public var id: String { RecentStickers.key(self) }
    /// The description as shown (built-in stickers in the UI language).
    public var alt: String {
        switch self {
        case .builtin(let sticker): StickerCatalog.alt(sticker)
        case .own(let sticker, let pack): Stickers.alt(sticker, pack)
        }
    }
}

public struct TelegramFile: Codable, Equatable, Hashable, Sendable {
    public var fileId: String
    public var ticket: String
    public init(fileId: String, ticket: String) { self.fileId = fileId; self.ticket = ticket }
    enum CodingKeys: String, CodingKey { case fileId = "file_id", ticket }
}

public struct TelegramItem: Codable, Equatable, Hashable, Sendable {
    public var fileId: String
    public var ticket: String
    public var format: StickerFormat
    public var emoji: String
    public var width: Int
    public var height: Int
    public var thumbnail: TelegramFile?
    public var file: TelegramFile { TelegramFile(fileId: fileId, ticket: ticket) }
    public init(fileId: String, ticket: String, format: StickerFormat, emoji: String = "", width: Int = 512, height: Int = 512, thumbnail: TelegramFile? = nil) {
        self.fileId = fileId; self.ticket = ticket; self.format = format; self.emoji = emoji
        self.width = width; self.height = height; self.thumbnail = thumbnail
    }
    enum CodingKeys: String, CodingKey { case fileId = "file_id", ticket, format, emoji, width, height, thumbnail }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fileId = try c.decode(String.self, forKey: .fileId)
        ticket = try c.decode(String.self, forKey: .ticket)
        format = try c.decode(StickerFormat.self, forKey: .format)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? ""
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
        thumbnail = try c.decodeIfPresent(TelegramFile.self, forKey: .thumbnail)
    }
}

public struct TelegramSet: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var title: String
    public var stickerType: String
    public var link: String
    public var total: Int
    public var truncated: Bool
    public var stickers: [TelegramItem]
    public init(name: String, title: String, stickerType: String = "regular", link: String, total: Int, truncated: Bool = false, stickers: [TelegramItem]) {
        self.name = name; self.title = title; self.stickerType = stickerType; self.link = link
        self.total = total; self.truncated = truncated; self.stickers = stickers
    }
    enum CodingKeys: String, CodingKey { case name, title, stickerType = "sticker_type", link, total, truncated, stickers }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? name
        stickerType = try c.decodeIfPresent(String.self, forKey: .stickerType) ?? "regular"
        link = try c.decodeIfPresent(String.self, forKey: .link) ?? "https://t.me/addstickers/\(name)"
        stickers = try c.decodeIfPresent([TelegramItem].self, forKey: .stickers) ?? []
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? stickers.count
        truncated = try c.decodeIfPresent(Bool.self, forKey: .truncated) ?? false
    }
}

public struct StickerLimits: Equatable, Sendable {
    public var perPack: Int
    public var packs: Int
    public var telegramImport: Bool
    public init(perPack: Int = 120, packs: Int = 100, telegramImport: Bool = true) {
        self.perPack = perPack; self.packs = packs; self.telegramImport = telegramImport
    }
}

/// One stored part: bytes plus the size they are shown at.
public struct StickerPartData: Equatable, Sendable {
    public var data: Data
    public var width: Int
    public var height: Int
    public init(data: Data, width: Int, height: Int) { self.data = data; self.width = width; self.height = height }
}

public struct PreparedSticker: Equatable, Sendable {
    public var main: StickerPartData
    public var format: StickerFormat
    public var still: StickerPartData?
    public var anim: StickerPartData?
    public init(main: StickerPartData, format: StickerFormat, still: StickerPartData? = nil, anim: StickerPartData? = nil) {
        self.main = main; self.format = format; self.still = still; self.anim = anim
    }
}

/// Progress of adding images or importing a pack; failed items keep their reason.
public struct StickerProgress: Equatable, Sendable {
    public struct Failure: Equatable, Sendable, Hashable {
        public var label: String
        public var reason: String
        public init(label: String, reason: String) { self.label = label; self.reason = reason }
    }
    public var done: Int
    public var total: Int
    public var failed: [Failure]
    public init(done: Int = 0, total: Int, failed: [Failure] = []) { self.done = done; self.total = total; self.failed = failed }

    public var finished: Bool { done >= total }

    /// "Importing 3 of 12…" while running; "11 of 12 imported, 1 failed." when finished
    /// (web ProgressView, `verb` "imported" or "added").
    public func status(_ verb: String) -> String {
        let imported = verb == "imported"
        if finished {
            let kept = total - failed.count
            if failed.isEmpty {
                return imported ? L10n.Stickers.progressImported(done: kept, total: total) : L10n.Stickers.progressAdded(done: kept, total: total)
            }
            return imported
                ? L10n.Stickers.progressImportedFailed(done: kept, total: total, failed: failed.count)
                : L10n.Stickers.progressAddedFailed(done: kept, total: total, failed: failed.count)
        }
        return imported ? L10n.Stickers.progressImporting(current: done + 1, total: total) : L10n.Stickers.progressAdding(current: done + 1, total: total)
    }
}

/// A library or import error with the web's code (`StickerError` in sticker-convert.ts).
public struct StickerError: Error, Equatable, Sendable, CustomStringConvertible {
    public var code: String
    public init(_ code: String) { self.code = code }
    public var description: String { code }
}

public enum Stickers {
    /// Own stickers are contained in a transparent square of this size.
    public static let px = 512
    /// Largest stored part; the server allows 2 MiB of ciphertext per object.
    public static let maxPartBytes = 2 * 1024 * 1024 - 8192
    /// Telegram thumbnails kept as the still frame.
    public static let thumbnailPx = 128

    /// Rights note shown when creating and importing packs (web `RIGHTS`).
    public static var rights: String { L10n.Stickers.rights }
    /// Guests have only the built-in packs (web GuestNotice).
    public static var guestNotice: String { L10n.Stickers.guestNotice }
    public static var importNote: String { L10n.Stickers.importNote + " " + rights }
    public static var addNote: String { L10n.Stickers.imageNote }
    public static var emptyList: String { L10n.Stickers.noPacks }
    public static var emptyPack: String { L10n.Emoji.packEmpty }
    public static var shareLabel: String { L10n.Stickers.shareLink }

    public static func attribution(_ title: String) -> String {
        L10n.segments(L10n.Stickers.importedFrom(title: title)).map(\.text).joined()
    }
    public static func deleteQuestion(_ pack: OwnPack) -> String {
        L10n.Stickers.deleteConfirm(count: pack.stickers.count, pack: pack.title)
    }
    /// "12 stickers · from Telegram" (web PackList).
    public static func packSummary(_ pack: OwnPack) -> String {
        pack.source.isTelegram ? L10n.Stickers.packCountTelegram(count: pack.stickers.count) : L10n.Stickers.packCount(count: pack.stickers.count)
    }
    /// "Name · 12 stickers (the first 120 of 200)" for a looked-up Telegram pack.
    public static func foundSummary(_ set: TelegramSet) -> String {
        set.truncated
            ? L10n.Stickers.foundCountTruncated(count: set.stickers.count, total: set.total)
            : L10n.Stickers.foundCount(count: set.stickers.count)
    }
    public static func alt(_ sticker: OwnSticker, _ pack: OwnPack) -> String {
        sticker.emoji.isEmpty ? L10n.Stickers.altOwn(pack: pack.title) : L10n.Stickers.altOwnEmoji(emoji: sticker.emoji, pack: pack.title)
    }
    /// Link text without the scheme (web `source.link.replace(/^https:\/\//, "")`).
    public static func linkText(_ link: String) -> String {
        link.hasPrefix("https://") ? String(link.dropFirst(8)) : link
    }

    static var errors: [String: String] {
        [
            "account_required": L10n.Stickers.errorAccountRequired,
            "invalid_sticker_link": L10n.Stickers.errorInvalidStickerLink,
            "not_a_sticker_link": L10n.Stickers.errorNotAStickerLink,
            "sticker_pack_not_found": L10n.Stickers.errorStickerPackNotFound,
            "telegram_rate_limited": L10n.Stickers.errorTelegramRateLimited,
            "telegram_busy": L10n.Stickers.errorTelegramBusy,
            "telegram_import_unavailable": L10n.Stickers.errorTelegramImportUnavailable,
            "telegram_unreachable": L10n.Stickers.errorTelegramUnreachable,
            "telegram_error": L10n.Stickers.errorTelegramError,
            "not_a_sticker_file": L10n.Stickers.errorNotAStickerFile,
            "invalid_ticket": L10n.Stickers.errorInvalidTicket,
            "pack_full": L10n.Stickers.errorPackFull,
            "sticker_pack_limit": L10n.Stickers.errorStickerPackLimit,
            "sticker_limit": L10n.Stickers.errorStickerLimit,
            "sticker_storage_limit": L10n.Stickers.errorStickerStorageLimit,
            "sticker_too_large": L10n.Stickers.errorStickerTooLarge,
            "unsupported_image": L10n.Stickers.errorUnsupportedImage,
            "unsupported_sticker_type": L10n.Stickers.errorUnsupportedStickerType,
            "invalid_pack_title": L10n.Stickers.errorInvalidPackTitle,
            "video_unsupported": L10n.Stickers.errorVideoUnsupported,
            "demo_unavailable": L10n.Stickers.errorDemoUnavailable,
        ]
    }

    /// Readable text for a library or import error (web `stickerErrorText`).
    public static func errorText(_ error: Error) -> String {
        let raw: String
        if let error = error as? StickerError { raw = error.code }
        else if let error = error as? CoreError { raw = error.raw }
        else { raw = String(describing: error) }
        let code = CoreError(raw).code
        if let text = errors[code] { return text }
        // The core's `{error:#}` may add context after the code ("telegram_busy: …").
        if let head = code.split(whereSeparator: { $0 == ":" || $0 == " " }).first, let text = errors[String(head)] { return text }
        return raw.contains("429") ? errors["telegram_rate_limited"]! : CoreErrors.fallback
    }

    /// The sticker type from its first bytes (the core checks the same, `stickers::sniff`).
    public static func sniff(_ data: Data) -> StickerFormat? {
        let bytes = [UInt8](data.prefix(4096))
        func ascii(_ from: Int, _ to: Int) -> String {
            guard bytes.count >= to else { return "" }
            return String(decoding: bytes[from..<to], as: UTF8.self)
        }
        if bytes.count >= 12, ascii(0, 4) == "RIFF", ascii(8, 12) == "WEBP" { return .webp }
        if bytes.count >= 4, bytes[0] == 0x89, ascii(1, 4) == "PNG" {
            return containsASCII(bytes, "acTL") ? .apng : .png
        }
        if ascii(0, 4) == "GIF8" { return .gif }
        if bytes.count >= 2, bytes[0] == 0x1f, bytes[1] == 0x8b { return .tgs }
        if bytes.count >= 4, bytes[0] == 0x1a, bytes[1] == 0x45, bytes[2] == 0xdf, bytes[3] == 0xa3 { return .webm }
        return nil
    }

    private static func containsASCII(_ bytes: [UInt8], _ text: String) -> Bool {
        let needle = Array(text.utf8)
        guard bytes.count >= needle.count else { return false }
        for start in 0...(bytes.count - needle.count) where bytes[start..<(start + needle.count)].elementsEqual(needle) { return true }
        return false
    }

    /// Whether a GIF has more than one frame (graphic control extensions before images).
    public static func animatedGif(_ data: Data) -> Bool {
        var frames = 0
        let bytes = [UInt8](data)
        guard bytes.count > 2 else { return false }
        for i in 0..<(bytes.count - 2) where bytes[i] == 0x21 && bytes[i + 1] == 0xf9 && bytes[i + 2] == 0x04 {
            frames += 1
            if frames > 1 { return true }
        }
        return false
    }

    /// The raw DEFLATE stream inside a gzip file (a TGS sticker), for `NSData.decompressed(using:
    /// .zlib)` in the app: the gzip header (with its optional fields) and 8-byte trailer cut off.
    public static func gzipDeflatePayload(_ data: Data) -> Data? {
        let b = [UInt8](data)
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { return nil }
        let flags = b[3]
        var at = 10
        if flags & 0x04 != 0 {
            guard b.count > at + 2 else { return nil }
            at += 2 + Int(b[at]) + Int(b[at + 1]) << 8
        }
        for bit: UInt8 in [0x08, 0x10] where flags & bit != 0 {
            while at < b.count, b[at] != 0 { at += 1 }
            at += 1
        }
        if flags & 0x02 != 0 { at += 2 }
        guard at < b.count - 8 else { return nil }
        return Data(b[at..<(b.count - 8)])
    }

    /// Lottie JSON of a TGS sticker, checked for the Telegram shape (web `readTgs`).
    public static func isLottie(_ json: Data) -> Bool {
        guard json.count <= 4 * 1024 * 1024,
              let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return false }
        return object["w"] is NSNumber && object["h"] is NSNumber && object["layers"] is [Any]
    }

    /// The message a picked own sticker becomes (`own/<id>`; the core attaches its artwork;
    /// web `ownMessageSticker`). The pack link goes along only when the person shares it.
    public static func messageSticker(_ sticker: OwnSticker, _ pack: OwnPack) -> MessageSticker {
        let shared = pack.share && pack.source.isTelegram
            ? pack.source.link.map { OwnMessageSticker.Pack(title: pack.source.title ?? pack.title, link: $0) } : nil
        return MessageSticker(id: "own/\(sticker.id)", pack: "own", src: "", alt: alt(sticker, pack),
                              own: OwnMessageSticker(format: sticker.format, emoji: sticker.emoji, still: sticker.hasStill,
                                                     anim: sticker.hasAnim, pack: shared, libraryId: sticker.id))
    }

    /// A received own-pack sticker from `chat_messages` (`media: true` and a format); the pack
    /// link is kept only when it is exactly `https://t.me/addstickers/<name>` (web real.ts `ownSticker`).
    public static func receivedSticker(_ v: JSONValue) -> MessageSticker? {
        guard v["media"].bool == true, let format = v["format"].string.flatMap(StickerFormat.init(rawValue:)),
              let id = v["id"].string else { return nil }
        var pack: OwnMessageSticker.Pack?
        if let link = v["pack"]["link"].string, isSharedPackLink(link) {
            pack = OwnMessageSticker.Pack(title: v["pack"]["title"].string ?? "", link: link)
        }
        return MessageSticker(id: id, pack: "own", src: "", alt: v["alt"].string ?? "",
                              own: OwnMessageSticker(format: format, emoji: v["emoji"].string ?? "", still: v["still"].bool == true,
                                                     anim: v["anim"].bool == true, pack: pack))
    }

    /// `https://t.me/addstickers/<name>`, name as Telegram allows it (letter first, ≤ 64).
    public static func isSharedPackLink(_ link: String) -> Bool {
        let prefix = "https://t.me/addstickers/"
        guard link.hasPrefix(prefix) else { return false }
        let name = link.dropFirst(prefix.count).unicodeScalars
        guard let first = name.first, first.isStickerNameLetter, name.count <= 64 else { return false }
        return name.allSatisfy { $0.isStickerNameLetter || ("0"..."9").contains($0) || $0 == "_" }
    }

    /// The part a sticker report sends as evidence: the still frame, else a static main image.
    public static func reportPart(_ own: OwnMessageSticker) -> StickerPart? {
        own.still ? .still : (own.format == .webp || own.format == .png) ? .main : nil
    }

    /// The pack name from a pasted Telegram link (the core's `telegram_pack_name`; the demo has no
    /// core, so the rules are repeated here as in the web demo store).
    public static func telegramPackName(_ input: String) throws -> String {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = raw
        let lower = raw.lowercased()
        if lower.hasPrefix("tg://addstickers?set=") || lower.hasPrefix("tg://addemoji?set=") {
            name = String(raw[raw.index(after: raw.firstIndex(of: "=")!)...])
        } else if lower.contains("t.me/") || lower.contains("telegram.me/") || raw.contains("://") {
            var path = Substring(raw)
            if let scheme = raw.range(of: "://"), raw[..<scheme.lowerBound].allSatisfy({ $0.isLetter }) {
                path = raw[scheme.upperBound...]
            }
            let parts = path.split(omittingEmptySubsequences: false, whereSeparator: { "/?#".contains($0) }).map(String.init)
            let host = parts.first?.lowercased() ?? ""
            guard ["t.me", "www.t.me", "telegram.me", "www.telegram.me"].contains(host) else { throw StickerError("invalid_sticker_link") }
            let kind = parts.count > 1 ? parts[1].lowercased() : ""
            guard kind == "addstickers" || kind == "addemoji" else { throw StickerError("not_a_sticker_link") }
            name = parts.count > 2 ? parts[2] : ""
        }
        guard let first = name.unicodeScalars.first, name.unicodeScalars.count <= 64,
              first.isStickerNameLetter,
              name.unicodeScalars.allSatisfy({ $0.isStickerNameLetter || ("0"..."9").contains($0) || $0 == "_" })
        else { throw StickerError("invalid_sticker_link") }
        return name
    }
}

private extension Unicode.Scalar {
    var isStickerNameLetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
}

/// Recently used stickers on this device: `builtin:<pack/name>` or `own:<sticker id>`, newest first.
public enum RecentStickers {
    public static let defaultsKey = "socialhub.stickers.recent"
    public static let limit = 24

    public static func key(_ picked: PickedSticker) -> String {
        switch picked {
        case .builtin(let sticker): "builtin:\(sticker.id)" // i18n-ignore: id
        case .own(let sticker, _): "own:\(sticker.id)" // i18n-ignore: id
        }
    }
    public static func remember(_ picked: PickedSticker, in recent: [String]) -> [String] {
        let key = key(picked)
        return Array(([key] + recent.filter { $0 != key }).prefix(limit))
    }
    /// The recent stickers that still exist in the library.
    public static func resolve(_ recent: [String], builtin: [StickerPack], own: [OwnPack]) -> [PickedSticker] {
        var out: [PickedSticker] = []
        for key in recent {
            guard let colon = key.firstIndex(of: ":") else { continue }
            let kind = key[..<colon], id = String(key[key.index(after: colon)...])
            if kind == "builtin" {
                if let sticker = builtin.lazy.flatMap(\.stickers).first(where: { $0.id == id }) { out.append(.builtin(sticker)) }
            } else if kind == "own" {
                for pack in own {
                    if let sticker = pack.stickers.first(where: { $0.id == id }) { out.append(.own(sticker, pack)) }
                }
            }
        }
        return out
    }
    public static func load(_ defaults: UserDefaults) -> [String] {
        Array((defaults.stringArray(forKey: defaultsKey) ?? []).prefix(limit))
    }
    public static func save(_ recent: [String], to defaults: UserDefaults) {
        defaults.set(recent, forKey: defaultsKey)
    }
}

/// Where packs are kept: the core (live accounts) or this device (demo).
@MainActor
public protocol StickerStore: AnyObject {
    /// `false` for guests: built-in packs only.
    var canEdit: Bool { get }
    func limits() async -> StickerLimits
    func load() async throws -> [OwnPack]
    func createPack(_ title: String, source: StickerPackSource?) async throws -> OwnPack
    func updatePack(_ id: String, title: String?, order: Int?, share: Bool?) async throws
    func reorder(_ ids: [String]) async throws
    func deletePack(_ id: String) async throws
    func addSticker(_ packId: String, _ sticker: PreparedSticker, emoji: String) async throws -> OwnSticker
    func updateSticker(_ id: String, emoji: String) async throws
    func removeSticker(_ id: String) async throws
    func bytes(_ id: String, part: StickerPart) async throws -> Data
    func telegramSet(_ link: String) async throws -> TelegramSet
    func telegramFile(_ file: TelegramFile) async throws -> Data
}

/// The import loops shared by both stores (web `addImages`, `importTelegramPack`).
@MainActor
public enum StickerImport {
    /// Adds images to an own pack one at a time; failures are listed with their reason.
    public static func addImages(
        to pack: OwnPack, in store: StickerStore, items: [(label: String, prepare: @MainActor () async throws -> PreparedSticker)],
        onProgress: @MainActor (StickerProgress) -> Void
    ) async throws -> StickerProgress {
        guard store.canEdit else { throw StickerError("account_required") }
        let limits = await store.limits()
        var progress = StickerProgress(total: items.count)
        onProgress(progress)
        for item in items {
            do {
                if pack.stickers.count + progress.done - progress.failed.count >= limits.perPack { throw StickerError("pack_full") }
                _ = try await store.addSticker(pack.id, try await item.prepare(), emoji: "")
            } catch {
                progress.failed.append(.init(label: item.label.isEmpty ? L10n.Stickers.failedImage : item.label, reason: Stickers.errorText(error)))
            }
            progress.done += 1
            onProgress(progress)
        }
        return progress
    }

    /// Imports a looked-up Telegram pack into a new own pack that keeps its title and link.
    public static func telegram(
        _ set: TelegramSet, into store: StickerStore, cancelled: @MainActor () -> Bool = { false },
        checkTgs: @MainActor (Data) -> Bool = { _ in true },
        onProgress: @MainActor (StickerProgress) -> Void
    ) async throws -> (pack: OwnPack, progress: StickerProgress) {
        guard store.canEdit else { throw StickerError("account_required") }
        let pack = try await store.createPack(set.title, source: .telegram(name: set.name, title: set.title, link: set.link, stickerType: set.stickerType))
        var progress = StickerProgress(total: set.stickers.count)
        onProgress(progress)
        for (index, item) in set.stickers.enumerated() {
            if cancelled() { break }
            do {
                _ = try await store.addSticker(pack.id, try await telegramSticker(item, store: store, checkTgs: checkTgs), emoji: item.emoji)
            } catch {
                progress.failed.append(.init(label: item.emoji.isEmpty ? L10n.Stickers.failedSticker(number: index + 1) : "\(item.emoji) \(index + 1)", reason: Stickers.errorText(error))) // i18n-ignore: the emoji and a number
            }
            progress.done += 1
            onProgress(progress)
        }
        return (pack, progress)
    }

    /// One Telegram file, checked by its first bytes. WebP is stored as is; TGS as is with the
    /// thumbnail as still; WebM as is with the thumbnail as still and no `anim` (AVFoundation
    /// can't decode WebM: a capable browser adds the animation later, docs/specs/stickers.md).
    public static func telegramSticker(_ item: TelegramItem, store: StickerStore,
                                       checkTgs: @MainActor (Data) -> Bool = { _ in true }) async throws -> PreparedSticker {
        let bytes = try await store.telegramFile(item.file)
        guard let format = Stickers.sniff(bytes), format == item.format else { throw StickerError("not_a_sticker_file") }
        let main = StickerPartData(data: bytes, width: item.width > 0 ? item.width : Stickers.px, height: item.height > 0 ? item.height : Stickers.px)
        if format == .webp || format == .png { return PreparedSticker(main: main, format: format) }
        if format == .tgs, !checkTgs(bytes) { throw StickerError("unsupported_sticker_type") }
        var still: StickerPartData?
        if let thumb = item.thumbnail, let data = try? await store.telegramFile(thumb), Stickers.sniff(data) == .webp {
            still = StickerPartData(data: data, width: Stickers.thumbnailPx, height: Stickers.thumbnailPx)
        }
        return PreparedSticker(main: main, format: format, still: still)
    }
}

/// A live account's library through the shared core (web stickers-real.ts, same ops).
@MainActor
public final class LiveStickerStore: StickerStore {
    private let session: LiveSession
    private var cachedLimits: StickerLimits?
    public init(session: LiveSession) { self.session = session }

    public var canEdit: Bool { session.isSignedIn }

    public func limits() async -> StickerLimits {
        if let cachedLimits { return cachedLimits }
        let config = try? await session.call("sticker_limits")
        let value = StickerLimits(perPack: config?["per_pack"].int ?? 120, packs: config?["packs"].int ?? 100,
                                  telegramImport: config?["telegram_import"].bool ?? true)
        cachedLimits = value
        return value
    }
    public func load() async throws -> [OwnPack] {
        try await session.call("sticker_library")["packs"].array?.map(Self.pack) ?? []
    }
    public func createPack(_ title: String, source: StickerPackSource?) async throws -> OwnPack {
        Self.pack(try await session.call("sticker_pack_create", ["title": .string(title), "source": source?.json ?? .null]))
    }
    public func updatePack(_ id: String, title: String?, order: Int?, share: Bool?) async throws {
        var changes: JSONValue = [:]
        if let title { changes["title"] = .string(title) }
        if let order { changes["order"] = .number(Double(order)) }
        if let share { changes["share"] = .bool(share) }
        try await session.call("sticker_pack_update", ["id": .string(id), "changes": changes])
    }
    public func reorder(_ ids: [String]) async throws {
        try await session.call("sticker_packs_reorder", ["ids": .array(ids.map(JSONValue.string))])
    }
    public func deletePack(_ id: String) async throws {
        try await session.call("sticker_pack_delete", ["id": .string(id)])
    }
    public func addSticker(_ packId: String, _ sticker: PreparedSticker, emoji: String) async throws -> OwnSticker {
        var args: JSONValue = ["pack": .string(packId), "emoji": .string(emoji),
                               "width": .number(Double(sticker.main.width)), "height": .number(Double(sticker.main.height))]
        for (name, part) in [("still", sticker.still), ("anim", sticker.anim)] {
            guard let part else { continue }
            args[name] = .string(part.data.base64EncodedString())
            args["\(name)_width"] = .number(Double(part.width)) // i18n-ignore: argument name
            args["\(name)_height"] = .number(Double(part.height)) // i18n-ignore: argument name
        }
        return Self.sticker(try await session.call("sticker_add", args, bytes: sticker.main.data))
    }
    public func updateSticker(_ id: String, emoji: String) async throws {
        try await session.call("sticker_update", ["id": .string(id), "emoji": .string(emoji)])
    }
    public func removeSticker(_ id: String) async throws {
        try await session.call("sticker_remove", ["id": .string(id)])
    }
    public func bytes(_ id: String, part: StickerPart) async throws -> Data {
        try await session.client.stickerBytes(id: id, part: part.rawValue)
    }
    public func telegramSet(_ link: String) async throws -> TelegramSet {
        let value = try await session.call("telegram_sticker_set", ["link": .string(link)])
        return try JSONDecoder().decode(TelegramSet.self, from: JSONEncoder().encode(value))
    }
    public func telegramFile(_ file: TelegramFile) async throws -> Data {
        try await session.client.telegramStickerFile(fileId: file.fileId, ticket: file.ticket)
    }

    static func sticker(_ v: JSONValue) -> OwnSticker {
        OwnSticker(id: v["id"].string ?? "", packId: v["pack"].string ?? "", emoji: v["emoji"].string ?? "",
                   format: StickerFormat(rawValue: v["format"].string ?? "") ?? .webp,
                   width: v["width"].int ?? Stickers.px, height: v["height"].int ?? Stickers.px,
                   hasStill: v["still"].isPresent, hasAnim: v["anim"].isPresent)
    }
    static func pack(_ v: JSONValue) -> OwnPack {
        OwnPack(id: v["id"].string ?? "", title: v["title"].string ?? "", source: StickerPackSource(json: v["source"]),
                share: v["share"].bool ?? false, stickers: (v["stickers"].array ?? []).map(sticker))
    }
}

private extension JSONValue {
    var isPresent: Bool {
        switch self {
        case .null, .bool(false): false
        default: true
        }
    }
}

/// The demo's library: files on this device (web `demoStickerStore` keeps them in IndexedDB).
/// Telegram import needs the live app's server helper: it answers `demo_unavailable`.
@MainActor
public final class LocalStickerStore: StickerStore {
    struct Index: Codable {
        var packs: [StoredPack] = []
        var stickers: [StoredSticker] = []
    }
    struct StoredPack: Codable { var id: String; var title: String; var order: Int; var source: StickerPackSource; var share: Bool }
    struct StoredSticker: Codable {
        var id: String; var packId: String; var order: Int; var emoji: String; var format: StickerFormat
        var width: Int; var height: Int; var parts: [StickerPart]
    }

    /// The library and artwork are sealed (`library.json.sealed`, `<id>.<part>.sealed`, purpose
    /// `stickers`; PrivateFiles.swift), the folder excluded from backups; plaintext files of
    /// older builds are sealed and shredded on first read.
    public static let purpose = "stickers"
    public let directory: URL
    public let container: String?
    public var canEdit: Bool { editable() }
    private let editable: @MainActor () -> Bool
    private let makeId: () -> String

    public init(directory: URL, container: String? = nil, canEdit: @escaping @MainActor () -> Bool = { true },
                makeId: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        self.directory = directory
        self.container = container
        self.editable = canEdit
        self.makeId = makeId
    }

    private var indexURL: URL { directory.appendingPathComponent("library.json") }
    private func partURL(_ id: String, _ part: StickerPart) -> URL { directory.appendingPathComponent("\(id).\(part.rawValue)") }

    private func read() -> Index {
        guard let data = PrivateFiles.read(indexURL, purpose: Self.purpose, container: container),
              let index = try? JSONDecoder().decode(Index.self, from: data) else { return Index() }
        return index
    }
    private func write(_ index: Index) throws {
        try PrivateFiles.write(JSONEncoder().encode(index), to: indexURL, purpose: Self.purpose, container: container)
    }
    private func put(_ data: Data, _ id: String, _ part: StickerPart) throws {
        try PrivateFiles.write(data, to: partURL(id, part), purpose: Self.purpose, container: container)
    }

    /// Every sticker file and the key (sign-out).
    public func clear() {
        PrivateFiles.shredPlaintext(in: directory)
        try? FileManager.default.removeItem(at: directory)
        PrivateFiles.sealer.forget(purpose: Self.purpose, container: container)
    }

    public func limits() async -> StickerLimits { StickerLimits(perPack: 120, packs: 100, telegramImport: false) }

    public func load() async throws -> [OwnPack] {
        let index = read()
        let stickers = index.stickers.sorted { $0.order < $1.order }
        return index.packs.sorted { $0.order < $1.order }.map { p in
            OwnPack(id: p.id, title: p.title, source: p.source, share: p.share,
                    stickers: stickers.filter { $0.packId == p.id }.map(Self.own))
        }
    }

    static func own(_ s: StoredSticker) -> OwnSticker {
        OwnSticker(id: s.id, packId: s.packId, emoji: s.emoji, format: s.format, width: s.width, height: s.height,
                   hasStill: s.parts.contains(.still), hasAnim: s.parts.contains(.anim))
    }

    static func cleanTitle(_ title: String) throws -> String {
        let clean = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        if clean.isEmpty { throw StickerError("invalid_pack_title") }
        return clean
    }

    public func createPack(_ title: String, source: StickerPackSource?) async throws -> OwnPack {
        guard canEdit else { throw StickerError("account_required") }
        var index = read()
        if index.packs.count >= 100 { throw StickerError("sticker_pack_limit") }
        let pack = StoredPack(id: makeId(), title: try Self.cleanTitle(title), order: (index.packs.map(\.order).max() ?? 0) + 1,
                              source: source ?? .own, share: false)
        index.packs.append(pack)
        try write(index)
        return OwnPack(id: pack.id, title: pack.title, source: pack.source, share: pack.share)
    }

    public func updatePack(_ id: String, title: String?, order: Int?, share: Bool?) async throws {
        var index = read()
        guard let at = index.packs.firstIndex(where: { $0.id == id }) else { throw StickerError("sticker_pack_not_found") }
        if let title { index.packs[at].title = try Self.cleanTitle(title) }
        if let order { index.packs[at].order = order }
        if let share { index.packs[at].share = share }
        try write(index)
    }

    public func reorder(_ ids: [String]) async throws {
        var index = read()
        for (position, id) in ids.enumerated() {
            if let at = index.packs.firstIndex(where: { $0.id == id }) { index.packs[at].order = position + 1 }
        }
        try write(index)
    }

    public func deletePack(_ id: String) async throws {
        var index = read()
        for sticker in index.stickers where sticker.packId == id { removeFiles(sticker) }
        index.stickers.removeAll { $0.packId == id }
        index.packs.removeAll { $0.id == id }
        try write(index)
    }

    private func removeFiles(_ sticker: StoredSticker) {
        for part in sticker.parts { PrivateFiles.remove(partURL(sticker.id, part)) }
    }

    public func addSticker(_ packId: String, _ prepared: PreparedSticker, emoji: String) async throws -> OwnSticker {
        guard canEdit else { throw StickerError("account_required") }
        var index = read()
        guard index.packs.contains(where: { $0.id == packId }) else { throw StickerError("sticker_pack_not_found") }
        let inPack = index.stickers.filter { $0.packId == packId }
        if inPack.count >= 120 { throw StickerError("pack_full") }
        for part in [prepared.main, prepared.still, prepared.anim].compactMap({ $0 }) where part.data.count > Stickers.maxPartBytes {
            throw StickerError("sticker_too_large")
        }
        let id = makeId()
        var parts: [StickerPart] = [.main]
        try put(prepared.main.data, id, .main)
        if let still = prepared.still { try put(still.data, id, .still); parts.append(.still) }
        if let anim = prepared.anim { try put(anim.data, id, .anim); parts.append(.anim) }
        let stored = StoredSticker(id: id, packId: packId, order: (inPack.map(\.order).max() ?? 0) + 1, emoji: emoji,
                                   format: prepared.format, width: prepared.main.width, height: prepared.main.height, parts: parts)
        index.stickers.append(stored)
        try write(index)
        return Self.own(stored)
    }

    public func updateSticker(_ id: String, emoji: String) async throws {
        var index = read()
        guard let at = index.stickers.firstIndex(where: { $0.id == id }) else { throw StickerError("sticker_not_found") }
        index.stickers[at].emoji = String(emoji.prefix(8))
        try write(index)
    }

    public func removeSticker(_ id: String) async throws {
        var index = read()
        if let sticker = index.stickers.first(where: { $0.id == id }) { removeFiles(sticker) }
        index.stickers.removeAll { $0.id == id }
        try write(index)
    }

    public func bytes(_ id: String, part: StickerPart) async throws -> Data {
        guard let data = PrivateFiles.read(partURL(id, part), purpose: Self.purpose, container: container) else {
            throw StickerError("sticker_part_missing")
        }
        return data
    }

    public func telegramSet(_ link: String) async throws -> TelegramSet {
        guard canEdit else { throw StickerError("account_required") }
        _ = try Stickers.telegramPackName(link)
        throw StickerError("demo_unavailable")
    }

    public func telegramFile(_ file: TelegramFile) async throws -> Data { throw StickerError("demo_unavailable") }
}
