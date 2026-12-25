// Content notifications (docs/specs/push-notifications.md "Content notifications"): the texts for
// opened and unopened previews, the shared HPKE vectors, the switches and the ops' arguments.
// Web counterparts: frontend/static/notification-seal.js (format), frontend/tests/unit/notification-seal.spec.ts,
// frontend/tests/unit/notification-seal.vectors.json
import XCTest
@testable import SocialHubKit

@MainActor
final class ContentNotificationsTests: XCTestCase {
    func testOpenedTexts() async {
        let anna = NotificationPreview(from: "Anna", text: "See you at 7?")
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "message", chat: "c1"), anna),
                       NotificationText(title: "Anna", body: "See you at 7?"))
        let group = NotificationPreview(from: "Anna", group: "Climbing crew", text: "See you at 7?")
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "message", chat: "c1", group: true), group),
                       NotificationText(title: "Climbing crew", body: "Anna: See you at 7?"))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "like", post: "p1"), NotificationPreview(from: "Anna")),
                       NotificationText(title: "Anna liked your post", body: ""))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "like", post: "p1", count: 4), NotificationPreview(from: "Anna")),
                       NotificationText(title: "Anna and 3 others liked your post", body: ""))
        XCTAssertEqual(NotificationTexts.likes(from: "Anna", count: 2), "Anna and 1 other liked your post")
        // The post's excerpt names which post (web: the same body).
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "like", post: "p1"), NotificationPreview(from: "Anna", post: "Sunset at the lake")),
                       NotificationText(title: "Anna liked your post", body: "“Sunset at the lake”"))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "comment", post: "p1"), NotificationPreview(from: "Chris", text: "Nice!", post: "Sunset at the lake")),
                       NotificationText(title: "Chris commented on your post", body: "Nice!\nOn “Sunset at the lake”"))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "comment", post: "p1"), NotificationPreview(from: "Anna", text: "Lovely!")),
                       NotificationText(title: "Anna commented on your post", body: "Lovely!"))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "missed_call", chat: "c1", media: "video"), NotificationPreview(from: "Anna")),
                       NotificationText(title: "Missed video call from Anna", body: "Tap to open the chat."))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "missed_call", chat: "c1", media: "voice"), NotificationPreview(from: "Anna")),
                       NotificationText(title: "Missed voice call from Anna", body: "Tap to open the chat."))
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "call", chat: "c1", media: "voice"), NotificationPreview(from: "Anna")),
                       NotificationText(title: "Anna is calling", body: "End-to-end encrypted voice call. Open SocialHub to answer."))
        // A group message whose preview has no group name (web: "Group").
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(kind: "message", chat: "c1", group: true), anna),
                       NotificationText(title: "Group", body: "Anna: See you at 7?"))
        XCTAssertNil(NotificationTexts.opened(NotificationPayload(kind: "connection_request"), anna))
    }

    func testGenericTextsWhenThePreviewDoesNotOpen() async {
        let fail: (String) -> Data? = { _ in nil }
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "message", sealed: "x"), open: fail), NotificationText(title: "New message", body: ""))
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "message", group: true), open: fail),
                       NotificationText(title: "New message in a group", body: ""))
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "call"), open: fail), NotificationText(title: "Incoming call", body: ""))
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "missed_call"), open: fail), NotificationText(title: "Missed call", body: ""))
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "like"), open: fail), NotificationText(title: "Someone liked your post", body: ""))
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "comment"), open: fail), NotificationText(title: "New comment on your post", body: ""))
        XCTAssertNil(NotificationTexts.resolve(NotificationPayload(kind: "test"), open: fail))
        // A preview of another version, or without a sender, is not shown.
        let wrong: (String) -> Data? = { _ in Data(#"{"v":2,"from":"Anna"}"#.utf8) }
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "message", sealed: "x"), open: wrong), NotificationText(title: "New message", body: ""))
        let right: (String) -> Data? = { _ in Data(#"{"v":1,"from":"Anna","group":null,"text":"Hi","post":null}"#.utf8) }
        XCTAssertEqual(NotificationTexts.resolve(NotificationPayload(kind: "message", sealed: "x"), open: right), NotificationText(title: "Anna", body: "Hi"))
    }

    func testCommunicationPresentationRequiresAnOpenedMessageAndOpaqueIDs() async throws {
        let sender = UUID()
        let chat = UUID()
        let preview = NotificationPreview(from: "  Anna Müller ", text: "Hello")
        var push = NotificationPayload(userInfo: ["kind": "message", "chat": chat.uuidString.lowercased(),
                                                  "person": sender.uuidString.lowercased()])
        let message = try XCTUnwrap(CommunicationMessage(payload: push, preview: preview))
        XCTAssertEqual(message.sender, sender)
        XCTAssertEqual(message.conversation, chat)
        XCTAssertEqual(message.name, "Anna Müller")
        XCTAssertEqual(message.initials, "AM")
        XCTAssertNil(message.groupName)
        XCTAssertNil(CommunicationMessage(payload: push, preview: nil))

        push.group = true
        let group = NotificationPreview(from: "Anna", group: "Climbing crew")
        XCTAssertEqual(CommunicationMessage(payload: push, preview: group)?.groupName, "Climbing crew")
        XCTAssertEqual(CommunicationMessage(payload: push, preview: preview)?.groupName,
                       L10n.Notifications.groupFallback)

        push.person = nil
        XCTAssertNil(CommunicationMessage(payload: push, preview: preview))
        push.person = "../avatar"
        XCTAssertNil(CommunicationMessage(payload: push, preview: preview))
        push.person = sender.uuidString
        push.kind = "like"
        XCTAssertNil(CommunicationMessage(payload: push, preview: preview))
    }

    func testMessageNotificationDestinationParsesAppleAndNestedPayloads() {
        let chat = "abcdef01-0000-4000-8000-000000000001"
        let message = "abcdef02-0000-4000-8000-000000000001"
        let apple = NotificationPayload(userInfo: ["kind": "message", "chat": chat.uppercased(), "message_id": message])
        XCTAssertEqual(NotificationChatDestination(payload: apple)?.chat, chat.uppercased())
        XCTAssertEqual(NotificationChatDestination(payload: apple)?.messageId, message)
        XCTAssertEqual(NotificationTexts.thread(apple), chat.uppercased())
        let old = NotificationPayload(.object(["kind": "message", "message": .object(["chat": .string(chat), "group": true])]))
        XCTAssertEqual(NotificationChatDestination(payload: old)?.chat, chat)
        XCTAssertNil(NotificationChatDestination(payload: old)?.messageId)
        XCTAssertNil(NotificationChatDestination(payload: NotificationPayload(kind: "message", chat: "../chat")))
        XCTAssertNil(NotificationChatDestination(payload: NotificationPayload(kind: "comment", chat: chat, messageId: message)))
    }

    func testPayloadsAndThreads() async {
        let apns = NotificationPayload(userInfo: ["aps": ["alert": ["body": "New message"]], "kind": "message", "chat": "c1",
                                                  "group": true, "sealed": "abc"])
        XCTAssertEqual(apns, NotificationPayload(kind: "message", chat: "c1", group: true, sealed: "abc"))
        XCTAssertEqual(NotificationTexts.thread(apns), "c1")
        let like = NotificationPayload(.object(["kind": "like", "post": "p9", "count": 3, "sealed": "s"]))
        XCTAssertEqual(like.count, 3)
        XCTAssertEqual(NotificationTexts.thread(like), "post:p9")
        // The web payload's shape: the ids under the kind's name.
        let web = NotificationPayload(.object(["kind": "comment", "comment": .object(["post": "p2", "comment": "k1", "sealed": "z"])]))
        XCTAssertEqual(web.post, "p2")
        XCTAssertEqual(web.sealed, "z")
        // A VoIP call push: `m` and `s`.
        let voip = NotificationPayload(.object(["kind": "call", "c": "call1", "k": "c1", "m": "video", "s": "sealed"]))
        XCTAssertTrue(voip.video)
        XCTAssertEqual(voip.call, "call1")
        XCTAssertEqual(voip.chat, "c1")
        XCTAssertEqual(voip.sealed, "sealed")
        // The server seals the ids to the device ("r"); Apple sees only the call id.
        var sealedIds = NotificationPayload(.object(["kind": "call", "c": "call2", "r": "routing", "s": "sealed"]))
        XCTAssertEqual(sealedIds.routing, "routing")
        XCTAssertNil(sealedIds.chat)
        XCTAssertFalse(sealedIds.video)
        sealedIds.applyRouting(Data(#"{"v":1,"k":"c2","m":"video","g":1}"#.utf8))
        XCTAssertEqual(sealedIds.chat, "c2")
        XCTAssertTrue(sealedIds.video)
        XCTAssertTrue(sealedIds.group)
        var unopened = NotificationPayload(.object(["kind": "call", "c": "call3", "r": "routing"]))
        unopened.applyRouting(nil)
        unopened.applyRouting(Data(#"{"v":2,"k":"x"}"#.utf8))
        XCTAssertNil(unopened.chat)
        XCTAssertFalse(unopened.group)
    }

    /// Privacy stage a (docs/specs/privacy-architecture.md PA-10): with sealed push ids Apple sees
    /// only `kind`, the generic text and ciphertext; every id comes from the opened route.
    func testSealedIdsRouteMessagesCallsAndPostsOnDevice() async {
        var message = NotificationPayload(userInfo: ["aps": ["alert": ["title": "New message"]], "kind": "message",
                                                     "r": "route", "sealed": "preview"])
        XCTAssertNil(message.chat)
        XCTAssertNil(message.person)
        XCTAssertNil(NotificationTexts.thread(message))
        message.applyRouting(Data(#"{"v":2,"chat":"0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17","group":true,"person":"a1","message_id":"4f9a2b6d-1c3e-4a75-8d20-7e6b5c4d3a21","thread":"0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17"}"#.utf8))
        XCTAssertEqual(message.chat, "0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17")
        XCTAssertEqual(message.messageId, "4f9a2b6d-1c3e-4a75-8d20-7e6b5c4d3a21")
        XCTAssertEqual(message.person, "a1")
        XCTAssertTrue(message.group)
        XCTAssertEqual(NotificationTexts.thread(message), "0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17")
        XCTAssertEqual(NotificationChatDestination(payload: message)?.chat, "0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17")
        let info = message.routedUserInfo
        XCTAssertEqual(info["chat"] as? String, "0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17")
        XCTAssertEqual(info["message_id"] as? String, "4f9a2b6d-1c3e-4a75-8d20-7e6b5c4d3a21")
        XCTAssertEqual(NotificationPayload(userInfo: info).chat, "0b7c1f2e-6a51-4c1d-9b3e-5d2f8a907c17")
        // VoIP: even the call id is sealed (version 1 routing with `c`).
        var call = NotificationPayload(.object(["kind": "call", "r": "routing"]))
        XCTAssertNil(call.call)
        call.applyRouting(Data(#"{"v":1,"c":"call9","k":"c2","m":"voice","g":0}"#.utf8))
        XCTAssertEqual(call.call, "call9")
        XCTAssertEqual(call.chat, "c2")
        // Likes: post and count travel sealed too.
        var like = NotificationPayload(.object(["kind": "like", "r": "routing"]))
        like.applyRouting(Data(#"{"v":2,"post":"p4","count":5,"thread":"p4"}"#.utf8))
        XCTAssertEqual(like.count, 5)
        XCTAssertEqual(NotificationTexts.thread(like), "post:p4")
        // A route that doesn't open changes nothing: the generic text still shows.
        var unopened = NotificationPayload(.object(["kind": "message", "r": "routing"]))
        unopened.applyRouting(nil)
        XCTAssertNil(unopened.chat)
    }

    /// The shared vectors (made and opened by the Rust core, also opened by the web service worker).
    /// Skipped while the file isn't there yet, and on Linux (no CryptoKit).
    func testSharedVectors() async throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/notification-seal.vectors.json")
        guard let data = try? Data(contentsOf: url) else { throw XCTSkip("notification-seal.vectors.json is not in the repo yet") }
        let file = try JSONDecoder().decode(JSONValue.self, from: data)
        let cases = file["vectors"].array ?? file["cases"].array ?? file.array ?? []
        XCTAssertFalse(cases.isEmpty)
        #if canImport(CryptoKit)
        for c in cases {
            let name = c["name"].string ?? ""
            let keyText = c["recipient_private_key"].string ?? c["private_key"].string ?? c["sk"].string ?? ""
            guard let key = WebAuthnJSON.data(base64URL: keyText), let sealed = c["sealed"].string else {
                XCTFail("vector \(name) has no key or sealed text"); continue
            }
            if c["ok"].bool == false || c["fails"].bool == true {
                XCTAssertThrowsError(try NotificationSeal.open(sealed, privateKey: key), name)
                continue
            }
            let plain = try NotificationSeal.open(sealed, privateKey: key)
            let expected = c["plaintext"]
            if let text = expected.string {
                XCTAssertEqual(String(decoding: plain, as: UTF8.self), text, name)
            } else {
                XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: plain), expected, name)
            }
            if let publicText = c["recipient_public_key"].string ?? c["public_key"].string {
                XCTAssertEqual(NotificationSeal.publicKey(of: key).map(WebAuthnJSON.base64URL), publicText, name)
            }
        }
        #else
        throw XCTSkip("HPKE needs CryptoKit")
        #endif
    }

    #if canImport(CryptoKit)
    func testSealRoundTripAndWrongKey() async throws {
        let device = NotificationSeal.newKey()
        let plain = Data(#"{"v":1,"from":"Anna","group":null,"text":"See you at 7?","post":null}"#.utf8)
        let sealed = try NotificationSeal.seal(plain, publicKey: device.publicKey)
        XCTAssertEqual(try NotificationSeal.open(sealed, privateKey: device.privateKey), plain)
        XCTAssertThrowsError(try NotificationSeal.open(sealed, privateKey: NotificationSeal.newKey().privateKey))
        XCTAssertThrowsError(try NotificationSeal.open("short", privateKey: device.privateKey))
    }
    #endif

    func testSwitchesDefaultOnAndLabels() async {
        XCTAssertEqual(NotificationSwitches(.object([:])), NotificationSwitches())
        var switches = NotificationSwitches(["likes": false])
        XCTAssertFalse(switches.likes)
        switches[.likes] = true
        switches[.groups] = false
        XCTAssertEqual(switches.json, ["messages": true, "groups": false, "calls": true, "likes": true, "comments": true])
        XCTAssertEqual(NotificationSwitches.Key.allCases.map(\.label), ["New messages", "Group messages", "Calls", "Likes", "Comments"])
        XCTAssertTrue(NotificationSwitches.note(account: true).hasPrefix("On all your devices."))
        XCTAssertEqual(NotificationSwitches.note(account: false), "On this device. Muted chats never notify.")
    }

    func testOpsArguments() async throws {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "ContentNotificationsTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")

        try await session.registerNotificationKey("AAAA")
        XCTAssertEqual(bridge.args(of: "notification_key_register"), ["public_key": "AAAA"])

        bridge.notificationSwitches = ["messages": true, "groups": false, "calls": true, "likes": true, "comments": true]
        let loaded = try await session.notificationSwitches()
        XCTAssertFalse(loaded.groups)
        var next = loaded
        next.comments = false
        let saved = try await session.setNotificationSwitches(next)
        XCTAssertEqual(saved, next)
        XCTAssertEqual(bridge.args(of: "notification_settings_set"),
                       ["messages": true, "groups": false, "calls": true, "likes": true, "comments": false])

        try await session.setChatMute("c1", until: "always")
        XCTAssertEqual(bridge.args(of: "chat_mute"), ["id": "c1", "until": "always"])
        try await session.setChatMute("c1", until: nil)
        XCTAssertEqual(bridge.args(of: "chat_mute"), ["id": "c1", "until": .null])
    }

    /// The server's `muted_until` in the chat list reaches the row; an older server's list (no
    /// key) keeps this device's choice.
    func testMutedUntilFromTheChatList() async throws {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "ContentNotificationsMute-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatInfo["c1"] = ["kind": "direct", "members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.chatList = [["id": "c1", "sequence": 0, "muted_until": "always"]]
        try await session.refreshChats()
        XCTAssertEqual(session.chat("c1")?.mutedUntil, "always")
        XCTAssertEqual(session.chat("c1")?.mutedSynced, true)

        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.conversations = [Conversation(id: "c1", personIds: [], title: "", unread: 0, messages: [])]
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        XCTAssertEqual(state.conversations.first?.mutedUntil, "always")

        bridge.chatList = [["id": "c1", "sequence": 0, "muted_until": .null]]
        try await session.refreshChats()
        XCTAssertNil(session.chat("c1")?.mutedUntil)
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        XCTAssertNil(state.conversations.first?.mutedUntil)

        // An older server: no key, the row keeps what this device chose.
        var older = LiveChat(id: "c1", personIds: [], title: "", messages: [])
        older.mutedSynced = false
        state.conversations[0].mutedUntil = "2026-12-07T10:00:00.000Z"
        LiveMirror.apply(people: [], chats: [older], openChatId: nil, to: &state)
        XCTAssertEqual(state.conversations.first?.mutedUntil, "2026-12-07T10:00:00.000Z")
    }
}
