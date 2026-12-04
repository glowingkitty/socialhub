// Message requests (docs/specs/message-requests.md "Message requests"): the first-message check
// (mirrors the core's `checked_text`), request rows, the wording, the demo's requests, and the
// live ops (send, list, accept, decline/undo, block, discovery and public-profile settings,
// email setting) against the fake core.
// They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/unit/public-directory.spec.ts,
// frontend/tests/components/message-request-cards.spec.ts, frontend/tests/real/message-requests.spec.ts
import XCTest
@testable import SocialHubKit

final class MessageRequestsTests: XCTestCase {

    // MARK: Text check

    func testFirstMessageIsTrimmedOneTo500CharactersWithoutControlCharacters() {
        XCTAssertEqual(MessageRequestText.checked(" Hello\nthere "), .success("Hello\nthere"))
        XCTAssertEqual(MessageRequestText.checked("tab\there"), .success("tab\there"))
        XCTAssertEqual(MessageRequestText.checked("   \n "), .failure(.empty))
        XCTAssertEqual(MessageRequestText.checked(String(repeating: "a", count: 500)), .success(String(repeating: "a", count: 500)))
        XCTAssertEqual(MessageRequestText.checked(String(repeating: "a", count: 501)), .failure(.tooLong))
        XCTAssertEqual(MessageRequestText.checked(String(repeating: "é", count: 500)).map(\.count), .success(500), "characters, not bytes")
        XCTAssertEqual(MessageRequestText.checked("hi\u{0}"), .failure(.invalid))
        XCTAssertEqual(MessageRequestText.checked("hi\u{1B}there"), .failure(.invalid))
        XCTAssertTrue(MessageRequestText.isValid("Hi 👋"))
        XCTAssertFalse(MessageRequestText.isValid(""))
        XCTAssertEqual(MessageRequestText.counter("  Hi  "), "2/500")
        XCTAssertEqual(MessageRequestText.Problem.tooLong.rawValue, "message_request_too_long")
    }

    // MARK: Rows and settings

    func testRowsDecodeAsTheCoreReturnsThem() throws {
        let api = URL(string: "https://api.example.org/api")
        let json: JSONValue = [
            "incoming": [
                ["id": "r1", "state": "pending", "chat_id": .null, "created_at": "2026-12-04T09:00:00Z", "text": "Hi there",
                 "unreadable": false, "person": ["id": "a1", "username": "mika_42", "name": "Mika", "city": "Berlin", "photo_version": 3]],
                ["id": "r2", "state": "accepted", "chat_id": "c9", "created_at": "2026-12-03T09:00:00Z", "text": .null,
                 "unreadable": true, "person": ["id": "a2", "username": "jo", "name": .null, "city": .null, "photo_version": .null]],
                ["id": "broken"],
            ],
            "outgoing": [["id": "r3", "state": "pending", "person": ["id": "a5", "username": "lu"]]],
        ]
        let list = MessageRequestList(json, api: api)
        XCTAssertEqual(list.incoming.map(\.id), ["r1", "r2"], "rows without a person are skipped")
        let first = list.incoming[0]
        XCTAssertEqual(first.text, "Hi there")
        XCTAssertEqual(first.person.city, "Berlin")
        XCTAssertEqual(first.personId, "acct:a1")
        XCTAssertEqual(first.avatar, "https://api.example.org/api/people/a1/profile-image?size=thumb&v=3")
        XCTAssertTrue(first.isPending)
        let second = list.incoming[1]
        XCTAssertEqual(second.name, "jo", "no public name: the username")
        XCTAssertTrue(second.unreadable)
        XCTAssertEqual(second.chatId, "c9")
        XCTAssertEqual(list.pendingIncoming.map(\.id), ["r1"])
        XCTAssertTrue(list.sent(to: "public-preview:a5"))
        XCTAssertFalse(list.sent(to: "a1"))

        XCTAssertEqual(DiscoverySettings(["listed": false, "message_requests": false]), DiscoverySettings(listed: false, messageRequests: false))
        XCTAssertTrue(DiscoverySettings([:]).listed, "defaults: listed and open")
        XCTAssertTrue(DiscoverySettings(["listed": false]).hidden)
        let own = OwnPublicProfile(["name": "Ari", "city": "Berlin", "city_point": [.number(52.52), .number(13.4)], "username": "ari_b"])
        XCTAssertEqual(own.cityPoint, GeoPoint(latitude: 52.52, longitude: 13.4))
        XCTAssertNil(OwnPublicProfile(["name": .null, "city": "", "city_point": .null]).city)
        XCTAssertTrue(EmailSettings([:]).messageRequests)
        XCTAssertFalse(EmailSettings(["message_requests": false]).messageRequests)
    }

