// Live session against a fake core bridge: the consent gate, journaling, the poller's banners,
// names, chats, errors and the account flows (web real.ts + social.ts behaviour).
import XCTest
@testable import SocialHubKit

/// A scripted core: ops answer from mutable server state; every call writes a journal record.
final class FakeBridge: CoreBridge, @unchecked Sendable {
    /// Codes like the core's `qr_code_local` / `sh_qr_codes`: this and the next seven slots.
    static func fakeCodes(now: Double) -> JSONValue {
        let start = (now / 25_000).rounded(.down) * 25_000
        let upcoming: [JSONValue] = (0..<8).map { i in
            ["token": .string("v2.\(Int(start / 25_000) + i).\(String(repeating: String(i), count: 150))"),
             "starts_at_ms": .number(start + Double(i) * 25_000), "ends_at_ms": .number(start + Double(i + 1) * 25_000)]
        }
        return ["token": upcoming[0]["token"], "refresh_in_ms": .number(start + 25_000 - now),
                "profile_key": .string(String(repeating: "K", count: 43)), "upcoming": .array(upcoming)]
    }

    /// `sh_qr_codes`: no queue, so never behind `beforeCall`.
    func qrCodes(material: JSONValue, nowMs: Double, count: Int) throws -> JSONValue {
        guard material["private_key"].text != nil else { throw CoreError("invalid_qr_key") }
        lock.lock(); calls.append((op: "qr_codes", args: material, bytes: nil)); lock.unlock()
        return Self.fakeCodes(now: nowMs)
    }

    let lock = NSLock()
    let apiURL: String
    private(set) var calls: [(op: String, args: JSONValue, bytes: Data?)] = []
    private var journal: JSONValue?
    private var masterKey: String?
    var failing: [String: String] = [:]
    /// Whether the server has the encrypted private profile (`profile` → `shared_published`).
    var sharedPublished = true
    /// `chat_messages` with `local: true`: the history in this device's journal (offline.md).
    var localMessages: [String: [JSONValue]] = [:]
    var restoreAsGuest = true
    var beforeCall: (@Sendable (String) async -> Void)?
    /// Holds `chat_send` until it returns (LiveSendingTests: the bubble before the core answers).
    var sendGate: (@Sendable () async -> Void)?
    /// `chat_receipts` per chat (ChatReceiptsTests); `chat_mark_read` keeps the last `through`.
    var receipts: [String: JSONValue] = [:]
    var markedRead: [String: Int] = [:]
    var readReceiptDefault = false
    /// Rough last seen (LastSeenTests): the account's switch, account id → "today"|"week"|"older",
    /// and how often the app reported use.
    var lastSeenOn = true
    var lastSeenPeople: [String: JSONValue] = [:]
    var lastSeenActivityCalls = 0
    /// `chat_send` puts the message into `messages` like the server does (under its `message_id`).
    var echoSends = true
    /// `password_login` asks for this second step (nil: signed in at once; AccountProtectionTests).
    var loginStep: String?
    /// `account_protection` (AccountProtectionTests).
    var protection: JSONValue = ["second_factor": "email", "authenticator_enrolled": false, "passkeys": 0,
                                 "recovery_key": false, "created_at": "2026-12-01T10:00:00Z", "has_connections": true,
                                 "email": "ari@example.org"]

    // Server state the tests change between polls.
    var account: JSONValue = ["id": "me1", "username": .null]
    var guestOnline = false
    var signedIn = false
    var anonymous = true
    var requests: [JSONValue] = []
    var acceptanceNotices: [JSONValue] = []
    /// Incoming requests rejected silently (`connection_requests {rejected: true}`).
    var rejectedRequests: [JSONValue] = []
    /// Profile links (docs/specs/profile-links.md): the link version; the email setting and
    /// registered alert tokens (docs/specs/invite-links.md).
    var inviteVersion = 1
    var emailRequests = true
    var nativeApp = false
    /// The `push_test` answer (PushTestTests).
    var pushTestResult: JSONValue = ["apns_configured": true, "devices": []]
    /// Content notifications (ContentNotificationsTests): the switches the server keeps.
    var notificationSwitches: JSONValue = ["messages": true, "groups": true, "calls": true, "likes": true, "comments": true]
    var inspectResult: JSONValue = ["peer": ["id": "p7", "username": "noa"], "connected": false, "pending": .null]
    var connections: [JSONValue] = []
    var names: [String: JSONValue] = [:]
    /// Private names from connections' peer cards (`peer_cards_sync` → `private_names`).
    var privateNames: [String: JSONValue]?
    /// Peer core id → shared connections (the optional `mutuals` of `peer_cards_sync`).
    var mutuals: [String: JSONValue]?
    var chatList: [JSONValue] = []
    var chatInfo: [String: JSONValue] = [:]
    /// `chat_overview` carries each chat's details (false: an older server, read per chat).
    var overviewDetails = true
    var messages: [String: [JSONValue]] = [:]
    var profileName: String?
    var usernameCheck: JSONValue = ["valid": true, "available": true, "suggestions": []]
    /// This device has a registered QR key: `qr_code_local` answers (docs/specs/offline-qr.md).
    var qrKey = false
    var feed: [JSONValue] = []
    var feedCursor: Int?
    var authorFeed: [JSONValue] = []
    var replies: [JSONValue] = []
    /// `delete_options` offers a passkey (with its challenge) for accounts.
    var passkeyDelete = false
    var mediaHandles = 0
    var transcripts: [String: JSONValue] = [:]
    /// Chunks `media_begin` reports for every file.
    var mediaChunks = 3
    var moderation: JSONValue = ["active_strikes": 0, "strikes": [], "public_posts_until": .null, "suspended_until": .null, "next": "warning"]
    var postResult: JSONValue = ["id": "post1", "status": "published"]
    var quota: JSONValue = .null
    var reportRestricts = false
    /// Share links (PostSharingTests): `post_audience`, `post_share_link` and `shared_post_open` results.
    var audienceResult: JSONValue = ["id": "c", "status": "published", "visibility": "private"]
    var shareLinkResult: JSONValue = ["url_path": "/s/AbCdEfGhIjKlMnOpQrStUv", "key": "k+y/=="]
    var sharedPost: JSONValue = .null
    var contactStore: [String: JSONValue] = [:]
    /// The private profile `private_profile_fetch` decrypts, and what you share (`profile`).
    var privateProfile: JSONValue = ["owner_id": "p9", "version": 1, "shared": ["name": "Noa", "home_city": ["name": "Berlin"]]]
    var ownShared: JSONValue = [:]
    /// `shared_loaded` of the core: false while the private profile was never read on this device.
    var sharedLoaded = true
    /// `profile_image_status` per person ("me" or a core id); none: no images.
    var imageStatus: [String: JSONValue] = [:]
    var imageSetResult: JSONValue = ["kind": "public", "version": 1]
    /// Profile picture history (ProfilePicturesTests): `profile_pictures` per person, the likes list
    /// and the like count `profile_picture_like` answers.
    var profilePictureLists: [String: JSONValue] = [:]
    var profilePictureLikes: JSONValue = ["likes": []]
    var profilePictureLikeCount: Int?
    /// `profile_background_status` per person ("me" or a core id); none: no backgrounds.
    var backgroundStatus: [String: JSONValue] = [:]
    var backgroundSetResult: JSONValue = ["kind": "public", "ai": false]
    /// The account's encrypted `chat_reminders` record as the core returns it, and the delay.
    var reminderRecord: [String: JSONValue] = [:]
    var replyDelay: JSONValue = 2880
    /// The account's private settings record (`preferences` / `preference_set`).
    var preferences: [String: JSONValue] = [:]
    /// Interests: the `interest_check` answer, the account's public interests (`me`), the
    /// stored public ones and each peer's private profile (`private_profile_refresh`).
    var interestCheck: JSONValue = ["ok": true, "check_id": "chk0", "tag": "Tag"]
    var meInterests: JSONValue = .null
    var peerShared: [String: JSONValue] = [:]
    /// Events and projects (LiveItems): the views `events`/`author_items` return, and results.
    var items: [JSONValue] = []
    var projectItems: [JSONValue] = []
    var itemResult: JSONValue = ["id": "ev1", "status": "published"]
    var rsvpResult: JSONValue = ["going": 1, "interested": 0, "mine": "going", "connections_going": [["id": "p2", "username": "mika_42"]]]
    var itemNotices: [JSONValue] = []
    var attendeeList: [JSONValue] = [["id": "p2", "username": "mika_42", "status": "going"]]
    /// Public directory and message requests (MessageRequestsTests): directory pages by offset,
    /// one listed person, requests (incoming/outgoing rows as the core returns them), declined
    /// ids, discovery settings, your public profile, blocks and the email setting.
    var directoryPages: [Int: JSONValue] = [:]
    var directoryEntry: JSONValue = ["id": "a1", "username": "mika_42", "name": "Mika", "city": "Berlin",
                                     "distance_km": .null, "photo_version": 2, "background_version": .null, "message_requests": true]
    var incomingMessageRequests: [JSONValue] = []
    var outgoingMessageRequests: [JSONValue] = []
    var declinedMessageRequests: Set<String> = []
    var discovery: JSONValue = ["listed": true, "message_requests": true]
    var ownPublicProfile: JSONValue = ["name": .null, "city": .null, "city_point": .null, "username": "ari_b"]
    var blocked: [String] = []
    /// Fixed answers for ops the switch doesn't know (media sync: `media_items`, `media_requests` …).
    var stubs: [String: JSONValue] = [:]
    /// Account security (SecurityTests): the devices, a recent "Confirm it’s you", the recovery key.
    var securityDevices: [JSONValue] = [
        ["id": "d1", "platform": "iphone", "label": "iPhone", "created_at": "2026-12-01T09:00:00Z", "last_seen_at": "2026-12-07T08:00:00Z", "current": true],
        ["id": "d2", "platform": "web", "label": "Firefox on Linux", "created_at": "2026-11-20T09:00:00Z", "last_seen_at": "2026-12-06T18:00:00Z", "current": false],
    ]
    var reauthed = false
    var hasRecoveryKey = false

    init(apiURL: String = "https://example.org/api") { self.apiURL = apiURL }

    func ops() -> [String] { lock.withLock { calls.map(\.op) } }
    func args(of op: String) -> JSONValue? { lock.withLock { calls.last { $0.op == op }?.args } }

    private var status: JSONValue {
        ["signed_in": .bool(signedIn), "anonymous": .bool(anonymous), "guest_online": .bool(guestOnline && anonymous),
         "account": signedIn ? account : .null, "email": .null, "device_id": "d1"]
    }

    func call(_ op: String, _ args: JSONValue, bytes: Data?) async throws -> JSONValue {
        if op == "chat_send", let gate = sendGate { await gate() }
        await beforeCall?(op)
        // The scripted answer is read on the main actor, where the tests set the server state up:
        // reading it from a pool thread raced with those writes (a crash in the dictionary lookup).
        return try await MainActor.run { try answer(op, args, bytes) }
    }

