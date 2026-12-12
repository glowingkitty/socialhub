// Media sync through the shared core (docs/specs/media-sync.md): the `media_*` ops (and the legacy
// `history_import`) of crates/socialhub-web-core `Session::call`, with the same JSON as the web worker. The app
// (AppModel+MediaSync.swift) runs the background pass on top of these; nothing here decides
// policy or touches files.
//
// Web counterparts: frontend/src/lib/backend/real.ts (media sync ops), frontend/src/lib/media-sync.ts
import Foundation

/// One media item of this device's history (`media_items`), newest first.
public struct MediaSyncItem: Sendable, Hashable {
    public var chat: String
    public var message: String
    public var index: Int
    public var kind: ChatMedia.Kind
    public var size: Int
    public var mime: String?
    public var filename: String?
    public var at: Date?
    public var mine: Bool
    public var thumbnail: Bool
    public var isPdf: Bool { kind == .file && ChatFilesLogic.isPdf(filename: filename, mime: mime) }
    public var automaticParts: [ChatMediaLogic.Part] {
        if isPdf { return thumbnail ? [.thumb] : [] }
        return MediaSyncLogic.neededParts(kind, thumbnail: thumbnail)
    }
    public var key: String { MediaSyncLogic.itemKey(chat: chat, message: message, index: index) }

    public init(chat: String, message: String, index: Int, kind: ChatMedia.Kind, size: Int = 0, mime: String? = nil,
                filename: String? = nil, at: Date? = nil, mine: Bool = false, thumbnail: Bool = false) {
        self.chat = chat; self.message = message; self.index = index; self.kind = kind; self.size = size
        self.mime = mime; self.filename = filename; self.at = at; self.mine = mine; self.thumbnail = thumbnail
    }

    public init?(_ json: JSONValue) {
        guard let chat = json["chat"].text, let message = json["message"].text, let index = json["index"].int else { return nil }
        self.init(chat: chat, message: message, index: index,
                  kind: json["kind"].string.flatMap(ChatMedia.Kind.init(rawValue:)) ?? .file,
                  size: json["size"].int ?? 0, mime: json["mime"].text, filename: json["filename"].text,
                  at: MediaSyncLogic.date(json["at"].double), mine: json["mine"].bool ?? false, thumbnail: json["thumbnail"].bool ?? false)
    }
}

/// An item one of the account's other devices asked for (`media_requests`).
public struct MediaSyncRequest: Sendable, Hashable {
    public var request: String
    public var fromDevice: String
    public var transfer: String?
    public var chat: String
    public var message: String
    public var index: Int
    public var kind: ChatMedia.Kind?

    public init?(_ json: JSONValue) {
        guard let request = json["request"].text, let from = json["from_device"].text, let chat = json["chat"].text,
              let message = json["message"].text, let index = json["index"].int else { return nil }
        self.request = request; fromDevice = from; transfer = json["transfer"].text
        self.chat = chat; self.message = message; self.index = index
        kind = json["kind"].string.flatMap(ChatMedia.Kind.init(rawValue:))
    }
}

/// The new device's transfer (`media_transfer_status`).
public struct MediaTransferStatus: Sendable, Equatable {
    public var active: Bool
    public var total: Int
    public var received: Int
    /// "transfer" (history comes through an approved transfer, LiveHistory.swift), or from older
    /// cores "requested" or "received".
    public var history: String?
    public init(active: Bool, total: Int = 0, received: Int = 0, history: String? = nil) {
        self.active = active; self.total = total; self.received = received; self.history = history
    }
    public init(_ json: JSONValue) {
        self.init(active: json["active"].bool ?? false, total: json["total"].int ?? 0,
                  received: json["received"].int ?? 0, history: json["history"].text)
    }
    /// The whole bar: media items plus the history as one more step (done unless an older core
    /// still waits for it; core `media_transfer_status`).
    public var percent: Int {
        let historyDone = history == "requested" ? 0 : 1
        return MediaSyncLogic.percent(received: received + historyDone, total: total + 1)
    }
    public var text: String { MediaSyncLogic.Copy.transfer(percent: percent) }
}