    // MARK: Wording

    func testWording() {
        XCTAssertEqual(MessageRequestCopy.title, "Wants to message you")
        XCTAssertNil(MessageRequestCopy.more(0))
        XCTAssertEqual(MessageRequestCopy.more(1), "1 more request")
        XCTAssertEqual(MessageRequestCopy.more(3), "3 more requests")
        XCTAssertEqual(MessageRequestCopy.declined("Mika"), "Declined Mika. You can undo this in Settings.")
        XCTAssertEqual(MessageRequestCopy.acceptLabel("Mika"), "Accept message request from Mika")
        XCTAssertEqual(MessageRequestCopy.declineLabel("Mika"), "Decline message request from Mika")
        XCTAssertEqual(MessageRequestCopy.restored("Mika"), "Mika is back in your requests in People.")
        XCTAssertEqual(MessageRequestCopy.guest, "Sign up to send message requests")
        XCTAssertEqual(MessageRequestCopy.sheetTitle("Mika"), "Message Mika")
        XCTAssertEqual(MessageRequestCopy.allowSetting, "Allow message requests from people you haven’t met")
        XCTAssertEqual(MessageRequestCopy.hideSetting, "Hide me from People discovery")
        XCTAssertEqual(MessageRequestCopy.declinedList, "Declined message requests")
        XCTAssertEqual(MessageRequestCopy.emailSetting, "New message requests")
        XCTAssertEqual(MessageRequestCopy.error("403: message_requests_off"), "They don’t take message requests right now.")
        XCTAssertEqual(MessageRequestCopy.error("429: message_requests_rate_limited"), "You sent many message requests today. Try again tomorrow.")
        XCTAssertEqual(MessageRequestCopy.error("something_else"), "Couldn’t send it. Try again.")
        XCTAssertEqual(MessageRequestCopy.accept, "Reply", "the web's accept caption")
        XCTAssertEqual(MessageRequestCopy.blockConfirm("Mika"),
                       "Mika can’t send you message requests or see you in People anymore. They aren’t told.")
        XCTAssertEqual(MessageRequestCopy.sentStatus("Mika"), "Request sent. Mika will see your message and choose whether to reply.")
        XCTAssertEqual(MessageRequestCopy.banner("Mika"), "Mika wants to message you")
        let request = MessageRequest(id: "r", text: "Hi", person: .init(id: "a1", username: "mika", name: "Mika", city: "Berlin"))
        XCTAssertEqual(MessageRequestCopy.detail(request), "Message request · Berlin")
        XCTAssertEqual(MessageRequestCopy.cardLabel(request.name), "Mika wants to message you.")
    }

    // MARK: Demo