    private func answer(_ op: String, _ args: JSONValue, _ bytes: Data?) throws -> JSONValue {
        try lock.withLock {
            calls.append((op, args, bytes))
            journal = ["api_url": .string(apiURL), "after": .string(op), "n": .number(Double(calls.count))]
            if op == "chat_reader_restore" {
                signedIn = true; anonymous = restoreAsGuest; guestOnline = true
                return status
            }
            if op == "chat_messages", args["local"] == true {
                var rows = localMessages[args["id"].string ?? ""] ?? []
                let limit = args["limit"].int ?? rows.count
                if args["unreadFromDevice"] == true {
                    let through = receipts[args["id"].string ?? ""]?["device_read_through"].int ?? 0
                    return .array(Array(rows.filter { ($0["sequence"].int ?? 0) > through && $0["sender_id"].string != "me1" }.prefix(limit)))
                }
                if let before = args["before"].text, let i = rows.firstIndex(where: { $0["id"].string == before }) {
                    rows = Array(rows[..<i].suffix(limit))
                } else if let after = args["after"].text, let i = rows.firstIndex(where: { $0["id"].string == after }) {
                    rows = Array(rows.dropFirst(i + 1).prefix(limit))
                } else if let around = args["around"].text {
                    guard let i = rows.firstIndex(where: { $0["id"].string == around }) else { return [] }
                    rows = Array(rows.dropFirst(max(0, i - limit / 2)).prefix(limit))
                } else {
                    rows = Array(rows.suffix(limit))
                }
                return .array(rows)
            }
            if let error = failing[op] { throw CoreError(error) }
            if let stub = stubs[op] { return stub }
            switch op {
            case "status": return status
            case "guest_start":
                signedIn = true; anonymous = true; masterKey = "master-1"
                profileName = args["username"].string
                if let name = args["name"].string { ownShared = ["name": .string(name)] }
                return status
            case "guest_connect": guestOnline = true; return status
            case "profile":
                return ["username": profileName.map(JSONValue.string) ?? .null,
                        "shared": sharedLoaded ? ownShared : [:], "shared_loaded": .bool(sharedLoaded),
                        "shared_published": .bool(sharedPublished)]
            case "profile_private_interests_set":
                var shared = ownShared.object ?? [:]
                shared["interests"] = args["interests"].isNull ? nil : args["interests"]
                ownShared = .object(shared)
                return ["username": profileName.map(JSONValue.string) ?? .null, "shared": ownShared]
            case "profile_shared_set":
                ownShared = args["shared"]
                return ["username": profileName.map(JSONValue.string) ?? .null, "shared": ownShared]
            case "profile_private_name_set":
                var shared = ownShared.object ?? [:]
                if let name = args["name"].string, !name.isEmpty { shared["name"] = .string(name) } else { shared["name"] = nil }
                ownShared = .object(shared)
                return ["username": profileName.map(JSONValue.string) ?? .null, "shared": ownShared]
            case "private_profile_fetch": return privateProfile
            case "connection_preview":
                return ["peer": ["id": "p9", "username": "noa"], "ticket": "preview-ticket", "shared": privateProfile["shared"]]
            case "profile_set": profileName = args["username"].string; return ["username": args["username"]]
            case "peer_cards_sync":
                var result: [String: JSONValue] = ["names": .object(names)]
                if let mutuals { result["mutuals"] = .object(mutuals) }
                if let privateNames { result["private_names"] = .object(privateNames) }
                return .object(result)
            case "connection_acceptance_notices": return .array(acceptanceNotices)
            case "connection_acceptance_notice_claim":
                guard let index = acceptanceNotices.firstIndex(where: { $0["id"] == args["id"] }) else { return .bool(false) }
                acceptanceNotices.remove(at: index)
                return .bool(true)
            case "connection_requests": return .array(args["rejected"].bool == true ? rejectedRequests : requests)
            case "profile_link":
                if args["reset"].bool == true { inviteVersion += 1 }
                return ["id": "me1", "code": .string("cod\(inviteVersion)" + String(repeating: "A", count: 43 - 3 - String(inviteVersion).count)),
                        "version": .number(Double(inviteVersion)), "fingerprint": .string(String(repeating: "ab", count: 32))]
            case "profile_link_chat":
                let owner = args["owner_id"].string ?? ""
                let chat = (args["existing"].string).flatMap { $0.isEmpty ? nil : $0 } ?? "link-chat-\(owner)"
                chatInfo[chat] = ["kind": "direct", "link": "sent", "members": [["id": .string(owner), "username": "noa"]]]
                if !chatList.contains(where: { $0["id"].string == chat }) {
                    chatList.append(["id": .string(chat), "sequence": 0])
                }
                return ["chat_id": .string(chat), "owner": ["id": .string(owner), "username": "noa"], "new": true]
            case "profile_link_met": return ["id": "req-met", "state": "pending"]
            case "connection_reject":
                let id = args["id"].string ?? ""
                if let row = requests.first(where: { $0["id"].string == id }) { rejectedRequests.append(row) }
                requests.removeAll { $0["id"].string == id }
                return [:]
            case "connection_restore":
                let id = args["id"].string ?? ""
                if let row = rejectedRequests.first(where: { $0["id"].string == id }) { requests.append(row) }
                rejectedRequests.removeAll { $0["id"].string == id }
                return [:]
            case "email_settings":
                return ["connection_requests": .bool(emailRequests), "native_app": .bool(nativeApp)]
            case "email_settings_set":
                emailRequests = args["connection_requests"].bool ?? emailRequests
                return ["connection_requests": .bool(emailRequests), "native_app": .bool(nativeApp)]
            case "directory":
                return directoryPages[args["offset"].int ?? 0] ?? ["people": [], "next_offset": .null]
            case "directory_person":
                guard args["id"] == directoryEntry["id"] else { throw CoreError("404: unavailable") }
                return directoryEntry
            case "public_profile": return ownPublicProfile
            case "public_profile_set":
                // Only the keys sent change (the server keeps the others since 5 Dec 2026).
                var next = ownPublicProfile.object ?? [:]
                for key in ["name", "city", "city_point", "about", "links"] {
                    if let value = args.object?[key] { next[key] = value }
                }
                if next["city"]?.isNull ?? true { next["city_point"] = .null }
                ownPublicProfile = .object(next)
                return ownPublicProfile
            case "discovery_settings": return discovery
            case "discovery_settings_set":
                var next = discovery.object ?? [:]
                for key in ["listed", "message_requests"] { if let on = args[key].bool { next[key] = .bool(on) } }
                discovery = .object(next)
                return discovery
            case "message_requests":
                let declinedOnly = args["declined"].bool == true
                let incoming = incomingMessageRequests.filter { declinedMessageRequests.contains($0["id"].string ?? "") == declinedOnly }
                return ["incoming": .array(incoming), "outgoing": .array(declinedOnly ? [] : outgoingMessageRequests)]
            case "message_request_send":
                if discovery["message_requests"].bool == false { throw CoreError("403: message_requests_off") }
                let row: JSONValue = ["id": "mr-out-1", "state": "pending", "chat_id": .null, "created_at": "2026-12-04T10:00:00Z",
                                      "text": args["text"], "unreadable": false,
                                      "person": ["id": args["recipient_id"], "username": "mika_42", "name": "Mika", "city": "Berlin", "photo_version": .null]]
                if !outgoingMessageRequests.contains(where: { $0["person"]["id"] == args["recipient_id"] }) { outgoingMessageRequests.append(row) }
                return ["id": "mr-out-1", "state": "pending"]
            case "message_request_accept":
                let id = args["id"].string ?? ""
                guard let index = incomingMessageRequests.firstIndex(where: { $0["id"].string == id }) else { throw CoreError("unavailable") }
                var row = incomingMessageRequests[index].object ?? [:]
                row["state"] = "accepted"; row["chat_id"] = .string("chat-\(id)")
                incomingMessageRequests[index] = .object(row)
                return ["chat_id": .string("chat-\(id)")]
            case "message_request_decline": declinedMessageRequests.insert(args["id"].string ?? ""); return ["state": "declined"]
            case "message_request_restore": declinedMessageRequests.remove(args["id"].string ?? ""); return ["state": "pending"]
            case "block":
                let id = args["id"].string ?? ""
                blocked.append(id)
                incomingMessageRequests.removeAll { $0["person"]["id"].string == id }
                return [:]
            case "unblock": blocked.removeAll { $0 == args["id"].string }; return [:]
            case "alert_token": nativeApp = true; return [:]
            case "push_test": return pushTestResult
            case "notification_key_register": return [:]
            case "notification_settings": return notificationSwitches
            case "notification_settings_set": notificationSwitches = args; return args
            case "chat_mute": return [:]
            case "connections": return .array(connections)
            case "chats": return ["chats": .array(chatList)]
            // The list with each chat's `group_info` inline (docs/specs/chat-list.md); a chat
            // without details here is read with `group_info` by the app.
            case "chat_overview":
                return ["chats": .array(chatList.map { row in
                    var item = row.object ?? [:]
                    if overviewDetails, let info = chatInfo[row["id"].string ?? ""] { item["info"] = info }
                    return .object(item)
                })]
            // The app reads chats through `group_info` (one-to-one chats: `kind: direct`).
            case "chat_info", "group_info": return chatInfo[args["id"].string ?? ""] ?? ["members": []]
            case "group_create":
                let id = "g\(chatList.count + 1)"
                chatList.append(["id": .string(id), "sequence": 1])
                let members: [JSONValue] = [["id": "me1", "username": "ari"]]
                    + (args["members"].array ?? []).map { ["id": $0, "username": .string("user_\($0.string ?? "")")] }
                chatInfo[id] = ["kind": "group", "name": args["name"], "members": .array(members), "admins": ["me1"],
                                "owner_id": "me1", "photo": .bool(bytes != nil), "version": 1, "live_state": "ready"]
                messages[id] = [["id": "s1", "sender": "ari", "sender_id": "me1", "text": "", "created_at": "2026-11-29T10:00:00Z",
                                 "system": ["type": "created", "name": args["name"]]]]
                return ["id": .string(id)]
            case "group_add", "group_remove", "group_rename", "group_role", "group_photo_set", "group_maintain": return [:]
            // Chat photos and videos (docs/specs/chat-media.md): one chunk per file.
            case "space_create":
                return ["space": ["id": args["id"], "title": args["title"], "saved": args["save_to_account"]]]
            // (media_begin, media_upload_part and the variants are answered further down, once:
            // a second `case` for them here would shadow that and break the handle numbering.)
            case "chat_send_media": return ["id": "sent-media-1"]
            // Receiver transcripts (docs/specs/chat-files.md): kept per account by the core.
            case "chat_transcript_save":
                transcripts["\(args["message"].string ?? "")/\(args["index"].int ?? 0)"] = ["text": args["text"], "language": args["language"]]
                return ["text": args["text"]]
            case "chat_transcripts": return .object(transcripts)
            case "chat_create":
                chatList.append(["id": "c-new", "sequence": 0])
                chatInfo["c-new"] = ["members": [["id": "me1"], ["id": args["peer_id"]]]]
                return ["id": "c-new"]
            case "group_leave":
                let id = args["id"].string ?? ""
                chatList.removeAll { $0["id"].string == id }
                return ["left": true]
            case "chat_messages":
                let rows = messages[args["id"].string ?? ""] ?? []
                return .array(Array(rows.suffix(args["limit"].int ?? rows.count)))
            case "chat_receipts": return receipts[args["id"].string ?? ""] ?? ["known": false]
            case "chat_mark_read":
                markedRead[args["id"].string ?? ""] = args["through"].int
                return ["ok": true]
            case "read_receipts_settings": return ["default": .bool(readReceiptDefault), "chats": [:]]
            case "last_seen":
                return ["enabled": .bool(lastSeenOn), "people": lastSeenOn ? .object(lastSeenPeople) : [:]]
            case "last_seen_set":
                lastSeenOn = args["on"].bool ?? lastSeenOn
                return ["ok": true]
            case "last_seen_activity":
                lastSeenActivityCalls += 1
                return ["ok": true]
            case "read_receipts_set":
                if args["scope"].string == "default" { readReceiptDefault = args["on"].bool ?? false }
                return ["ok": true]
            case "chat_cancel_send": return ["cancelled": true]
            case "chat_send":
                // The core ends the chat's manual reminder after a reply.
                reminderRecord[args["id"].string ?? ""] = nil
                let id = args["message_id"].string ?? UUID().uuidString.lowercased()
                if echoSends {
                    messages[args["id"].string ?? "", default: []].append(
                        ["id": .string(id), "sender": "ari", "sender_id": "me1", "text": args["text"],
                         "attachment": args["filename"], "sticker": args["sticker"], "picture_reply": args["picture_reply"],
                         "created_at": "2026-12-06T16:00:00Z", "sequence": .number(Double((messages[args["id"].string ?? ""]?.count ?? 0) + 1))])
                }
                return ["id": .string(id)]
            case "chat_clear":
                // "Clear chat" for everyone (docs/specs/chat-clear.md): only the clear line is left.
                let id = args["id"].string ?? ""
                messages[id] = [["id": "cl1", "sender": "ari", "sender_id": "me1", "text": "", "sequence": 3,
                                 "created_at": "2026-12-06T17:20:00Z", "system": ["type": "cleared", "through": 2]]]
                return ["cleared": true, "through": 2]
            case "chat_delete":
                // The server leaves the chat out of the list; the core drops its reminder.
                let id = args["id"].string ?? ""
                chatList.removeAll { $0["id"].string == id }
                reminderRecord[id] = nil
                return ["deleted": true, "through": 1]
            case "chat_reminders": return .object(reminderRecord)
            case "chat_reminder_set":
                let id = args["id"].string ?? ""
                if let at = args["at"].string {
                    reminderRecord[id] = ["at": .string(at), "wake": reminderRecord[id]?["wake"] ?? .string("wake-\(id)")]
                } else {
                    reminderRecord[id] = nil
                }
                return .object(reminderRecord)
            case "preferences": return .object(preferences)
            case "preference_set":
                let key = args["key"].string ?? ""
                if args["value"].isNull { preferences[key] = nil } else { preferences[key] = args["value"] }
                return .object(preferences)
            case "reply_reminders": return ["delay_minutes": replyDelay]
            case "reply_reminders_set": replyDelay = args["delay_minutes"]; return ["delay_minutes": replyDelay]
            case "qr_code_local":
                guard qrKey else { throw CoreError("qr_key_missing") }
                return Self.fakeCodes(now: Date().timeIntervalSince1970 * 1000)
            case "qr_material":
                guard qrKey else { throw CoreError("qr_key_missing") }
                return ["key_id": "k1", "private_key": "secret", "fingerprint": "f", "offset_ms": 0,
                        "expires_ms": .number(9e12), "profile_key": .string(String(repeating: "K", count: 43))]
            case "connection_code": return ["token": .string("v1.abc.1.\(String(repeating: "a", count: 64)).\(String(repeating: "B", count: 43))"), "refresh_in_ms": 25000, "profile_key": .string(String(repeating: "K", count: 43))] as JSONValue
            case "connection_scan":
                return ["id": "req9", "state": "pending", "peer": ["id": "p9", "username": "noa", "card_name": .null]]
            case "connection_accept", "connection_decline": return [:]
            case "username_check": return usernameCheck
            case "email_code": return ["verification_id": "ver1"]
            case "signup_prepare": return status
            case "passkey_login_options":
                // Discoverable: no allowed credentials, no PRF yet.
                return ["challenge_id": "c1", "options": ["challenge": "AAEC", "rpId": "example.org", "userVerification": "required"]]
            case "passkey_login_discover":
                return ["challenge_id": "c2", "options": ["challenge": "BAUG", "rpId": "example.org", "userVerification": "required",
                        "allowCredentials": [["id": "Cg", "type": "public-key"]], "extensions": ["prf": ["eval": ["first": "c2FsdA"]]]]]
            case "password_login":
                if let step = loginStep { return ["step": .string(step)] }
                signedIn = true; anonymous = false; masterKey = "master-2"
                return status
            case "password_login_code":
                signedIn = true; anonymous = false; masterKey = "master-2"; loginStep = nil
                return status
            case "password_login_migrate":
                // Older account: the core waits for the chosen factor's code (client-core login.rs).
                return ["step": args["method"].string == "email" ? "email_code" : "authenticator"]
            case "password_login_resend", "second_factor_set", "authenticator_confirm": return [:]
            case "recover_email_code": return ["verification_id": "rv1"]
            case "backup_code_count": return ["count": 2]
            case "backup_codes_replace": return ["codes": ["B-TEST-0001", "B-TEST-0002"]]
            case "recover_authenticator":
                return status
            case "recover":
                signedIn = true; anonymous = false; masterKey = "master-2"
                var result = status
                if case .object(var fields) = result { fields["recovery_key"] = "NEW1-KEY2-ABCD"; result = .object(fields) }
                return result
            case "account_protection": return protection
            case "authenticator_start":
                return ["secret": "JBSWY3DPEHPK3PXP", "uri": "otpauth://totp/SocialHub:ari%40example.org?secret=JBSWY3DPEHPK3PXP&issuer=SocialHub"]
            case "passkey_register_options":
                return ["challenge_id": "r1", "options": ["rp": ["name": "SocialHub", "id": "example.org"],
                        "user": ["id": "bWUx", "name": "ari", "displayName": "ari"], "challenge": "BgcI",
                        "excludeCredentials": [["id": "Cw", "type": "public-key"]], "extensions": ["prf": [:]]]]
            case "passkey_register_finish":
                return ["credential_id": "k1", "next": ["challenge_id": "r2", "options": ["challenge": "CQoL", "rpId": "example.org",
                        "allowCredentials": [["id": "Cg", "type": "public-key"]], "extensions": ["prf": ["eval": ["first": "c2FsdA"]]]]]]
            case "passkey_enroll": return ["enrolled": true]
            case "signup", "authenticator_login", "passkey_login_finish":
                signedIn = true; anonymous = false; masterKey = "master-2"
                account = ["id": "me1", "username": args["username"].string.map(JSONValue.string) ?? "ari"]
                return status
            case "sign_out": signedIn = false; return ["signed_in": false]
            case "feed_page": return ["posts": .array(feed), "next_cursor": feedCursor.map { .number(Double($0)) } ?? .null]
            case "author_page": return ["posts": .array(authorFeed), "next_cursor": .null]
            case "media_prepare":
                mediaHandles += 1
                return ["handle": .string("h\(mediaHandles)")]
            case "media_begin":
                mediaHandles += 1
                return ["handle": .string("h\(mediaHandles)"), "chunks": .number(Double(mediaChunks))]
            case "media_upload_part":
                let done = min(mediaChunks, (args["first"].int ?? 0) + (args["count"].int ?? 1))
                return ["handle": args["handle"], "done": .number(Double(done)), "total": .number(Double(mediaChunks)),
                        "complete": .bool(done >= mediaChunks)]
            case "media_ai_check": return ["ai": false]
            case "moderation_status": return moderation
            case "moderation_notices_seen": return [:]
            case "post_quota": return quota
            case "media_preview", "media_feed", "media_poster", "media_keyframe", "media_discard", "post_delete": return [:]
            case "post": return postResult
            case "post_replies": return ["posts": .array(replies), "next_cursor": .null]
            case "report": return ["restricted": .bool(reportRestricts)]
            case "interest_check": return interestCheck
            case "public_interests_set":
                meInterests = ["ids": args["ids"], "custom": .array((args["custom"].array ?? []).map { $0["tag"] })]
                return ["interests": meInterests]
            case "me": return ["plan": "free", "profile_status": "validated", "account": ["id": "me1", "interests": meInterests]]
            case "private_profile_refresh":
                guard let shared = peerShared[args["peer_id"].string ?? ""] else { throw CoreError("404: private_profile_not_found") }
                return ["owner_id": args["peer_id"], "version": 1, "shared": shared]
            case "post_audience": return audienceResult
            case "post_share_link": return shareLinkResult
            case "post_stop_sharing": return [:]
            case "shared_post_open":
                if sharedPost.isNull { throw CoreError("404: share_link_expired") }
                return sharedPost
            case "events": return ["items": .array(items)]
            case "event_get", "item_get": return items.first(where: { $0["id"] == args["id"] }) ?? .null
            case "author_items": return ["items": .array(args["kind"] == "project" ? projectItems : items)]
            case "item_create", "item_update": return itemResult
            case "item_delete": return ["id": args["id"], "deleted": true]
            case "event_rsvp", "event_leave", "event_signup": return rsvpResult
            case "event_decide": return ["approval": args["decision"]]
            case "event_decide_all", "event_joining": return ["who": args["who"] == .null ? "everyone" : args["who"], "waiting": 0]
            case "event_attendees": return ["attendees": .array(attendeeList)]
            case "event_ics": return ["ics": "BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n", "filename": "picnic.ics"]
            case "item_notices": return ["notices": .array(itemNotices)]
            case "item_notices_seen": return ["seen": .number(Double(args["ids"].array?.count ?? 0))]
            case "profile_image_status": return imageStatus[args["person"].string ?? ""] ?? ["public": .null, "private": false]
            case "profile_image_set", "private_profile_image_set_checked": return imageSetResult
            case "profile_image_remove": return ["removed": true]
            case "profile_pictures": return profilePictureLists[args["person"].string ?? ""] ?? ["pictures": []]
            case "profile_picture_like":
                return ["liked": args["liked"], "likes": profilePictureLikeCount.map { .number(Double($0)) } ?? .null]
            case "profile_picture_likes": return profilePictureLikes
            case "profile_picture_visibility": return ["id": args["id"], "visibility": args["visibility"]]
            case "profile_picture_delete": return ["deleted": true]
            case "profile_background_status": return backgroundStatus[args["person"].string ?? ""] ?? ["public": .null, "private": .null]
            case "profile_background_set", "private_profile_background_set_checked": return backgroundSetResult
            case "profile_background_crop": return ["kind": args["kind"], "crop": args["crop"]]
            case "profile_background_remove": return ["removed": true]
            case "contacts": return .array(Array(contactStore.values))
            case "contact_refresh_shared":
                return contactStore[args["id"].string ?? ""] ?? .null
            case "contact_save":
                let id = args["id"].string ?? "c\(contactStore.count + 1)"
                var form = args["form"]
                form["id"] = .string(id)
                form["home_cities"] = form["home_cities"].isNull ? [] : form["home_cities"]
                form["accounts"] = form["accounts"].isNull ? [] : form["accounts"]
                form["created_at"] = "2026-11-28T10:00:00.000Z"
                if bytes != nil { form["photo"] = ["object_id": "o1", "size": 3, "mime": "image/jpeg"] }
                contactStore[id] = form
                return form
            case "contact_delete": contactStore[args["id"].string ?? ""] = nil; return [:]
            case "export_server":
                return ["server": ["schema": "socialhub.server-export", "version": 1, "identity": ["kind": anonymous ? "guest" : "account", "id": "me1"]],
                        "decrypted": ["contacts": [["name": "Robin"]], "peer_names": [:], "posts": [], "chats": [:]]]
            case "delete_options":
                if anonymous { return ["kind": "guest", "methods": ["confirm"]] }
                return passkeyDelete
                    ? ["kind": "account", "methods": ["passkey", "authenticator"], "email": .null,
                       "passkey": ["challenge_id": "d1", "options": ["challenge": "DA0O", "rpId": "example.org",
                                   "allowCredentials": [["id": "Cg", "type": "public-key"]], "userVerification": "required"]]]
                    : ["kind": "account", "methods": ["authenticator", "email"], "email": "ari@example.test"]
            case "delete_email_code": return ["verification_id": "del1"]
            case "delete_account":
                if !anonymous && args["method"].isNull { throw CoreError("403: reauthentication_required") }
                signedIn = false; guestOnline = false; masterKey = nil
                return ["deleted": true, "kind": anonymous ? "guest" : "account"]
            // Account security (SecurityTests, docs/specs/account-security.md).
            case "device_platform": return ["platform": args["platform"]]
            case "security_devices": return ["devices": .array(securityDevices), "reauth_until": .null]
            case "security_device_sign_out":
                securityDevices.removeAll { $0["id"].string == args["id"].string }
                return ["signed_out": 1]
            case "security_sign_out_others":
                let before = securityDevices.count
                securityDevices.removeAll { $0["current"].bool != true }
                return ["signed_out": .number(Double(before - securityDevices.count))]
            case "security_reauth_options": return ["methods": ["authenticator", "email"], "email": "ari@example.test"]
            case "security_reauth_email_code": return ["verification_id": "re1"]
            case "security_reauth": reauthed = true; return ["reauth_until": "2026-12-07T10:10:00Z"]
            case "change_password", "recovery_key_create", "recovery_key_remove":
                if !reauthed { throw CoreError("403: reauthentication_required") }
                if op == "recovery_key_create" { hasRecoveryKey = true; return ["recovery_key": "ABCD-EFGH-JKMN-PQRS"] }
                if op == "recovery_key_remove" { hasRecoveryKey = false; return ["recovery_key": false, "password": true, "passkeys": 0] }
                return ["changed": true]
            case "recovery_status": return ["recovery_key": .bool(hasRecoveryKey), "password": true, "passkeys": 1]
            default: throw CoreError("unknown_op")
            }
        }
    }

