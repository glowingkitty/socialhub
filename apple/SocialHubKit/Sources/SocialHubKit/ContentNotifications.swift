// Content notifications (docs/specs/push-notifications.md "Content notifications"): new 1:1 and
// group messages, calls, likes and comments. The server never sees the text: the sender's device
// seals a short preview to each recipient device (HPKE, X25519 + HKDF-SHA256 + AES-128-GCM, info
// "socialhub-notification-v1", wire b64url(enc || ciphertext)), and this device opens it with its
// notification key (Notification Service Extension for alerts, the app for VoIP call pushes).
// Here: the preview, the texts both apps show, the per-type switches and the ops. Anything that
// can't be opened keeps the server's generic text; nothing is dropped.
// The HPKE open needs CryptoKit (Apple platforms); the texts are Foundation-only and also build on
// Linux. Shared vectors: frontend/tests/unit/notification-seal.vectors.json.
//
// Web counterparts: frontend/static/notification-seal.js (open, format), frontend/static/reminder-sw.js,
// frontend/src/lib/notification-settings.ts, frontend/src/lib/components/NotificationTypeSettings.tsx
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The opened preview: `{"v":1,"from","group","text","post"}` (at most 512 bytes).
public struct NotificationPreview: Equatable, Sendable {
    public var from: String
    public var group: String?
    public var text: String?
    public var post: String?

    public init(from: String, group: String? = nil, text: String? = nil, post: String? = nil) {
        self.from = from; self.group = group; self.text = text; self.post = post
    }

    /// Nil for anything but a version 1 preview with a sender.
    public init?(json: JSONValue) {
        guard json["v"].int == 1, let from = json["from"].text else { return nil }
        self.from = from
        group = json["group"].text
        text = json["text"].text
        post = json["post"].text
    }

    public init?(data: Data) {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        self.init(json: json)
    }
}

/// A notification's title and body. An empty title leaves the app name as the heading.
public struct NotificationText: Equatable, Sendable {
    public var title: String
    public var body: String
    public init(title: String = "", body: String) {
        self.title = title
        self.body = body
    }
}

/// The alert kinds the server sends (APNs `kind`).
public enum NotificationKind: String, Sendable, CaseIterable {
    case message, like, comment, call
    case missedCall = "missed_call"
    case connectionRequest = "connection_request"
    case messageRequest = "message_request"
    case groupJoinRequest = "group_join_request"
    /// Someone connected with your QR code (PA-30): the push names no one; the app shows who.
    case qrConnected = "qr_connected"
    case test
}

/// What a push carries besides the text: the kind and opaque ids (top-level APNs keys, or the web
/// payload's inner object).
public struct NotificationPayload: Equatable, Sendable {
    public var kind: String
    public var chat: String?
    public var messageId: String?
    public var post: String?
    public var call: String?
    public var comment: String?
    public var person: String?
    /// A group chat's message (`"group": true`).
    public var group: Bool
    /// Calls: "voice" (or "audio") / "video".
    public var media: String?
    /// Grouped likes: the likes since the last push (1 when missing).
    public var count: Int
    public var sealed: String?
    /// A VoIP push's ids sealed by the server to this device (`"r"`: `{"v":1,"k","m","g"}`), so
    /// Apple sees only the call id; `applyRouting` fills `chat`, `media` and `group` once opened.
    public var routing: String?

    public init(kind: String, chat: String? = nil, post: String? = nil, call: String? = nil, comment: String? = nil,
                group: Bool = false, media: String? = nil, count: Int = 1, sealed: String? = nil, person: String? = nil, messageId: String? = nil) {
        self.kind = kind; self.chat = chat; self.post = post; self.call = call; self.comment = comment
        self.group = group; self.media = media; self.count = count; self.sealed = sealed
        self.person = person
        self.messageId = messageId
    }

