// Delivered and read receipts, end-to-end encrypted (Marco, 6 Dec 2026; docs/specs/chat-receipts.md;
// web frontend/src/lib/chat-receipts.ts, backend/real.ts `readReceipts`). The core opens the sealed
// records (`chat_receipts`); the app shows Sent → Delivered → Read under the newest own message.
// Read only while read receipts are on for everyone in the chat: one-to-one reciprocal, groups one
// setting for everyone. Off by default (docs/reports/read-receipts-default.md).
import Foundation

public struct ChatReceipts: Codable, Hashable, Sendable {
    public enum Setting: Codable, Hashable, Sendable {
        /// One-to-one: this account's choice (`chosen` nil: the default) and the other person's.
        case chat(mine: Bool, chosen: Bool?, defaultOn: Bool, peer: Bool?)
        /// Groups: on or off for everyone; admins change it.
        case group(on: Bool, canChange: Bool)
    }
    public struct Other: Codable, Hashable, Sendable {
        public var id: String
        public var delivered: Int?
        public var read: Int?
        public init(id: String, delivered: Int?, read: Int?) { self.id = id; self.delivered = delivered; self.read = read }
    }
    public var readReceipts: Bool
    public var setting: Setting
    public var others: [Other]
    public init(readReceipts: Bool, setting: Setting, others: [Other]) {
        self.readReceipts = readReceipts; self.setting = setting; self.others = others
    }

    /// From the core's `chat_receipts` (account ids → app person ids).
    public init?(wire: JSONValue, personId: (String) -> String) {
        guard wire["known"].bool == true else { return nil }
        let s = wire["setting"]
        if s["scope"].string == "group" {
            setting = .group(on: s["on"].bool ?? false, canChange: s["can_change"].bool ?? false)
        } else if s["scope"].string == "chat" {
            setting = .chat(mine: s["mine"].bool ?? false, chosen: s["chosen"].bool, defaultOn: s["default"].bool ?? false, peer: s["peer"].bool)
        } else {
            return nil
        }
        readReceipts = wire["read_receipts"].bool ?? false
        others = (wire["others"].array ?? []).compactMap { o in
            o["id"].string.map { Other(id: personId($0), delivered: o["delivered"].int, read: o["read"].int) }
        }
    }
}

public enum ChatReceiptsLogic {
    /// The line under the newest own message: "Sent", "Delivered", "Read by 2 of 4", "Read".
    public static func label(_ chat: Conversation, _ message: Message) -> String {
        guard let seq = message.details?.sequence, let receipts = chat.receipts, !receipts.others.isEmpty else { return L10n.Chats.statusSent }
        let others = receipts.others
        let read = receipts.readReceipts ? others.filter { ($0.read ?? -1) >= seq }.count : 0
        let delivered = others.filter { ($0.delivered ?? -1) >= seq || ($0.read ?? -1) >= seq }.count
        if read == others.count { return L10n.Chats.statusRead }
        if chat.group != nil, read > 0 { return L10n.Chats.statusReadBy(read: read, total: others.count) }
        if delivered == others.count { return L10n.Chats.statusDelivered }
        return L10n.Chats.statusSent
    }

    /// The sentence in a chat's info (web `readReceiptNote`).
    public static func note(_ chat: Conversation, name: String) -> String {
        guard let setting = chat.receipts?.setting else { return "" }
        switch setting {
        case .group(let on, _):
            return on ? L10n.Chats.receiptsGroupOn : L10n.Chats.receiptsGroupOff
        case .chat(let mine, _, _, let peer):
            if !mine { return L10n.Chats.receiptsMineOff }
            if peer == false { return L10n.Chats.receiptsPeerOff(name: name) }
            if peer != true { return L10n.Chats.receiptsPeerPending(name: name) }
            return L10n.Chats.receiptsBothOn
        }
    }
}

extension LiveSession {
    /// After reading a chat: its receipts; while it is open and the app is active, read up to the
    /// newest message (a read receipt only while they are on for everyone).
    func refreshReceipts(_ id: String) async {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        if openChatId == id, isAppActive,
           let through = chats[index].messages.compactMap({ $0.details?.sequence }).max(), through > 0 {
            if openingReadThrough == nil {
                let previous = try? await call("chat_receipts", ["id": .string(id)])
                guard openChatId == id, isAppActive else { return }
                if openingReadThrough == nil {
                    guard let readThrough = previous?["device_read_through"].int else { return }
                    openingReadThrough = readThrough
                }
            }
            _ = try? await call("chat_mark_read", ["id": .string(id), "through": .number(Double(through))])
        }
        guard let wire = try? await call("chat_receipts", ["id": .string(id)]) else { return }
        if let read = wire["device_read_through"].int, read > 0,
           let at = chats.firstIndex(where: { $0.id == id }), read > (chats[at].readThrough ?? 0) {
            chats[at].readThrough = read
            onChange?()
        }
        guard let receipts = ChatReceipts(wire: wire, personId: { "\(LiveMirror.personPrefix)\($0)" }), // i18n-ignore: id
              let at = chats.firstIndex(where: { $0.id == id }), chats[at].receipts != receipts else { return }
        chats[at].receipts = receipts
        onChange?()
    }

    /// Read receipts: "default" (one-to-one chats without their own choice), "chat" (one chat; nil
    /// follows the default) or "group" (admins: everyone).
    public func setReadReceipts(scope: String, chatId: String?, on: Bool?) async throws {
        try await call("read_receipts_set", ["scope": .string(scope), "id": chatId.map(JSONValue.string) ?? .null,
                                             "on": on.map(JSONValue.bool) ?? .null])
        if let chatId { await refreshReceipts(chatId) }
    }

    /// The account's default for one-to-one chats (off unless turned on).
    public func readReceiptDefault() async throws -> Bool {
        try await call("read_receipts_settings", [:])["default"].bool ?? false
    }
}