    func restore(record: JSONValue, master: String) async throws -> JSONValue {
        try lock.withLock {
            calls.append(("restore", record, nil))
            if let error = failing["restore"] { throw CoreError(error) }
            signedIn = true; anonymous = restoreAsGuest; guestOnline = true; masterKey = master
            return status
        }
    }
    func takeJournal() async -> JSONValue? { lock.withLock { defer { journal = nil }; return journal } }
    func master() async -> String? { lock.withLock { masterKey } }
    func chatFile(chat: String, message: String) async throws -> Data { Data("file".utf8) }
    func profileImage(person: String, kind: String, size: String) async throws -> Data {
        try lock.withLock {
            calls.append(("profile_image", ["person": .string(person), "kind": .string(kind), "size": .string(size)], nil))
            if let error = failing["profile_image"] { throw CoreError(error) }
            return Data("\(person)-\(kind)-\(size)".utf8)
        }
    }
    func profileBackground(person: String, kind: String, size: String) async throws -> Data {
        try lock.withLock {
            calls.append(("profile_background", ["person": .string(person), "kind": .string(kind), "size": .string(size)], nil))
            if let error = failing["profile_background"] { throw CoreError(error) }
            return Data("bg-\(person)-\(kind)-\(size)".utf8)
        }
    }
    func contactPhoto(id: String) async throws -> Data { Data("photo-\(id)".utf8) }
    func chatMedia(chat: String, message: String, index: Int, part: String) async throws -> Data {
        try lock.withLock {
            calls.append(("chat_media", ["chat": .string(chat), "message": .string(message), "index": .number(Double(index)), "part": .string(part)], nil))
            if let error = failing["chat_media"] { throw CoreError(error) }
            return Data("\(chat)-\(message)-\(index)-\(part)".utf8)
        }
    }
    func groupPhoto(chat: String, size: String) async throws -> Data {
        lock.withLock { calls.append(("group_photo", ["id": .string(chat), "size": .string(size)], nil)) }
        return Data("group-\(chat)-\(size)".utf8)
    }
    func postMedia(post: String, index: Int, part: String) async throws -> Data {
        try lock.withLock {
            calls.append(("post_media", ["post": .string(post), "index": .number(Double(index)), "part": .string(part)], nil))
            if let error = failing["post_media"] { throw CoreError(error) }
            return Data("\(post)-\(index)-\(part)".utf8)
        }
    }
}