    /// From an APNs payload's keys (`kind` plus the ids at the top level). A nested object under
    /// the kind's name (the web payload's shape) is read too.
    public init(_ json: JSONValue) {
        let kind = json["kind"].string ?? ""
        var fields = json
        if let inner = json[kind].object { fields = .object(inner) }
        self.kind = kind
        chat = fields["chat"].text ?? fields["k"].text
        messageId = fields["message_id"].text
        post = fields["post"].text
        call = fields["call"].text ?? fields["c"].text ?? fields["id"].text
        comment = fields["comment"].text
        person = fields["person"].text
        // `"g": 1` on a VoIP push: a group call.
        group = fields["group"].bool ?? (fields["g"].int == 1)
        media = fields["media"].text ?? fields["m"].text
        count = max(1, fields["count"].int ?? 1)
        sealed = fields["sealed"].text ?? fields["s"].text
        routing = fields["r"].text
    }

    /// Takes the ids from the opened `"r"` routing. Version 1 (VoIP): `k` chat, `m` media, `g`
    /// group and, with sealed push ids, `c` call. Version 2 (every alert, privacy stage a,
    /// docs/specs/privacy-architecture.md PA-10): the same keys as the old clear payload
    /// (`chat`, `message_id`, `person`, `post`, `comment`, `call`, `media`, `group`, `count`,
    /// `thread`, which `NotificationTexts.thread` derives again), so Apple sees no id at all. Anything else leaves the payload as it is.
    public mutating func applyRouting(_ opened: Data?) {
        guard let opened, let json = try? JSONDecoder().decode(JSONValue.self, from: opened) else { return }
        switch json["v"].int {
        case 1:
            if let chat = json["k"].text { self.chat = chat }
            if let media = json["m"].text { self.media = media }
            if let g = json["g"].int { group = g == 1 }
            if let call = json["c"].text { self.call = call }
        case 2:
            if let chat = json["chat"].text { self.chat = chat }
            if let message = json["message_id"].text { messageId = message }
            if let person = json["person"].text { self.person = person }
            if let post = json["post"].text { self.post = post }
            if let comment = json["comment"].text { self.comment = comment }
            if let call = json["call"].text { self.call = call }
            if let media = json["media"].text { self.media = media }
            if let flag = json["group"].bool { group = flag }
            if let count = json["count"].int { self.count = max(1, count) }
        default: return
        }
    }

    /// The routed ids as `userInfo` keys, written into the delivered notification by the service
    /// extension so taps and actions find them (they never leave the device).
    public var routedUserInfo: [String: Any] {
        var info: [String: Any] = ["kind": kind]
        if let chat { info["chat"] = chat }
        if let messageId { info["message_id"] = messageId }
        if let person { info["person"] = person }
        if let post { info["post"] = post }
        if let comment { info["comment"] = comment }
        if let call { info["call"] = call }
        if let media { info["media"] = media }
        if group { info["group"] = true }
        if count > 1 { info["count"] = count }
        return info
    }

    /// From `UNNotificationContent.userInfo` / `PKPushPayload.dictionaryPayload`.
    public init(userInfo: [AnyHashable: Any]) {
        var object: [String: JSONValue] = [:]
        for (key, value) in userInfo {
            guard let key = key as? String else { continue }
            switch value {
            case let text as String: object[key] = .string(text)
            case let flag as Bool: object[key] = .bool(flag)
            case let number as Int: object[key] = .number(Double(number))
            case let number as Double: object[key] = .number(number)
            case let inner as [String: Any]:
                var nested: [String: JSONValue] = [:]
                for (k, v) in inner {
                    if let text = v as? String { nested[k] = .string(text) }
                    else if let flag = v as? Bool { nested[k] = .bool(flag) }
                    else if let number = v as? Int { nested[k] = .number(Double(number)) }
                }
                object[key] = .object(nested)
            default: continue
            }
        }
        self.init(.object(object))
    }

    public var video: Bool { media == "video" }