    func testDemoRequestsPendingDeclinedAndText() throws {
        let people = try SocialHubKitTests.fixtures().people
        let pending = DemoMessageRequests.pending(people: people, dismissed: nil)
        XCTAssertEqual(pending.map(\.id), ["demo-message-request-jonas"])
        XCTAssertEqual(pending.map(\.personId), ["jonas"])
        XCTAssertEqual(pending[0].text, "Hi! Our Sunday canal loop passes your street. Want to join us this week?")
        XCTAssertFalse(pending[0].name.isEmpty)
        XCTAssertFalse(people.first { $0.id == "jonas" }?.connected ?? true, "a requester is someone you haven't met")
        XCTAssertEqual(DemoMessageRequests.declined(people: people, dismissed: ["jonas"]).map(\.personId), ["jonas"])
        XCTAssertTrue(DemoMessageRequests.pending(people: people, dismissed: ["jonas"]).isEmpty)
        XCTAssertTrue(DemoMessageRequests.pending(people: people, dismissed: [], accepted: ["jonas"]).isEmpty)
        XCTAssertEqual(DemoMessageRequests.personId(ofRequest: "demo-message-request-jonas"), "jonas")
        XCTAssertEqual(DemoMessageRequests.text(ofRequest: "demo-message-request-jonas"), pending[0].text)
        XCTAssertNil(DemoMessageRequests.text(ofRequest: "demo-message-request-nobody"))
        // Older saved states have no declined list.
        XCTAssertNil(DemoState(fixtures: try SocialHubKitTests.fixtures()).dismissedMessageRequests)
    }

    // MARK: Chat, report and banner

    /// The first message of a chat an accepted request opened carries `message_request` (the
    /// chat bubble shows "Message request" above it; web MessageBubble).
    func testChatMessageCarriesTheRequestFlag() {
        let flagged = ChatMessageDetails(wire: ["sequence": 1, "message_request": true], personId: { "acct:" + $0 })
        XCTAssertEqual(flagged.messageRequest, true)
        let plain = ChatMessageDetails(wire: ["sequence": 2, "message_request": false], personId: { "acct:" + $0 })
        XCTAssertNil(plain.messageRequest)
        XCTAssertEqual(MessageRequestCopy.chatLabel, "Message request")
    }

    func testReportKindAndBanner() {
        XCTAssertEqual(ReportKind.messageRequest.rawValue, "message_request")
        XCTAssertEqual(ReportCopy.title(.messageRequest), "Report message request")
        let request = MessageRequest(id: "r1", text: "Hi", person: .init(id: "a1", username: "mika", name: "Mika"))
        let banner = InAppBanner.messageRequest(request)
        XCTAssertEqual(banner.id, "message-request-r1")
        XCTAssertEqual(banner.title, "Mika wants to message you")
        XCTAssertEqual(banner.body, "Tap to read their first message in People")
        XCTAssertEqual(banner.target, .requests)
        XCTAssertEqual(MessageRequestCopy.push, "New message request")
    }
}

// MARK: Live ops

@MainActor
final class LiveMessageRequestsTests: XCTestCase {