@MainActor
final class LiveSessionTests: XCTestCase {
    var bridge: FakeBridge!
    var journal: MemoryJournalStore!
    var keys: MemoryMasterKeyStore!
    var defaults: UserDefaults!

    override func setUp() async throws {
        bridge = FakeBridge()
        journal = MemoryJournalStore()
        keys = MemoryMasterKeyStore()
        let suite = "LiveSessionTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    func makeSession(profile: String? = nil, sleep: @escaping LiveSleep = { _ in }) -> LiveSession {
        let store = LocalProfileStore(defaults: defaults)
        if let profile { store.accept(name: profile) }
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys)
        return LiveSession(client: client, profileStore: store, autoPoll: false, sleep: sleep)
    }

    func testContactInviteInspectionAndRedemptionAreSeparateCoreCalls() async throws {
        let session = makeSession()
        let token = String(repeating: "A", count: 43)
        let fingerprint = String(repeating: "0a", count: 32)
        bridge.stubs["contact_invite_create"] = ["token": .string(token), "fingerprint": .string(fingerprint)]
        bridge.stubs["contact_invite_inspect"] = ["name": "Marco", "photo": ["id": "inviter", "version": 1]]
        bridge.stubs["contact_invite_redeem"] = ["id": "inviter"]
        bridge.stubs["contact_invite_revoke_for_contact"] = .null
        let url = try await session.contactInviteLink("imported")
        let link = try XCTUnwrap(InviteLinks.parse(url))
        let inviter = try await session.inspectContactInvite(link)
        XCTAssertEqual(inviter.name, "Marco")
        XCTAssertEqual(inviter.photo?.path, "/api/people/inviter/profile-image")
        XCTAssertEqual(bridge.args(of: "contact_invite_create"), ["contact_id": "imported"])
        XCTAssertNil(bridge.args(of: "contact_invite_redeem"))
        try await session.redeemContactInvite(link)
        XCTAssertEqual(bridge.args(of: "contact_invite_redeem"), bridge.args(of: "contact_invite_inspect"))
        try await session.revokeContactInvites(forContact: "imported")
        XCTAssertEqual(bridge.args(of: "contact_invite_revoke_for_contact"), ["contact_id": "imported"])
    }

    func testSpaceWritesUseLiveCoreAndReturnOwnedRecord() async throws {
        let session = makeSession()
        let draft: JSONValue = ["title": "Community workshop", "address": "10 Canal Road", "interests": ["repair"]]
        do {
            _ = try await session.writeSpace(draft)
            XCTFail("Guest write succeeded")
        } catch {
            XCTAssertEqual(error as? CoreError, .accountRequired)
        }
        XCTAssertFalse(bridge.calls.contains { $0.op == "space_create" })

        _ = try await session.passwordLogin(email: "ari@example.org", password: "correct horse battery")
        let row: JSONValue = ["id": "space-1", "title": draft["title"], "address": draft["address"],
                              "interests": draft["interests"], "own": true, "saved": false]
        bridge.stubs["space_create"] = ["space": row]
        let created = try await session.writeSpace(draft)
        var expectedCreate = draft
        expectedCreate["save_to_account"] = .bool(true)
        XCTAssertEqual(bridge.args(of: "space_create"), expectedCreate)
        XCTAssertEqual(created.id, "space-1")
        XCTAssertEqual(created.address, "10 Canal Road")
        XCTAssertEqual(created.interests, ["repair"])
        XCTAssertEqual(created.own, true)
        XCTAssertFalse(created.saved)
        XCTAssertEqual(created.image, "")

        bridge.stubs["space_update"] = ["space": row]
        _ = try await session.writeSpace(draft, editing: created.id)
        XCTAssertEqual(bridge.args(of: "space_update"), ["id": "space-1", "space": draft])
    }

    /// A guest who is online (device registered), as after `connectDevice`.
    func onlineGuest() async throws -> LiveSession {
        let session = makeSession(profile: "ari")
        try await session.connectDevice(.connect)
        XCTAssertEqual(session.phase, .guest)
        XCTAssertEqual(session.status?.guestOnline, true)
        return session
    }

    func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: Consent gate

    func testConsentGateBlocksGuestStartUntilAcceptedAndStoresDateAndVersions() async throws {
        let session = makeSession()
        let task = Task { try await session.ensureGuestIdentity(.share) }
        await waitUntil { session.prompt != nil }
        XCTAssertEqual(session.prompt, ProfilePrompt(reason: .share, renewal: false))
        XCTAssertFalse(bridge.ops().contains("guest_start"), "no device identity before consent")
        XCTAssertNil(journal.saves.first { $0["after"] == "guest_start" })

        let accepted = Date(timeIntervalSince1970: 1_796_000_000)
        session.acceptProfile(name: "Ari Apple", now: accepted)
        try await task.value
        // The private name, no username (guests have none since 30 Nov 2026).
        XCTAssertEqual(bridge.args(of: "guest_start"), ["name": "Ari Apple"])
        XCTAssertEqual(session.phase, .guest)
        let stored = LocalProfileStore(defaults: defaults)
        XCTAssertEqual(stored.name, "Ari Apple")
        XCTAssertEqual(stored.username, "")
        XCTAssertEqual(stored.consent?.acceptedAt, LocalProfileStore.isoString(accepted))
        XCTAssertEqual(stored.consent?.terms, LegalVersions.terms)
        XCTAssertEqual(stored.consent?.privacy, LegalVersions.privacy)
        XCTAssertNil(session.prompt)
    }

    func testDismissedConsentThrowsProfileRequiredAndCreatesNoIdentity() async throws {
        let session = makeSession()
        let task = Task { try await session.ensureGuestIdentity(.connect) }
        await waitUntil { session.prompt != nil }
        session.dismissPrompt()
        do {
            try await task.value
            XCTFail("expected profile_required")
        } catch {
            XCTAssertEqual(CoreErrors.code(error), "profile_required")
        }
        XCTAssertFalse(bridge.ops().contains("guest_start"))
        XCTAssertEqual(session.phase, .signedOut)
    }

    func testStaleConsentAsksAgainAsRenewal() async throws {
        let store = LocalProfileStore(defaults: defaults)
        store.setUsername("mika_42")
        store.storeConsent(LocalConsent(acceptedAt: "2026-11-01T09:00:00.000Z", terms: "old", privacy: "old"))
        let session = makeSession()
        let task = Task { try await session.ensureGuestIdentity(.profile) }
        await waitUntil { session.prompt != nil }
        XCTAssertEqual(session.prompt?.renewal, true)
        session.acceptProfile(name: "mika_42")
        try await task.value
        // A guest from before private names: the old username is the name.
        XCTAssertEqual(bridge.args(of: "guest_start")?["name"], "mika_42")
    }

    func testExistingIdentitySyncsARenamedProfileInsteadOfStartingAgain() async throws {
        let session = try await onlineGuest()
        try await session.rename("Ari N.")
        XCTAssertEqual(bridge.ops().filter { $0 == "guest_start" }.count, 1)
        XCTAssertEqual(bridge.args(of: "profile_private_name_set"), ["name": "Ari N."])
        XCTAssertFalse(bridge.ops().contains("profile_set"), "guests have no username")
        XCTAssertEqual(LocalProfileStore(defaults: defaults).name, "Ari N.")
        XCTAssertEqual(session.ownPrivateName, "Ari N.")
    }

    /// Migration (30 Nov 2026): a guest identity with only a username gets it as its private
    /// name on load, until edited; a name already in the core wins.
    func testUsernameOnlyGuestKeepsTheUsernameAsItsName() async throws {
        _ = try await onlineGuest()
        bridge.ownShared = [:]
        bridge.profileName = "ari_old"
        let store = LocalProfileStore(defaults: defaults)
        store.forget()
        store.storeConsent(LocalConsent(acceptedAt: "2026-11-29T09:00:00.000Z", terms: LegalVersions.terms, privacy: LegalVersions.privacy))
        let session = makeSession()
        await session.start()
        try await session.syncProfileName()
        XCTAssertEqual(bridge.args(of: "profile_private_name_set"), ["name": "ari_old"])
        XCTAssertEqual(session.name, "ari_old")
        XCTAssertEqual(LocalProfileStore(defaults: defaults).name, "ari_old")
        XCTAssertTrue(session.hasProfile)
        bridge.ownShared = ["name": "Ari"]
        try await session.syncProfileName()
        XCTAssertEqual(session.name, "Ari")
    }

    func testTheQRIsMadeOnTheDeviceAtOnceWithoutTheNetwork() async throws {
        // A real wait between codes: with codes made on the device, the rotation loop has
        // nothing else to wait on, and a no-op sleep would spin on the main actor.
        let session = makeSession(profile: "ari", sleep: { try await Task.sleep(for: $0) })
        bridge.qrKey = true
        // Airplane mode: every server call fails.
        bridge.failing["connection_code"] = "offline"
        let opened = Date()
        let task = Task { await session.runConnectionCodes() }
        await waitUntil { session.connectionQRText != nil }
        let elapsed = Date().timeIntervalSince(opened)
        let link = try XCTUnwrap(session.connectionQRText)
        task.cancel()
        XCTAssertLessThan(elapsed, 0.1, "time to QR \(elapsed)s")
        let code = try XCTUnwrap(ConnectionQR.parse(link))
        XCTAssertTrue(code.token.hasPrefix("v2."))
        XCTAssertEqual(code.username, "", "a code made on the device names nobody")
        XCTAssertEqual(code.key, String(repeating: "K", count: 43))
        XCTAssertNil(session.connectionCodeError)
        XCTAssertEqual(bridge.ops().first(where: { $0 == "qr_code_local" || $0 == "connection_code" }), "qr_code_local")
    }

    /// Marco's report (20 Dec 2026): on every open the QR took a second or more. The core runs
    /// one call at a time and its calls wait on the network, so a code made through it waited
    /// behind whatever sync was running. The QR now comes from the material in memory.
    func testTheQRDrawsAtOnceWhileTheCoreIsBusyOnASlowNetworkCall() async throws {
        let session = makeSession(profile: "ari", sleep: { try await Task.sleep(for: $0) })
        bridge.qrKey = true
        await session.prepareQRMaterial()
        // From now on every core call waits two seconds, like the serial queue behind a slow sync.
        bridge.beforeCall = { _ in try? await Task.sleep(for: .seconds(2)) }
        let opened = Date()
        let task = Task { await session.runConnectionCodes() }
        await waitUntil { session.connectionQRText != nil }
        let elapsed = Date().timeIntervalSince(opened)
        task.cancel()
        print("time to QR with a busy core: \(Int(elapsed * 1000)) ms")
        XCTAssertLessThan(elapsed, 0.1, "time to QR \(elapsed)s")
        XCTAssertTrue(try XCTUnwrap(ConnectionQR.parse(try XCTUnwrap(session.connectionQRText))).token.hasPrefix("v2."))
        XCTAssertTrue(bridge.ops().contains("qr_codes"))
    }

    func testWithoutAQRKeyTheServerCodeIsUsedUntilOneIsRegistered() async throws {
        let session = makeSession(profile: "ari")
        let task = Task { await session.runConnectionCodes() }
        await waitUntil { session.connectionQRText != nil }
        task.cancel()
        XCTAssertTrue(bridge.ops().contains("connection_code"))
        XCTAssertTrue(try XCTUnwrap(ConnectionQR.parse(try XCTUnwrap(session.connectionQRText))).token.hasPrefix("v1."))
    }

    func testV2CodesParse() {
        let token = "v2.70000000.\(String(repeating: "a", count: 150))"
        let link = ConnectionQR.url(token: token, username: "", key: String(repeating: "K", count: 43))
        XCTAssertEqual(ConnectionQR.parse(link)?.token, token)
        XCTAssertNil(ConnectionQR.parse("v2.7.short"))
        XCTAssertNil(ConnectionQR.parse("v2.x.\(String(repeating: "a", count: 150))"))
    }

    func testAGuestQRCarriesNoUsername() async throws {
        let session = try await onlineGuest()
        let task = Task { await session.runConnectionCodes() }
        await waitUntil { session.connectionQRText != nil }
        task.cancel()
        let link = try XCTUnwrap(session.connectionQRText)
        let url = try XCTUnwrap(URL(string: link))
        XCTAssertEqual(url.path, "/connect")
        XCTAssertEqual(ConnectionQR.parse(link)?.username, "")
        XCTAssertFalse(session.connectionQRText?.contains("ari") ?? true)
    }

    // MARK: Journal

    func testJournalAndMasterArePersistedBeforeTheResultReturns() async throws {
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys)
        XCTAssertTrue(journal.saves.isEmpty)
        let status = try await client.call("guest_start", ["username": "ari"])
        XCTAssertEqual(status["signed_in"], true)
        XCTAssertEqual(journal.saves.count, 1, "the record is committed before the caller sees the result")
        XCTAssertEqual(journal.saves.last?["after"], "guest_start")
        XCTAssertEqual(keys.load(), "master-1")
        _ = try await client.call("profile")
        XCTAssertEqual(journal.saves.count, 2)
        XCTAssertEqual(journal.saves.last?["after"], "profile")
    }

    func testFailedCallStillCommitsAndFailedWritePoisonsTheClient() async throws {
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys)
        bridge.failing["profile"] = "401: expired"
        do { _ = try await client.call("profile"); XCTFail("expected error") } catch {
            XCTAssertEqual((error as? CoreError)?.code, "expired")
        }
        XCTAssertEqual(journal.saves.last?["after"], "profile")
        journal.failWrites = true
        do { _ = try await client.call("status"); XCTFail("expected write failure") } catch {
            XCTAssertEqual(CoreErrors.code(error), "journal_write_failed_reopen_required")
        }
        journal.failWrites = false
        do { _ = try await client.call("status"); XCTFail("poisoned") } catch {
            XCTAssertEqual(CoreErrors.code(error), "journal_write_failed_reopen_required")
        }
    }

    func testSignOutClearsJournalAndMaster() async throws {
        let session = try await onlineGuest()
        // Signing in starts background reads; they must be done before the wipe is checked.
        await session.finishBackgroundWork()
        XCTAssertNotNil(try journal.load())
        XCTAssertNotNil(keys.load())
        try await session.signOut()
        XCTAssertNil(try journal.load())
        XCTAssertNil(keys.load())
        XCTAssertEqual(session.phase, .signedOut)
        XCTAssertTrue(session.people.isEmpty)
    }

    func testStartRestoresThisServersJournalAndIgnoresAnotherServers() async throws {
        journal = MemoryJournalStore(record: ["api_url": "https://other.example.org/api"])
        keys = MemoryMasterKeyStore(master: "m")
        let ignored = makeSession()
        await ignored.start()
        XCTAssertFalse(bridge.ops().contains("restore"))
        XCTAssertEqual(ignored.phase, .signedOut)

        journal = MemoryJournalStore(record: ["api_url": .string(bridge.apiURL)])
        let restored = makeSession(profile: "ari")
        await restored.start()
        XCTAssertTrue(bridge.ops().contains("restore"))
        XCTAssertEqual(restored.phase, .guest)
        XCTAssertEqual(restored.status?.guestOnline, true)
    }

    func testFailedRestoreShowsTheNoticeAndStartsSignedOut() async throws {
        journal = MemoryJournalStore(record: ["api_url": .string(bridge.apiURL)])
        keys = MemoryMasterKeyStore(master: "m")
        bridge.failing["restore"] = "invalid_master"
        let session = makeSession()
        await session.start()
        XCTAssertEqual(session.notice, LiveSession.restoreFailedNotice)
        XCTAssertEqual(session.phase, .signedOut)
    }

    // MARK: Poller banners

    func testPollRetriesAChatWhoseReadFailed() async throws {
        let session = try await onlineGuest()
        var shown: [InAppBanner] = []
        session.onBanner = { shown.append($0) }
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p3", "username": "mika_42"]]]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p3", "text": "Hi", "created_at": "2026-11-27T10:00:00Z"]]
        await session.poll()
        XCTAssertTrue(session.ready)

        bridge.chatList = [["id": "c1", "sequence": 2]]
        bridge.messages["c1"]?.append(["id": "m2", "sender": "mika_42", "sender_id": "p3", "text": "See you!", "created_at": "2026-11-27T10:01:00Z"])
        bridge.failing["chat_messages"] = "network_unreachable"
        await session.poll()
        XCTAssertTrue(shown.isEmpty, "the read failed, so nothing is announced yet")
        bridge.failing["chat_messages"] = nil
        await session.poll()
        XCTAssertEqual(shown.last?.id, "message-c1-2", "the next tick retries the chat the failed read left behind")
    }

    func testPollerBannersForRequestsAcceptedAndMessages() async throws {
        let session = try await onlineGuest()
        var shown: [InAppBanner] = []
        session.onBanner = { shown.append($0) }
        bridge.requests = [["id": "out1", "direction": "outgoing", "peer": ["id": "p2", "username": "river_jo"], "name": .null]]
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p3", "username": "mika_42"]]]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p3", "text": "Hi", "created_at": "2026-11-27T10:00:00Z"]]
        await session.poll()
        XCTAssertTrue(session.ready)
        XCTAssertTrue(shown.isEmpty, "the first poll only learns the state")

        // A new incoming request.
        bridge.requests.append(["id": "in1", "direction": "incoming", "sender": ["id": "p4", "username": "sam"], "name": .null])
        await session.poll()
        XCTAssertEqual(shown.map(\.id), ["request-in1"])
        XCTAssertEqual(shown.last?.title, "sam says you’ve met")
        XCTAssertEqual(shown.last?.body, "Tap to see the request in People")
        XCTAssertEqual(shown.last?.target, .requests)

        // The shared core delivers the receipt-backed notice for an accepted request.
        bridge.requests.removeFirst()
        bridge.acceptanceNotices = [["id": "out1", "direction": "outgoing", "peer": ["id": "p2", "username": "river_jo"]]]
        bridge.connections = [["peer": ["id": "p2", "username": "river_jo", "card_name": .null], "close": false]]
        await session.poll()
        XCTAssertEqual(shown.last?.id, "accepted-out1")
        XCTAssertEqual(shown.last?.title, "river_jo accepted your request")
        XCTAssertEqual(shown.last?.target, .person("acct:p2"))

        // A new message in a known chat.
        bridge.chatList = [["id": "c1", "sequence": 2]]
        bridge.messages["c1"]?.append(["id": "m2", "sender": "mika_42", "sender_id": "p3", "text": "See you!", "created_at": "2026-11-27T10:01:00Z"])
        await session.poll()
        XCTAssertEqual(shown.last?.id, "message-c1-2")
        XCTAssertEqual(shown.last?.title, "mika_42")
        XCTAssertEqual(shown.last?.body, "See you!")
        XCTAssertEqual(shown.last?.target, .chat("c1"))

        // Own messages and the open chat stay quiet.
        let count = shown.count
        bridge.chatList = [["id": "c1", "sequence": 3]]
        bridge.messages["c1"]?.append(["id": "m3", "sender": "ari", "sender_id": "me1", "text": "Yes", "created_at": "2026-11-27T10:02:00Z"])
        await session.poll()
        XCTAssertEqual(shown.count, count, "no banner for your own message")
        session.openChatId = "c1"
        bridge.chatList = [["id": "c1", "sequence": 4]]
        bridge.messages["c1"]?.append(["id": "m4", "sender": "mika_42", "sender_id": "p3", "text": "Open", "created_at": "2026-11-27T10:03:00Z"])
        await session.poll()
        XCTAssertEqual(shown.count, count, "no banner for the chat on screen")
        XCTAssertEqual(session.chat("c1")?.messages.last?.text, "Open", "the open chat shows the new message")
        XCTAssertEqual(session.banners.list.count, count)
    }

    func testFirstPollDisplaysOnlyNewAcceptanceNoticesFromCore() async throws {
        let session = try await onlineGuest()
        bridge.acceptanceNotices = [["id": "qr1", "direction": "incoming", "peer": ["id": "p2", "username": "river_jo"]]]
        await session.poll()
        XCTAssertEqual(session.banners.list.map(\.title), ["river_jo connected with you"])
        XCTAssertEqual(session.banners.list.first?.acceptanceReceipt, "qr1")
        let claimed = try await session.claimAcceptanceNotice("qr1")
        XCTAssertTrue(claimed)
        session.dismissBanner("accepted-qr1")
        await session.poll()
        XCTAssertTrue(session.banners.list.isEmpty)
    }

    func testFirstMessageOfANewlySeenChatRaisesABanner() async throws {
        let session = try await onlineGuest()
        var shown: [InAppBanner] = []
        session.onBanner = { shown.append($0) }
        await session.poll()
        bridge.chatList = [["id": "c9", "sequence": 1]]
        bridge.chatInfo["c9"] = ["members": [["id": "me1", "username": "ari"], ["id": "p5", "username": "lena"]]]
        bridge.messages["c9"] = [["id": "m1", "sender": "lena", "sender_id": "p5", "text": "Hello from the café", "created_at": "2026-11-27T11:00:00Z"]]
        await session.poll()
        XCTAssertEqual(shown.map(\.id), ["message-c9-1"])
        XCTAssertEqual(session.chats.first?.title, "lena")
    }

    func testBadgeCountFollowsIncomingRequests() async throws {
        let session = try await onlineGuest()
        bridge.requests = (1...12).map { ["id": .string("r\($0)"), "direction": "incoming", "sender": ["id": .string("p\($0)"), "username": .string("user\($0)")]] }
        bridge.requests.append(["id": "o1", "direction": "outgoing", "peer": ["id": "q1", "username": "out"]])
        await session.poll()
        XCTAssertEqual(session.badgeCount, 12)
        XCTAssertEqual(session.outgoing.count, 1)
        XCTAssertEqual(PendingRequest.badge(session.badgeCount), "9+")
        try await session.declineRequest("r1")
        try await session.acceptRequest("r2")
        XCTAssertEqual(session.badgeCount, 10)
        XCTAssertEqual(session.incoming.first?.name, "user3")
    }

    // MARK: Names

    func testNamePrecedenceAndRenamePropagation() async throws {
        let session = try await onlineGuest()
        bridge.connections = [
            ["peer": ["id": "p1", "username": "river_jo", "card_name": "river"], "close": true],
            ["peer": ["id": "p2", "username": "mika_42", "card_name": .null], "close": false],
            ["peer": ["id": "p3abcdef", "username": "", "card_name": .null], "close": false],
        ]
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        await session.poll()
        XCTAssertEqual(session.person("acct:p1")?.name, "river", "the E2E card name wins")
        XCTAssertEqual(session.person("acct:p1")?.closeFriend, true)
        XCTAssertEqual(session.person("acct:p2")?.name, "mika_42", "else the account username")
        XCTAssertEqual(session.person("acct:p3abcdef")?.name, "Someone p3ab", "else a neutral label")
        XCTAssertEqual(session.connections.count, 3)
        XCTAssertEqual(session.chats.first?.title, "mika_42")

        // mika renames herself: the end-to-end name replaces the shown name and the chat title.
        bridge.names = ["p2": "mika"]
        await session.poll()
        XCTAssertEqual(session.person("acct:p2")?.name, "mika")
        XCTAssertEqual(session.chats.first?.title, "mika")
    }

    /// A connection's private name (web real.ts `peerName`) wins over the card username and the
    /// account username, renames chats, and a cleared one falls back to the username.
    func testConnectionsAreShownByTheirPrivateName() async throws {
        let session = try await onlineGuest()
        bridge.connections = [
            ["peer": ["id": "p1", "username": "river_jo", "card_name": "river", "private_name": "Christopher"], "close": false],
            ["peer": ["id": "p2", "username": "mika_42", "card_name": .null, "private_name": .null], "close": false],
        ]
        bridge.names = ["p1": "river", "p2": "mika_42"]
        bridge.privateNames = ["p1": "Christopher"]
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p1", "username": "river_jo"]]]
        await session.poll()
        XCTAssertEqual(session.person("acct:p1")?.name, "Christopher")
        XCTAssertEqual(session.person("acct:p1")?.username, "river_jo", "the username stays the handle")
        XCTAssertEqual(session.person("acct:p2")?.name, "mika_42")
        XCTAssertEqual(session.chats.first?.title, "Christopher")

        // Renamed, then cleared: the card username comes back.
        bridge.privateNames = ["p1": "Chris"]
        bridge.connections[0] = ["peer": ["id": "p1", "username": "river_jo", "card_name": "river", "private_name": "Chris"], "close": false]
        await session.poll()
        XCTAssertEqual(session.person("acct:p1")?.name, "Chris")
        XCTAssertEqual(session.chats.first?.title, "Chris")
        bridge.privateNames = [:]
        bridge.connections[0] = ["peer": ["id": "p1", "username": "river_jo", "card_name": "river", "private_name": .null], "close": false]
        await session.poll()
        XCTAssertEqual(session.person("acct:p1")?.name, "river")
    }

    func testOwnPrivateNameIsSetAndClearedThroughTheCore() async throws {
        let session = makeSession(profile: "ari")
        try await session.connectDevice(.share)
        await session.finishBackgroundWork()   // creating the identity syncs the profile name in the background first
        bridge.ownShared = ["phone": "+49 30 5550123"]
        let initial = try await session.privateName()
        XCTAssertEqual(initial, "")
        let stored = try await session.setPrivateName("  Christopher ")
        XCTAssertEqual(stored, "Christopher")
        XCTAssertEqual(session.ownPrivateName, "Christopher", "the own profile shows the new name at once")
        XCTAssertEqual(bridge.args(of: "profile_private_name_set"), ["name": "Christopher"])
        XCTAssertEqual(bridge.ownShared, ["phone": "+49 30 5550123", "name": "Christopher"], "the other shared fields stay")
        let reread = try await session.privateName()
        XCTAssertEqual(reread, "Christopher")
        let cleared = try await session.setPrivateName("")
        XCTAssertEqual(cleared, "")
        XCTAssertNil(session.ownPrivateName)
        XCTAssertEqual(bridge.ownShared, ["phone": "+49 30 5550123"])
    }

    /// Web real.ts `applyMutuals`: the core's peer-card matches become each person's mutual
    /// ids (app ids), people without matches get none, and a core without `mutuals` changes nothing.
    func testPeerCardMutualsMapToEachPersonsMutualIds() async throws {
        let session = try await onlineGuest()
        bridge.connections = [
            ["peer": ["id": "p1", "username": "river_jo", "card_name": .null], "close": true],
            ["peer": ["id": "p2", "username": "mika_42", "card_name": .null], "close": false],
            ["peer": ["id": "p3", "username": "noa", "card_name": .null], "close": false],
        ]
        await session.poll()
        XCTAssertNil(session.person("acct:p1")?.mutualIds, "no mutuals from an older core")

        bridge.mutuals = ["p1": ["p2", "p3"], "p2": ["p1"]]
        await session.poll()
        XCTAssertEqual(session.person("acct:p1")?.mutualIds, ["acct:p2", "acct:p3"])
        XCTAssertEqual(session.person("acct:p2")?.mutualIds, ["acct:p1"])
        XCTAssertEqual(session.person("acct:p3")?.mutualIds, [])

        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        let river = try XCTUnwrap(state.people.first { $0.id == "acct:p1" })
        XCTAssertEqual(river.mutualIds, ["acct:p2", "acct:p3"])
        XCTAssertEqual(MutualConnections.of(river, people: state.people, pairs: []).map(\.id), ["acct:p2", "acct:p3"])
        XCTAssertEqual(MutualConnections.of(state.people.first { $0.id == "acct:p3" }, people: state.people, pairs: []), [])
    }

    // MARK: Chats

    func testGuestAttachIsBlockedWithoutCallingTheCore() async throws {
        let session = try await onlineGuest()
        XCTAssertFalse(session.canAttachFiles)
        do {
            try await session.send("hi", in: "c1", file: ("notes.pdf", Data("x".utf8)))
            XCTFail("expected account_required")
        } catch {
            XCTAssertEqual(error as? CoreError, .accountRequired)
            XCTAssertEqual(CoreErrors.message(error), "Create an account to send files.")
        }
        XCTAssertFalse(bridge.ops().contains("chat_send"))
    }

    func testCancelledEnrollmentSendIsNeverRetried() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 0]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1"], ["id": "p2", "username": "mika_42"]]]
        try await session.refreshChats()
        let id = LiveSession.newMessageId()
        session.queueSend("Discard this", in: "c1", replyTo: nil, linkPreview: nil, id: id)
        XCTAssertEqual(session.chat("c1")?.messages.last?.upload?.phase, .sending)
        let cancelled = try await session.cancelSend(id, in: "c1")
        XCTAssertTrue(cancelled)
        XCTAssertEqual(bridge.args(of: "chat_cancel_send")?["message"], .string(id))
        try await session.retrySend(id)
        await session.sendQueued(in: "c1")
        XCTAssertFalse(bridge.ops().contains("chat_send"))
        XCTAssertFalse(session.chat("c1")?.messages.contains { $0.id == id } ?? true)
    }

    func testOfflineChatOpensFromDeviceAndFindsUnreadBeforeTheTailWithoutPollingTransport() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "example-phrase", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 140]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1"], ["id": "p2"]]]
        bridge.localMessages["c1"] = (1...140).map { seq in
            ["id": .string("m\(seq)"), "sequence": .number(Double(seq)), "sender_id": "p2", "text": "row",
             "created_at": "2026-11-27T10:00:00Z"]
        }
        bridge.receipts["c1"] = ["device_read_through": 20]
        try await session.refreshChats()
        await session.finishBackgroundWork()   // sign-in reads must not land in the counted calls below
        // The chat is opened for the first time in this run, from the device only.
        session.loadedChats = []
        session.locallyReadChats = []
        session.networkAvailable = { false }
        session.openChatId = "c1"
        let before = bridge.lock.withLock { bridge.calls.count }
        try await session.readChat("c1")
        let marker = try await session.historyPage("c1", unreadFromDevice: true, limit: 1)
        XCTAssertEqual(marker.first?.id, "m21")
        XCTAssertEqual(session.chat("c1")?.messages.last?.id, "m140")
        await session.poll()
        await session.poll()
        let calls = bridge.lock.withLock { Array(bridge.calls.dropFirst(before)) }
        XCTAssertFalse(calls.contains { $0.op == "group_maintain" || $0.op == "chat_messages" && $0.args["local"] != true }, "\(calls.map(\.op))")
        XCTAssertFalse(calls.contains { $0.op == "requests" || $0.op == "chat_mark_read" }, "\(calls.map(\.op))")
    }

    func testLongChatPagesKeepTheAnchorAndDoNotRequestAnArchive() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "example-phrase", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 240]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1"], ["id": "p2"]]]
        let rows: [JSONValue] = (1...240).map { seq in
            ["id": .string("m\(seq)"), "sequence": .number(Double(seq)), "sender_id": "p2", "text": "row",
             "created_at": "2026-11-27T10:00:00Z"]
        }
        bridge.localMessages["c1"] = rows
        bridge.messages["c1"] = rows
        try await session.refreshChats()
        session.openChatId = "c1"
        try await session.readChat("c1")
        XCTAssertEqual(session.chat("c1")?.messages.count, 40)
        XCTAssertEqual(session.chat("c1")?.messages.first?.id, "m201")
        let older = try await session.historyPage("c1", before: "m201")
        XCTAssertEqual(older.map(\.id), (161...200).map { "m\($0)" })
        let target = try await session.historyPage("c1", around: "m12")
        XCTAssertTrue(target.contains { $0.id == "m12" })
        let next = try await session.playbackPage("c1", after: "m12")
        XCTAssertEqual(next.first?.id, "m13")
        try await session.readChat("c1")
        XCTAssertTrue(session.chat("c1")?.messages.contains { $0.id == "m12" } == true)
        session.retainHistory(Set(older.map(\.id)), in: "c1")
        XCTAssertEqual(session.chat("c1")?.messages.count, 80)
        session.openChatId = nil
        XCTAssertEqual(session.chat("c1")?.messages.count, 40)
        let calls = bridge.lock.withLock { bridge.calls.filter { $0.op == "chat_messages" } }
        XCTAssertFalse(calls.contains { $0.args["archive"] == true })
    }

    func testAccountSendsTextAndFilesAndChatsMapIntoDemoState() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        XCTAssertEqual(session.phase, .signedIn)
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.messages["c1"] = [
            ["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "Hi", "created_at": "2026-11-27T10:00:00.000Z"],
            ["id": "m2", "sender": "ari", "sender_id": "me1", "text": "", "attachment": "plan.pdf", "created_at": "2026-11-27T10:01:00Z"],
        ]
        try await session.refreshChats()
        try await session.send("Here", in: "c1", file: ("plan.pdf", Data(repeating: 1, count: 10)))
        XCTAssertEqual(bridge.args(of: "chat_send")?["filename"], "plan.pdf")
        let reads = bridge.lock.withLock { bridge.calls.filter { $0.op == "chat_messages" && $0.args["id"] == "c1" }.map(\.args) }
        XCTAssertFalse(reads.isEmpty)
        XCTAssertTrue(reads.allSatisfy { $0["archive"] != true && $0["limit"].int == 40 }, "\(reads)")
        let messages = session.chat("c1")?.messages ?? []
        // The sent message is the server's copy now (read back under the same id).
        XCTAssertEqual(messages.map(\.authorId), ["acct:p2", "me", "me"])
        // Index safely: a failed refresh must fail this test, not abort the whole kit run.
        XCTAssertEqual(messages.dropFirst().first?.displayText, "File: plan.pdf")
        XCTAssertEqual(messages.last?.displayText, "Here\nFile: plan.pdf")
        XCTAssertNil(messages.last?.upload)
        XCTAssertEqual(messages.last?.id, bridge.args(of: "chat_send")?["message_id"].string)

        do {
            try await session.send("big", in: "c1", file: ("big.bin", Data(count: LiveSession.attachmentLimit + 1)))
            XCTFail("expected attachment_too_large")
        } catch {
            XCTAssertEqual(CoreErrors.message(error), "The attachment is larger than 4 MiB.")
        }

        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let fixturePeople = state.people.count
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state,
                         timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(state.conversations.map(\.id), ["c1"])
        XCTAssertEqual(state.conversations.first?.title, "mika_42")
        XCTAssertEqual(state.conversations.first?.messages.first?.time, "10:00")
        XCTAssertEqual(state.people.count, fixturePeople + 1)
        XCTAssertEqual(state.people.last?.handle, "mika_42")
        let persisted = LiveMirror.persistable(state)
        XCTAssertTrue(persisted.conversations.isEmpty)
        XCTAssertFalse(persisted.people.contains { $0.id.hasPrefix("acct:") })
    }

    func testCreateChatReusesTheOneToOneChat() async throws {
        let session = try await onlineGuest()
        bridge.chatList = [["id": "c1", "sequence": 0]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1"], ["id": "p2", "username": "mika_42"]]]
        try await session.refreshChats()
        let id = try await session.createChat(with: "acct:p2")
        XCTAssertEqual(id, "c1")
        XCTAssertFalse(bridge.ops().contains("chat_create"))
    }

    // MARK: Connection codes and scanning

    func testConnectionCodeAndScan() async throws {
        let session = makeSession(profile: "ari")
        let code = try await session.connectionCode()
        XCTAssertEqual(code.refreshInMs, 25000)
        let ops = bridge.ops()
        let start = try XCTUnwrap(ops.firstIndex(of: "guest_start"))
        let connect = try XCTUnwrap(ops.firstIndex(of: "guest_connect"), "a code needs a registered device")
        XCTAssertLessThan(start, connect)
        XCTAssertLessThan(connect, try XCTUnwrap(ops.firstIndex(of: "connection_code")))
        XCTAssertNotNil(ConnectionQR.parse(ConnectionQR.text(token: code.token, username: "ari")))
        let result = try await session.scan(code.token)
        XCTAssertEqual(result, LiveScanResult(personId: "acct:p9", name: "noa", pending: true))
    }

    func testConnectionCodeCarriesTheProfileKeyIntoTheQRText() async throws {
        let session = makeSession(profile: "ari")
        let code = try await session.connectionCode()
        XCTAssertEqual(code.profileKey, String(repeating: "K", count: 43))
        let parsed = try XCTUnwrap(ConnectionQR.parse(ConnectionQR.text(token: code.token, username: "ari", key: code.profileKey)))
        XCTAssertEqual(parsed.key, code.profileKey)
        XCTAssertEqual(parsed.username, "ari")
    }

    func testRescanRefreshesMethodsOnTheExistingContactThroughTheCore() async throws {
        let session = try await onlineGuest()
        bridge.contactStore["saved"] = ["id": "saved", "name": "My nickname for Noa", "notes": "Private",
            "accounts": [["platform": "text", "kind": "socialhub-profile", "raw": "acct:p9", "via": "typed"]]]
        bridge.privateProfile["shared"] = ["name": "Noa",
            "accounts": [["platform": "signal", "kind": "username", "raw": "noa.42", "label": "noa.42"]]]
        let code = ConnectionQR.Code(token: "test", username: "noa", key: "key")
        let scan = try await session.previewConnection(code)
        let saved = try await session.saveScannedContact(scan)
        XCTAssertEqual(saved.name, "My nickname for Noa")
        let refresh = bridge.args(of: "contact_refresh_shared")
        XCTAssertEqual(refresh?["id"].string, "saved")
        XCTAssertTrue(refresh?["accounts"].array?.contains { $0["raw"].string == "noa.42" && $0["via"].string == "shared" } == true)
        XCTAssertFalse(bridge.ops().contains("contact_save"))
    }

    func testPrivateProfileFetchPrefillsTheDraftAndLinksTheOwner() async throws {
        let session = makeSession(profile: "ari")
        let token = "v1.abc.1.\(String(repeating: "a", count: 64)).\(String(repeating: "B", count: 43))"
        let key = String(repeating: "K", count: 43)
        let prefill = try await session.privateProfile(ConnectionQR.Code(token: token, username: "noa", key: key))
        XCTAssertEqual(bridge.args(of: "private_profile_fetch"), ["token": .string(token), "key": .string(key)])
        XCTAssertLessThan(try XCTUnwrap(bridge.ops().firstIndex(of: "guest_connect")),
                          try XCTUnwrap(bridge.ops().firstIndex(of: "private_profile_fetch")), "a fetch needs a registered device")
        XCTAssertEqual(prefill.personId, "acct:p9")
        XCTAssertEqual(prefill.name, "Noa")
        XCTAssertEqual(prefill.draft.homeCities, ["Berlin"])
        let link = try XCTUnwrap(prefill.draft.accounts.first)
        XCTAssertEqual(link.kind, "socialhub-profile")
        XCTAssertEqual(link.raw, "acct:p9")
        XCTAssertFalse(bridge.ops().contains("connection_scan"), "nothing is requested before Save")

        // Without a key nothing is fetched.
        do {
            _ = try await session.privateProfile(ConnectionQR.Code(token: token, username: "noa"))
            XCTFail("a code without k has no profile to fetch")
        } catch {
            XCTAssertEqual(CoreErrors.code(error), "invalid_profile_key")
        }
    }

    func testOwnSharedProfileIsReadAndStoredThroughTheCore() async throws {
        let session = makeSession(profile: "ari")
        let empty = try await session.sharedProfile()
        XCTAssertEqual(empty, [:])
        let edited = try XCTUnwrap(PrivateMessengers.with(PrivateProfile.ownDraft(empty), .signal, "ari.01").draft)
        let stored = try await session.setSharedProfile(PrivateProfile.sharedObject(empty, with: edited))
        XCTAssertEqual(bridge.args(of: "profile_shared_set")?["shared"]["accounts"][0]["platform"], "signal")
        XCTAssertEqual(stored["phone"], .null)
        let reread = try await session.sharedProfile()
        XCTAssertEqual(PrivateProfile.ownEntries(reread).map(\.field), [.signal])
    }

    // MARK: Errors and QR text

    func testFriendlyErrors() async {
        XCTAssertEqual(CoreError("429: message_rate_limited").code, "message_rate_limited")
        // No place for another guest: its own sentence, not the two older codes inside it.
        let full = CoreError("403: guest_signup_full_registration_rate_limited")
        let noRoom = "There's no room for new guests right now. You can still sign up. What you've entered stays here."
        XCTAssertEqual(CoreErrors.message(full), noRoom)
        XCTAssertEqual(CoreErrors.accountMessage(full), noRoom)
        XCTAssertEqual(CoreErrors.scanMessage(full), noRoom)
        XCTAssertEqual(CoreErrors.message(CoreError("429: message_rate_limited")), "You’re sending messages very fast. Try again in a moment.")
        XCTAssertEqual(CoreErrors.message(CoreError("429: qr_rate_limited")), "Your QR code refreshed very often. Wait a moment, then try again.")
        XCTAssertEqual(CoreErrors.message(CoreError("429: rate_limited")), "That was a lot at once. Try again in a moment.")
        XCTAssertEqual(CoreErrors.message(CoreError("409: already_connected")), "You’re already connected.")
        XCTAssertEqual(CoreErrors.message(CoreError("transport_failed: dns")), "The server can’t be reached. Check your connection.")
        XCTAssertEqual(CoreErrors.message(CoreError("500: boom")), CoreErrors.fallback)
        XCTAssertEqual(CoreErrors.scanMessage(CoreError("404: unavailable")), "That QR code expired. Ask them to show it again and scan once more.")
        XCTAssertEqual(CoreErrors.scanMessage(CoreError("410: expired")), "That QR code expired. Ask them to show it again and scan once more.")
        XCTAssertEqual(CoreErrors.scanMessage(CoreError("409: connection_code_used")), "That QR code was already used. Ask them to show a fresh one.")
        XCTAssertEqual(CoreErrors.scanMessage(CoreError("500: x")), "Couldn’t connect from that QR code. Ask them to show a fresh one.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("400: invalid_verification")), "That code isn’t right or has expired. Check the email and try again.")
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("weird_code")), "weird_code")
        // Open beta (web AccountGate.tsx): the signup cap is reached.
        XCTAssertEqual(CoreErrors.accountMessage(CoreError("403: signup_full")),
                       "The beta is full for now. Thank you for your interest! Please try again later.")
    }

    func testConnectionQRTextRoundTrip() async {
        let token = "v1.k3_-x.1796000000.\(String(repeating: "0f", count: 32)).\(String(repeating: "A", count: 42))_"
        let text = ConnectionQR.text(token: token, username: "river_jo")
        XCTAssertEqual(text, "\(token)#u=river_jo")
        XCTAssertEqual(ConnectionQR.parse(text)?.token, token)
        XCTAssertEqual(ConnectionQR.parse(text)?.username, "river_jo")
        XCTAssertEqual(ConnectionQR.parse("  \(token)\n")?.username, "")
        XCTAssertEqual(ConnectionQR.text(token: token, username: ""), token)
        let key = String(repeating: "A", count: 43)
        let link = ConnectionQR.url(token: token, username: "river_jo", key: key)
        XCTAssertEqual(link, "\(ShareLinks.liveOrigin)/connect#c=\(token)&u=river_jo&k=\(key)")
        XCTAssertEqual(ConnectionQR.parse(link), ConnectionQR.Code(token: token, username: "river_jo", key: key))
        XCTAssertNil(ConnectionQR.parse(ConnectionQR.url(token: token, username: "river_jo", origin: "https://example.org")))

        XCTAssertEqual(ConnectionQR.parse("\(token)#u=Bad")?.username, "", "an invalid name is dropped, the token kept")
        XCTAssertEqual(ConnectionQR.parse("\(token)#u=ok_name#more")?.username, "ok_name")
        XCTAssertNil(ConnectionQR.parse("https://example.org/profile/marco"))
        XCTAssertNil(ConnectionQR.parse("v1.x.1.\(String(repeating: "G", count: 64)).\(String(repeating: "A", count: 43))"))
    }

    // MARK: Accounts

    func testSignupChecksTheUsernameOffersSuggestionsAndUpgradesTheGuest() async throws {
        let session = try await onlineGuest()
        bridge.usernameCheck = ["valid": true, "available": false, "suggestions": ["ari_2", "ari_3", "ari42"]]
        let taken = try await session.checkUsername("ari")
        XCTAssertEqual(taken, UsernameCheck(valid: true, available: false, suggestions: ["ari_2", "ari_3", "ari42"]))
        bridge.usernameCheck = ["valid": true, "available": true, "suggestions": []]
        let free = try await session.checkUsername("ari_2")
        XCTAssertTrue(free.available)
        let verification = try await session.requestEmailCode("ari@example.org")
        XCTAssertEqual(verification, "ver1")
        try await session.signUp(email: "ari@example.org", username: "ari_2", password: "a long password!", verificationId: verification, code: " 123456 ")
        let ops = bridge.ops()
        XCTAssertLessThan(ops.firstIndex(of: "signup_prepare")!, ops.firstIndex(of: "signup")!, "a guest prepares the upgrade first")
        XCTAssertEqual(bridge.args(of: "signup")?["code"], "123456")
        XCTAssertEqual(bridge.args(of: "signup")?["contact_discovery"], false)
        XCTAssertEqual(session.phase, .signedIn)
        XCTAssertTrue(session.canAttachFiles)
        XCTAssertEqual(session.username, "ari_2")
        XCTAssertEqual(LocalProfileStore(defaults: defaults).username, "ari_2")
        XCTAssertEqual(keys.load(), "master-2", "the new account key replaces the guest key")
    }
}