    /// The Mac's incoming-call alert gets Answer and Decline (web: the notification's actions).
    public static let callCategory = "socialhub-call"
    public static let answerAction = "answer"
    public static let declineAction = "decline"
}

/// A system notification tap routes only with opaque IDs. Older pushes still open the chat.
public struct NotificationChatDestination: Equatable, Sendable {
    public let chat: String
    public let messageId: String?

    public init?(payload: NotificationPayload) {
        guard payload.kind == NotificationKind.message.rawValue, let chat = payload.chat,
              UUID(uuidString: chat) != nil else { return nil }
        self.chat = chat
        messageId = payload.messageId.flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
    }

    /// A tap that names only the chat (missed call, join request).
    public init?(chat: String) {
        guard UUID(uuidString: chat) != nil else { return nil }
        self.chat = chat
        messageId = nil
    }
}

/// The inputs for the Apple system's incoming message presentation. Use only a successfully
/// opened preview, so a generic notification never reveals a cached identity or picture.
public struct CommunicationMessage: Equatable, Sendable {
    public let sender: UUID
    public let conversation: UUID
    public let name: String
    public let groupName: String?
    public var initials: String { DemoMedia.initials(name) }

    public init?(payload: NotificationPayload, preview: NotificationPreview?) {
        guard payload.kind == NotificationKind.message.rawValue, let preview,
              let person = payload.person, let sender = UUID(uuidString: person),
              let chat = payload.chat, let conversation = UUID(uuidString: chat) else { return nil }
        let name = preview.from.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        self.sender = sender
        self.conversation = conversation
        self.name = name
        groupName = payload.group || preview.group != nil
            ? preview.group ?? L10n.Notifications.groupFallback : nil
    }
}

public enum NotificationTexts {
    /// The texts shown when the preview can't be opened (the server sends the same).
    public static func generic(_ payload: NotificationPayload) -> NotificationText? {
        switch NotificationKind(rawValue: payload.kind) {
        case .message: NotificationText(title: payload.group ? L10n.Notifications.newMessageGroup : L10n.Notifications.newMessage, body: "")
        case .call: NotificationText(title: L10n.Notifications.callIncoming, body: "")
        case .missedCall: NotificationText(title: L10n.Notifications.callMissed, body: "")
        case .like: NotificationText(title: L10n.Notifications.likeGeneric, body: "")
        case .comment: NotificationText(title: L10n.Notifications.commentGeneric, body: "")
        case .qrConnected: NotificationText(title: L10n.Profile.scanConnectedSomeone, body: "")
        default: nil
        }
    }