    func signedIn() async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "MessageRequestsTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        return (session, bridge)
    }

    func incomingRow(_ id: String, from person: String) -> JSONValue {
        ["id": .string(id), "state": "pending", "chat_id": .null, "created_at": "2026-12-04T09:00:00Z", "text": "Hello!",
         "unreadable": false, "person": ["id": .string(person), "username": "mika_42", "name": "Mika", "city": "Berlin", "photo_version": .null]]
    }

    func testSendChecksTheTextAndSendsTheAccountId() async throws {
        let (session, bridge) = try await signedIn()
        let id = try await session.sendMessageRequest(to: "acct:a1", text: "  Hi Mika!  ")
        XCTAssertEqual(id, "mr-out-1")
        XCTAssertEqual(bridge.args(of: "message_request_send"), ["recipient_id": "a1", "text": "Hi Mika!"])
        let list = try await session.messageRequests()
        XCTAssertTrue(list.sent(to: "a1"))

        do {
            try await session.sendMessageRequest(to: "a1", text: "   ")
            XCTFail("empty text is refused")
        } catch let error as CoreError {
            XCTAssertEqual(error.code, "message_request_empty")
        }
        XCTAssertEqual(bridge.ops().filter { $0 == "message_request_send" }.count, 1, "nothing sent for an invalid text")

        bridge.discovery = ["listed": true, "message_requests": false]
        do {
            try await session.sendMessageRequest(to: "a2", text: "Hi")
            XCTFail("requests off")
        } catch let error as CoreError {
            XCTAssertEqual(error.code, "message_requests_off")
        }
    }

    func testAcceptDeclineRestoreAndTheDeclinedList() async throws {
        let (session, bridge) = try await signedIn()
        bridge.incomingMessageRequests = [incomingRow("r1", from: "a1"), incomingRow("r2", from: "a2")]
        var list = try await session.messageRequests()
        XCTAssertEqual(list.pendingIncoming.map(\.id), ["r1", "r2"])

        try await session.declineMessageRequest("r2")
        XCTAssertEqual(bridge.args(of: "message_request_decline"), ["id": "r2"])
        list = try await session.messageRequests()
        XCTAssertEqual(list.incoming.map(\.id), ["r1"])
        let declined = try await session.messageRequests(declined: true)
        XCTAssertEqual(bridge.args(of: "message_requests"), ["declined": true])
        XCTAssertEqual(declined.incoming.map(\.id), ["r2"])

        try await session.restoreMessageRequest("r2")
        XCTAssertEqual(bridge.args(of: "message_request_restore"), ["id": "r2"])
        list = try await session.messageRequests()
        XCTAssertEqual(list.incoming.map(\.id), ["r1", "r2"])

        let chat = try await session.acceptMessageRequest("r1")
        XCTAssertEqual(chat, "chat-r1")
        list = try await session.messageRequests()
        XCTAssertEqual(list.pendingIncoming.map(\.id), ["r2"])
        XCTAssertEqual(list.incoming.first?.chatId, "chat-r1")
    }

    func testBlockRemovesTheirRequestsAndUnblock() async throws {
        let (session, bridge) = try await signedIn()
        bridge.incomingMessageRequests = [incomingRow("r1", from: "a1")]
        try await session.blockAccount("acct:a1")
        XCTAssertEqual(bridge.args(of: "block"), ["id": "a1"])
        XCTAssertEqual(bridge.blocked, ["a1"])
        let list = try await session.messageRequests()
        XCTAssertTrue(list.incoming.isEmpty)
        try await session.unblockAccount("public-preview:a1")
        XCTAssertEqual(bridge.args(of: "unblock"), ["id": "a1"])
        XCTAssertTrue(bridge.blocked.isEmpty)
    }

    func testDiscoveryPublicProfileAndEmailSettings() async throws {
        let (session, bridge) = try await signedIn()
        var discovery = try await session.discoverySettings()
        XCTAssertEqual(discovery, DiscoverySettings(listed: true, messageRequests: true))
        discovery = try await session.setDiscoverySettings(listed: false)
        XCTAssertEqual(bridge.args(of: "discovery_settings_set"), ["listed": false], "only the setting changed")
        XCTAssertEqual(discovery, DiscoverySettings(listed: false, messageRequests: true))
        discovery = try await session.setDiscoverySettings(messageRequests: false)
        XCTAssertEqual(discovery, DiscoverySettings(listed: false, messageRequests: false))

        var own = try await session.publicProfile()
        XCTAssertEqual(own.username, "ari_b")
        XCTAssertNil(own.city)
        own = try await session.setPublicProfile(name: " Ari ", city: "Berlin", cityPoint: GeoPoint(latitude: 52.52, longitude: 13.405))
        XCTAssertEqual(bridge.args(of: "public_profile_set"), ["name": "Ari", "city": "Berlin", "city_point": [.number(52.52), .number(13.405)]])
        XCTAssertEqual(own.city, "Berlin")
        own = try await session.setPublicProfile(name: "", city: nil, cityPoint: nil)
        XCTAssertEqual(bridge.args(of: "public_profile_set"), ["name": .null, "city": .null, "city_point": .null], "empty clears")
        XCTAssertNil(own.name)

        let email = try await session.setEmailSettings(messageRequests: false)
        XCTAssertEqual(bridge.args(of: "email_settings_set"), ["message_requests": false])
        XCTAssertFalse(email.messageRequests)
        XCTAssertTrue(email.connectionRequests, "the other email setting stays")
    }
}