extension LiveSessionTests {
    func testContactDiscoveryUsesTheAccountPreferenceInTheSharedCore() async throws {
        let session = makeSession(profile: "ari")
        try await session.signUp(email: "ari@example.org", username: "ari_2",
                                 password: "a long password!", verificationId: "ver1",
                                 code: "123456", contactDiscovery: true)
        XCTAssertEqual(bridge.args(of: "signup")?["contact_discovery"], true)
        bridge.stubs["contact_discovery_settings"] = ["enabled": false]
        let enabled = try await session.contactDiscoveryPreference()
        XCTAssertFalse(enabled)
        bridge.stubs["contact_discovery_set"] = ["enabled": true]
        try await session.setContactDiscovery(true)
        XCTAssertEqual(bridge.args(of: "contact_discovery_set"), ["enabled": true])
    }
}

// MARK: Group chats (docs/specs/group-chats.md; web real.ts realGroups)

extension LiveSessionTests {
    func testAccountCreatesAGroupThroughTheCoreWithAccountIdsAndAPhoto() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        XCTAssertTrue(session.canCreateGroups)
        let photo = PreparedProfilePhoto(thumb: Data([1, 2]), large: Data([3, 4, 5]), width: 1280, height: 960)
        // Without the app's on-device check a group photo is never sent.
        do {
            _ = try await session.createGroup(name: "Supper club", personIds: ["acct:p2"], photo: photo)
            XCTFail("a group photo needs the on-device check")
        } catch {
            XCTAssertTrue(CoreErrors.code(error).contains("image_check_unavailable"))
        }
        XCTAssertFalse(bridge.ops().contains("group_create"))
        final class Checked: @unchecked Sendable { var photos: [PreparedProfilePhoto] = [] }
        let checked = Checked()
        session.groupPhotoEvidence = { photo in
            checked.photos.append(photo)
            return ["challenge_id": "c", "key_id": "k", "assertion": "a"]
        }
        let id = try await session.createGroup(name: "Supper club", personIds: ["acct:p2", "acct:p3"], photo: photo)
        XCTAssertEqual(checked.photos, [photo])
        let args = try XCTUnwrap(bridge.args(of: "group_create"))
        XCTAssertEqual(args["members"], ["p2", "p3"], "the core gets account ids, not app ids")
        XCTAssertEqual(args["thumb"], .string(Data([1, 2]).base64EncodedString()))
        XCTAssertEqual(args["evidence"]["assertion"], "a")
        let chat = try XCTUnwrap(session.chat(id))
        XCTAssertEqual(chat.title, "Supper club")
        XCTAssertEqual(chat.group?.admins, ["me"])
        XCTAssertEqual(chat.group?.creatorId, "me")
        XCTAssertEqual(chat.group?.photo, Data("group-\(id)-thumb".utf8), "the thumb comes through sh_core_group_photo")
        XCTAssertEqual(chat.messages.first?.system?.type, .created)

        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        let mirrored = try XCTUnwrap(state.conversations.first { $0.id == id })
        XCTAssertTrue(GroupChats.isGroup(mirrored))
        XCTAssertTrue(ChatFilter.matches(mirrored, who: .groups) { _ in nil })
        XCTAssertEqual(ChatList.preview(mirrored), "You created the group \u{201C}Supper club\u{201D}")
        XCTAssertTrue(ChatList.accessibilityLabel(mirrored).hasPrefix("Open conversation with Supper club, group"))
    }

    func testAGuestStartsASmallGroupWhereThePlanAllowsIt() async throws {
        let session = try await onlineGuest()
        XCTAssertFalse(session.canStartGroups)
        session.planLimits = PlanLimits(["free": true, "group_members": 5, "plus": ["group_members": 50]])
        XCTAssertEqual(session.planLimits, PlanLimits(free: true, groupMembers: 5, plusGroupMembers: 50))
        XCTAssertTrue(session.canStartGroups)
        XCTAssertFalse(session.canCreateGroups, "communities stay closed to guests")
        _ = try await session.createGroup(name: "Supper club", personIds: ["acct:p2"])
        XCTAssertEqual(bridge.args(of: "group_create")?["members"], ["p2"])
        let group = GroupMeta(name: "Supper club", admins: ["me"], creatorId: "me", capacity: 5)
        XCTAssertEqual(GroupChats.max(group), 5)
        XCTAssertEqual(GroupChats.fullText(5, max: 5), "Group is full (5/5)")
        XCTAssertEqual(GroupChats.max(nil), GroupChats.memberMax)
    }

    func testGuestsCannotCreateGroupsButJoinThem() async throws {
        let session = try await onlineGuest()
        XCTAssertFalse(session.canCreateGroups)
        do {
            _ = try await session.createGroup(name: "Guests", personIds: ["acct:p2"])
            XCTFail("expected account_required")
        } catch {
            XCTAssertTrue(CoreErrors.code(error).contains("account_required"))
        }
        XCTAssertFalse(bridge.ops().contains("group_create"))
        bridge.chatList = [["id": "g9", "sequence": 2]]
        bridge.chatInfo["g9"] = ["kind": "group", "name": "Neighbours", "members": [["id": "me1"], ["id": "p2", "username": "mika_42"]],
                                 "admins": ["p2"], "owner_id": "p2", "live_state": "ready"]
        try await session.refreshChats()
        XCTAssertEqual(session.chat("g9")?.title, "Neighbours")
        XCTAssertEqual(session.chat("g9")?.group?.admins, ["acct:p2"])
    }

    func testLeavingDropsTheGroupWithoutTheRemovedNotice() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let id = try await session.createGroup(name: "Climbing", personIds: ["acct:p2"])
        try await session.leaveGroup(id)
        XCTAssertNil(session.chat(id))
        try await session.refreshChats()
        XCTAssertNil(session.notice)
        XCTAssertEqual(bridge.args(of: "group_leave")?["id"], .string(id))
    }

    func testRemovedFromAGroupSaysSoOnce() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "g7", "sequence": 1]]
        bridge.chatInfo["g7"] = ["kind": "group", "name": "Book club", "members": [["id": "me1"], ["id": "p2"]], "admins": ["p2"], "owner_id": "p2"]
        try await session.refreshChats()
        bridge.chatList = []
        try await session.refreshChats()
        XCTAssertEqual(session.notice, "You\u{2019}re no longer in \u{201C}Book club\u{201D}.")
    }

    func testReadingAGroupYouWereRemovedFromDropsItInsteadOfFailing() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "g8", "sequence": 1]]
        bridge.chatInfo["g8"] = ["kind": "group", "name": "Choir", "members": [["id": "me1"], ["id": "p2"]], "admins": ["p2"], "owner_id": "p2"]
        try await session.refreshChats()
        bridge.chatList = []
        bridge.failing["chat_messages"] = "404: not_found"
        try await session.readChat("g8")
        XCTAssertNil(session.chat("g8"))
        XCTAssertEqual(session.notice, "You\u{2019}re no longer in \u{201C}Choir\u{201D}.")
    }
}