    /// The text for an opened preview; nil for kinds without a preview (requests, test). The same
    /// wording as the web's service worker (frontend/static/notification-seal.js `format`):
    /// 1:1: "Anna" / text. Group: "Climbing crew" / "Anna: text". Likes: "Anna liked your post",
    /// "Anna and 3 others liked your post" / “post excerpt”. Comments: "Anna commented on your
    /// post" / text + "\nOn “post excerpt”". Generic texts are titles too, as on the web.
    /// Missed calls: "Missed voice call from Anna" / "Tap to open the chat.". Mac incoming call:
    /// "Anna is calling" / "End-to-end encrypted video call. Open SocialHub to answer.".
    public static func opened(_ payload: NotificationPayload, _ preview: NotificationPreview) -> NotificationText? {
        let from = preview.from
        switch NotificationKind(rawValue: payload.kind) {
        case .message:
            let text = preview.text ?? L10n.Notifications.newMessage
            if payload.group || preview.group != nil {
                return NotificationText(title: preview.group ?? L10n.Notifications.groupFallback,
                                        body: L10n.Notifications.groupMessageBody(name: from, text: text))
            }
            return NotificationText(title: from, body: text)
        case .like:
            return NotificationText(title: likes(from: from, count: payload.count),
                                    body: preview.post.map { L10n.Notifications.quotedPost(post: $0) } ?? "")
        case .comment:
            let on = preview.post.map { L10n.Notifications.commentOn(post: $0) }
            let body = [preview.text, on].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            return NotificationText(title: L10n.Notifications.commentFrom(name: from), body: body)
        case .missedCall where payload.group:
            let media = payload.video ? L10n.Notifications.callMediaVideo : L10n.Notifications.callMediaVoice
            let title = preview.group.map { L10n.Notifications.missedGroupCallIn(media: media, group: $0) }
                ?? L10n.Notifications.missedGroupCall(media: media)
            return NotificationText(title: title, body: L10n.Notifications.missedBody)
        case .call where payload.group:
            let media = payload.video ? L10n.Notifications.callMediaVideo : L10n.Notifications.callMediaVoice
            let title = preview.group.map {
                from.isEmpty ? L10n.Notifications.callingGroupOnly(group: $0) : L10n.Notifications.callingGroup(name: from, group: $0)
            } ?? L10n.Notifications.incomingGroupCall
            return NotificationText(title: title, body: L10n.Notifications.groupCallBody(media: media))
        case .missedCall:
            let title = payload.video ? L10n.Notifications.missedVideoFrom(name: from) : L10n.Notifications.missedVoiceFrom(name: from)
            return NotificationText(title: title, body: L10n.Notifications.missedBody)
        case .call:
            return NotificationText(title: L10n.Notifications.callingFrom(name: from),
                                    body: payload.video ? L10n.Notifications.callBodyVideo : L10n.Notifications.callBodyVoice)
        default:
            return nil
        }
    }

    /// "Anna liked your post", "Anna and 1 other liked your post", "Anna and 3 others …".
    public static func likes(from: String, count: Int) -> String {
        let others = count - 1
        if others <= 0 { return L10n.Notifications.likeFrom(name: from) }
        return L10n.Notifications.likeFromOthers(count: others, name: from)
    }

    /// Notifications of one chat (or one post's likes and comments) stack together.
    public static func thread(_ payload: NotificationPayload) -> String? {
        switch NotificationKind(rawValue: payload.kind) {
        case .message, .missedCall, .call, .groupJoinRequest: payload.chat
        case .like, .comment: payload.post.map { "post:\($0)" } // i18n-ignore
        default: nil
        }
    }

    /// The text to show: the opened preview's, else the generic one, else nil (keep what came).
    /// `open` turns the sealed preview into its plaintext (nil when it can't).
    public static func resolve(_ payload: NotificationPayload, open: (String) -> Data?) -> NotificationText? {
        if let sealed = payload.sealed, let plain = open(sealed), let preview = NotificationPreview(data: plain),
           let text = opened(payload, preview) {
            return text
        }
        return generic(payload)
    }
}

/// The per-type switches (`notification_settings`; all on by default).
public struct NotificationSwitches: Equatable, Sendable, Codable {
    public var messages = true
    public var groups = true
    public var calls = true
    public var likes = true
    public var comments = true

    public init(messages: Bool = true, groups: Bool = true, calls: Bool = true, likes: Bool = true, comments: Bool = true) {
        self.messages = messages; self.groups = groups; self.calls = calls; self.likes = likes; self.comments = comments
    }

    public init(_ json: JSONValue) {
        messages = json["messages"].bool ?? true
        groups = json["groups"].bool ?? true
        calls = json["calls"].bool ?? true
        likes = json["likes"].bool ?? true
        comments = json["comments"].bool ?? true
    }

    public enum Key: String, CaseIterable, Sendable {
        case messages, groups, calls, likes, comments

        /// The switch's label in Settings (the same on the web).
        public var label: String {
            switch self {
            case .messages: L10n.Notifications.typeMessages
            case .groups: L10n.Notifications.typeGroups
            case .calls: L10n.Notifications.typeCalls
            case .likes: L10n.Notifications.typeLikes
            case .comments: L10n.Notifications.typeComments
            }
        }
    }