public extension LiveSession {
    private static func item(_ chat: String, _ message: String, _ index: Int) -> JSONValue {
        ["chat": .string(chat), "message": .string(message), "index": .number(Double(index))]
    }

    /// Whether an item downloads by itself (`media_policy`; the core holds the rule).
    func mediaPolicyAuto(kind: ChatMedia.Kind, size: Int, network: MediaSyncLogic.Network,
                         settings: MediaSyncLogic.Settings, known: Bool) async throws -> Bool {
        let result = try await call("media_policy", [
            "kind": .string(kind.rawValue), "size": .number(Double(size)), "network": .string(network.rawValue),
            "settings": settings.json, "known": .bool(known),
        ])
        return result["policy"].string == "auto"
    }

    /// Registers this native device (once a day unless `force`); returns how many native
    /// devices the account has (this one included).
    @discardableResult
    func mediaDeviceSeen(force: Bool = false) async throws -> Int {
        let result = try await call("media_device_seen", ["native": .bool(true), "force": .bool(force)])
        return result["native_devices"].int ?? 0
    }

    /// Every media item of the local history (or one chat), newest first.
    func mediaItems(chat: String? = nil) async throws -> [MediaSyncItem] {
        let args: JSONValue = chat.map { ["chat": .string($0)] } ?? [:]
        return (try await call("media_items", args).array ?? []).compactMap(MediaSyncItem.init)
    }

    /// Every size of the item is stored on this device: the server may delete its copy once all
    /// devices said so.
    func mediaAck(chat: String, message: String, index: Int) async throws {
        try await call("media_ack", Self.item(chat, message, index))
    }

    /// Ask the account's other devices for items this device lacks.
    func mediaRequest(_ items: [(chat: String, message: String, index: Int)]) async throws {
        guard !items.isEmpty else { return }
        try await call("media_request", ["items": .array(items.map { Self.item($0.chat, $0.message, $0.index) })])
    }

    /// This device asked for the item and is still waiting.
    func mediaRequested(chat: String, message: String, index: Int) async throws -> Bool {
        try await call("media_requested", Self.item(chat, message, index))["requested"].bool ?? false
    }

    /// Requests from the account's other devices still waiting for an answer.
    func mediaRequests() async throws -> [MediaSyncRequest] {
        (try await call("media_requests").array ?? []).compactMap(MediaSyncRequest.init)
    }

    /// One size of a refill for another device; `full` last (it uploads them all).
    func mediaRefill(to device: String, chat: String, message: String, index: Int, part: ChatMediaLogic.Part, bytes: Data) async throws {
        var args = Self.item(chat, message, index)
        if case .object(var object) = args {
            object["to_device"] = .string(device)
            object["part"] = .string(part.rawValue)
            args = .object(object)
        }
        try await call("media_refill", args, bytes: bytes)
    }

    /// Refills addressed to this device, applied in the core: the items to download, store and
    /// acknowledge now.
    func mediaRefillsApply() async throws -> [(chat: String, message: String, index: Int)] {
        (try await call("media_refills_apply").array ?? []).compactMap { json in
            guard let chat = json["chat"].text, let message = json["message"].text, let index = json["index"].int else { return nil }
            return (chat, message, index)
        }
    }

    /// Merges history an older version of the app sent here before transfers needed an approval
    /// (docs/specs/chat-history.md "Transfer"); returns how many messages were added. New devices
    /// get history only through an approved transfer (LiveHistory.swift).
    @discardableResult
    func historyImport() async throws -> Int {
        try await call("history_import")["merged"].int ?? 0
    }

    private static func have(_ keys: Set<String>) -> JSONValue { ["have": .array(keys.sorted().map(JSONValue.string))] }

    func mediaTransferStart(have: Set<String>) async throws -> MediaTransferStatus {
        MediaTransferStatus(try await call("media_transfer_start", Self.have(have)))
    }

    func mediaTransferStatus(have: Set<String>) async throws -> MediaTransferStatus {
        MediaTransferStatus(try await call("media_transfer_status", Self.have(have)))
    }

    func mediaTransferFinish() async throws {
        try await call("media_transfer_finish")
    }
}