// MARK: Chat photos and videos (docs/specs/chat-media.md; web real.ts sendMedia/media)

extension LiveSessionTests {
    func testSendMediaUploadsEverySizeInTheChatScopeThenSendsOneMessage() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let files = PostDraftStore.temporary().files
        let photo = try PostComposerTests.prepared(files, kind: .image)
        let video = try PostComposerTests.prepared(files, kind: .video)
        var progress: [(Int, Int)] = []
        let id = try await session.sendMedia("c1", text: "Harbour walk", items: [(photo, "data:image/jpeg;base64,AA==", "harbour.jpg"),
                                                                              (video, nil, "clip.mp4")],
                                             files: files) { progress.append(($0, $1)) }
        XCTAssertEqual(id, "sent-media-1")
        let ops = bridge.ops()
        XCTAssertEqual(ops.filter { $0 == "media_begin" }.count, 2)
        XCTAssertFalse(ops.contains("media_keyframe"), "chat media needs no keyframes (only a public post's check does)")
        XCTAssertTrue(ops.contains("media_poster"))
        for call in bridge.calls where call.op == "media_begin" { XCTAssertEqual(call.args["chat"], "c1") }
        let sent = try XCTUnwrap(bridge.args(of: "chat_send_media"))
        XCTAssertEqual(sent["text"], "Harbour walk")
        let media = try XCTUnwrap(sent["media"].array)
        XCTAssertEqual(media.map { $0["kind"].string }, ["image", "video"])
        XCTAssertEqual(media[0]["width"].int, 1280)
        XCTAssertEqual(media[1]["duration"].double, 12)
        XCTAssertEqual(media[0]["filename"], "harbour.jpg")
        XCTAssertFalse(progress.isEmpty)
    }

    func testGuestsCannotSendMediaAndReceivedMediaIsDecryptedThroughTheCore() async throws {
        let guest = try await onlineGuest()
        do {
            _ = try await guest.sendMedia("c1", text: "", items: [], files: PostDraftStore.temporary().files) { _, _ in }
            XCTFail("expected account_required")
        } catch {
            XCTAssertTrue(CoreErrors.code(error).contains("account_required"))
        }
        XCTAssertFalse(bridge.ops().contains("media_begin"))
        let bytes = try await guest.chatMedia("c1", message: "m1", index: 2, part: .thumb)
        XCTAssertEqual(bytes, Data("c1-m1-2-thumb".utf8))
        bridge.failing["chat_media"] = "410: expired"
        do {
            _ = try await guest.chatMedia("c1", message: "m1", index: 0, part: .full)
            XCTFail("expected expired")
        } catch {
            XCTAssertTrue(ChatMediaLogic.isExpired(error))
        }
    }

    func testReceivedMediaDescriptorsReachTheBubbleWithoutKeys() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "", "created_at": "2026-11-29T10:00:00Z",
                                  "media": [["kind": "image", "width": 1600, "height": 1200, "blur": "data:image/jpeg;base64,AA==", "filename": "a.jpg", "mime": "image/jpeg"],
                                            ["kind": "video", "width": 1920, "height": 1080, "duration": .number(12.5)]]]]
        try await session.refreshChats()
        try await session.readChat("c1")
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        let message = try XCTUnwrap(state.conversations.first?.messages.first)
        XCTAssertEqual(message.media?.count, 2)
        XCTAssertEqual(message.media?[1].duration, 12.5)
        XCTAssertEqual(ChatList.preview(state.conversations[0]), "📷 🎥 A photo and a video", "icons per kind, like the web list")
    }
}

extension LiveSessionTests {
    func testCreateChatDoesNotReuseAGroupWithJustThatPerson() async throws {
        let session = try await onlineGuest()
        bridge.chatList = [["id": "g1", "sequence": 1]]
        bridge.chatInfo["g1"] = ["kind": "group", "name": "Just us two", "members": [["id": "me1"], ["id": "p2", "username": "mika_42"]],
                                 "admins": ["me1"], "owner_id": "me1"]
        try await session.refreshChats()
        let id = try await session.createChat(with: "acct:p2")
        XCTAssertNotEqual(id, "g1")
        XCTAssertTrue(bridge.ops().contains("chat_create"))
        XCTAssertEqual(session.chat("g1")?.title, "Just us two", "a rename of the person leaves the group's name alone")
    }
}