    public subscript(key: Key) -> Bool {
        get {
            switch key {
            case .messages: messages
            case .groups: groups
            case .calls: calls
            case .likes: likes
            case .comments: comments
            }
        }
        set {
            switch key {
            case .messages: messages = newValue
            case .groups: groups = newValue
            case .calls: calls = newValue
            case .likes: likes = newValue
            case .comments: comments = newValue
            }
        }
    }

    public var json: JSONValue {
        .object(Dictionary(uniqueKeysWithValues: Key.allCases.map { ($0.rawValue, JSONValue.bool(self[$0])) }))
    }

    /// The note under the switches (web NotificationTypeSettings): an account's are on all its
    /// devices; the demo's and a guest's on this device.
    public static func note(account: Bool) -> String {
        account ? L10n.Notifications.typesNoteAccount : L10n.Notifications.typesNoteDevice
    }

    public static var saveFailed: String { L10n.Notifications.typesSaveFailed }
}

#if canImport(CryptoKit)
/// The sealed preview (HPKE Base mode, RFC 9180).
public enum NotificationSeal {
    public static let info = Data("socialhub-notification-v1".utf8)
    public static var suite: HPKE.Ciphersuite { HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .AES_GCM_128) }

    public struct Failure: Error, Equatable {}

    /// Opens `b64url(enc(32) || ciphertext)` with this device's raw X25519 private key (32 bytes).
    public static func open(_ sealed: String, privateKey raw: Data) throws -> Data {
        guard let wire = WebAuthnJSON.data(base64URL: sealed), wire.count > 32 + 16 else { throw Failure() }
        let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw)
        var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: info,
                                           encapsulatedKey: Data(wire.prefix(32)))
        return try recipient.open(Data(wire.dropFirst(32)))
    }

    /// Seals for one device (the core does this when sending; here for tests).
    public static func seal(_ plaintext: Data, publicKey raw: Data) throws -> String {
        let key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw)
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: info)
        let ciphertext = try sender.seal(plaintext)
        return WebAuthnJSON.base64URL(sender.encapsulatedKey + ciphertext)
    }

    /// A new key pair: the raw private key (kept in the Keychain) and the public key to register.
    public static func newKey() -> (privateKey: Data, publicKey: Data) {
        let key = Curve25519.KeyAgreement.PrivateKey()
        return (key.rawRepresentation, key.publicKey.rawRepresentation)
    }

    public static func publicKey(of raw: Data) -> Data? {
        (try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw))?.publicKey.rawRepresentation
    }
}
#endif

extension LiveSession {
    /// Registers this device's notification public key (32 bytes, b64url). Accounts only;
    /// registering again replaces it.
    public func registerNotificationKey(_ publicKey: String) async throws {
        guard isSignedIn else { return }
        try await call("notification_key_register", ["public_key": .string(publicKey)])
    }

    public func notificationSwitches() async throws -> NotificationSwitches {
        NotificationSwitches(try await call("notification_settings"))
    }

    /// Saves all five switches; returns what the server keeps.
    public func setNotificationSwitches(_ switches: NotificationSwitches) async throws -> NotificationSwitches {
        let answer = try await call("notification_settings_set", switches.json)
        return answer.object == nil ? switches : NotificationSwitches(answer)
    }

    /// Mutes a chat on every device and for the push sender: an ISO time, "always", or nil to unmute.
    /// The chat list shows it at once; the server's `muted_until` follows with the next list.
    public func setChatMute(_ id: String, until: String?) async throws {
        if let index = chats.firstIndex(where: { $0.id == id }) {
            chats[index].mutedUntil = until
            chats[index].mutedSynced = true
        }
        try await call("chat_mute", ["id": .string(id), "until": until.map(JSONValue.string) ?? .null])
    }
}
