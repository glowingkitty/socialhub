// Reply reminders and synced manual reminders (docs/specs/chat-reminders.md): which chats wait,
// when a reminder is due, the wording (names only, never text), the settings note, the
// Unanswered filter, and the live session's encrypted reminder sync with a fake core.
// Runs only on Marco's Mac (apple/README.md "Build and test on the Mac").
//
// Web counterparts: frontend/tests/unit/reply-reminders.spec.ts,
// frontend/tests/flows/reply-reminders.spec.ts, frontend/tests/real/reminders.spec.ts
import XCTest
@testable import SocialHubKit

final class ReplyRemindersTests: XCTestCase {
    func message(_ author: String, _ iso: String? = nil) -> Message {
        Message(id: UUID().uuidString, authorId: author, text: "secret plans", time: "10:00",
                sentAt: iso.flatMap(ChatActions.date))
    }
    func chat(_ id: String, _ messages: [Message] = [], reminder: String? = nil) -> Conversation {
        Conversation(id: id, personIds: [id], title: id.capitalized, unread: 0, messages: messages, reminder: reminder)
    }

    func testAChatWaitsWhenSomeoneElseWroteLastOrTheServerSaysSo() {
        XCTAssertFalse(ReplyReminders.isUnanswered(chat("empty")))
        XCTAssertFalse(ReplyReminders.isUnanswered(chat("lena", [message("lena"), message("me")])))
        XCTAssertTrue(ReplyReminders.isUnanswered(chat("lena", [message("me"), message("lena")])))
        var live = chat("acct", [message("lena")])
        live.serverWaiting = true
        XCTAssertFalse(ReplyReminders.isUnanswered(live))
        live.waitingSince = "2026-11-28T10:00:00.000Z"
        XCTAssertTrue(ReplyReminders.isUnanswered(live))
    }

    func testTheWaitStartsAtTheFirstMessageAfterYourLastOne() {
        let c = chat("lena", [message("lena", "2026-11-20T09:00:00Z"), message("me", "2026-11-21T09:00:00Z"),
                              message("lena", "2026-11-25T09:00:00Z"), message("lena", "2026-11-26T09:00:00Z")])
        XCTAssertEqual(ReplyReminders.waitingSince(c).flatMap(ChatActions.date), ChatActions.date("2026-11-25T09:00:00Z"))
        var stamped = chat("sofia", [message("sofia")])
        stamped.waitingStamp = "2026-11-27T12:00:00.000Z"
        XCTAssertEqual(ReplyReminders.waitingSince(stamped), "2026-11-27T12:00:00.000Z")
        XCTAssertNil(ReplyReminders.waitingSince(chat("sofia", [message("me")])))
    }

    func testDueAfterTheDelayOncePerWaitNeverWithAManualReminderNeverWhenOff() throws {
        let since = "2026-11-26T10:00:00Z"
        var waiting = chat("lena", [message("lena", since)])
        let withReminder = chat("ana", [message("ana", since)], reminder: "2026-12-01T09:00:00.000Z")
        let answered = chat("ben", [message("ben", since), message("me", "2026-11-26T11:00:00Z")])
        let at = { (iso: String) in ChatActions.date(iso)! }
        let delay = ReplyReminders.defaultDelayMinutes
        XCTAssertEqual(delay, 2880)
        XCTAssertEqual(ReplyReminders.due([waiting, withReminder, answered], now: at("2026-11-28T09:59:00Z"), delayMinutes: delay), [])
        XCTAssertEqual(ReplyReminders.due([waiting, withReminder, answered], now: at("2026-11-28T10:00:00Z"), delayMinutes: delay).map(\.id), ["lena"])
        XCTAssertEqual(ReplyReminders.due([waiting, withReminder, answered], now: at("2026-11-26T11:00:00Z"), delayMinutes: 60).map(\.id), ["lena"])
        XCTAssertEqual(ReplyReminders.due([waiting], now: at("2027-01-01T00:00:00Z"), delayMinutes: nil), [])
        waiting.replyRemindedFor = ReplyReminders.waitingSince(waiting)
        XCTAssertEqual(ReplyReminders.due([waiting], now: at("2026-12-28T10:00:00Z"), delayMinutes: delay), [])
        waiting.messages += [message("me", "2026-11-29T10:00:00Z"), message("lena", "2026-11-30T10:00:00Z")]
        XCTAssertEqual(ReplyReminders.due([waiting], now: at("2026-12-02T10:00:00Z"), delayMinutes: delay).map(\.id), ["lena"])
    }

    func testWordingNamesChatsNeverMessages() {
        XCTAssertEqual(ReplyReminders.text(["Christopher"]), "Chat with Christopher is waiting for your reply")
        XCTAssertEqual(ReplyReminders.text(["Christopher", "Anthony"]), "Christopher and Anthony are waiting for your reply")
        XCTAssertEqual(ReplyReminders.text(["Christopher", "Anthony", "Lena", "Sofia"]), "Christopher, Anthony and 2 more are waiting for your reply")
        XCTAssertEqual(ReplyReminders.text([""]), "A chat is waiting for your reply")
        XCTAssertEqual(ReplyReminders.manualTitle("Lena"), "Reminder: Lena")
        XCTAssertEqual(ReplyReminders.manualBody, "Time to follow up.")
    }

    func testSettingsNote() {
        XCTAssertEqual(ReplyReminders.choices.map(\.label), ["Off", "After 1 hour", "After 1 day", "After 2 days", "After 3 days", "After 1 week"])
        XCTAssertTrue(ReplyReminders.status(delayMinutes: 2880, permission: .notDetermined).allow)
        XCTAssertEqual(ReplyReminders.status(delayMinutes: 2880, permission: .granted).note,
                       "Reminders arrive even when SocialHub is closed. They name the chat, never the message.")
        XCTAssertTrue(ReplyReminders.status(delayMinutes: nil, permission: .granted).note.hasPrefix("No reminders for chats waiting"))
    }

    func testUnansweredFilter() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let people = Dictionary(uniqueKeysWithValues: fixtures.people.map { ($0.id, $0) })
        let filter = ChatFilter(unanswered: true)
        let shown = ChatList.filter(fixtures.conversations, search: "", filter: filter, person: { people[$0] }).map(\.title).sorted()
        // Lena: you wrote last.
        XCTAssertEqual(shown, ["Christopher", "Friday Makers", "Sofia"])
        XCTAssertEqual(filter.activeCount, 1)
        XCTAssertEqual(ChatFilter(unread: true, unanswered: true).label, "Unread · Unanswered")
    }
}

@MainActor
final class LiveRemindersTests: XCTestCase {
    func signedIn() async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveRemindersTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        // Seed the fake server before signing in: signing in starts a background chat refresh that reads
        // this state, and writing it afterwards raced with that read (a crash in the dictionary lookup).
        bridge.chatList = [["id": "c1", "sequence": 1, "waiting_since": "2026-11-27T10:00:00.000Z"]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        return (session, bridge)
    }

    func testRemindersSyncFromTheEncryptedRecordAndAReplyEndsThem() async throws {
        let (session, bridge) = try await signedIn()
        try await session.refreshChats()
        XCTAssertEqual(session.chat("c1")?.waitingSince, "2026-11-27T10:00:00.000Z")
        // Another device set a reminder: it arrives with the record.
        bridge.reminderRecord["c1"] = ["at": "2026-11-28T18:00:00.000Z", "wake": "w1"]
        try await session.refreshReminders()
        XCTAssertEqual(session.reminders["c1"], LiveReminder(at: "2026-11-28T18:00:00.000Z", wake: "w1"))
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil,
                         reminders: session.reminders.mapValues(\.at), to: &state)
        let mirrored = try XCTUnwrap(state.conversations.first { $0.id == "c1" })
        XCTAssertEqual(mirrored.reminder, "2026-11-28T18:00:00.000Z")
        XCTAssertTrue(ReplyReminders.isUnanswered(mirrored))

        // Edited here: the same wake id, a new time; cancelled: gone.
        let later = try XCTUnwrap(ChatActions.date("2026-11-29T09:00:00Z"))
        try await session.setReminder("c1", at: later)
        XCTAssertEqual(bridge.args(of: "chat_reminder_set")?["done"], false)
        XCTAssertEqual(session.reminders["c1"]?.wake, "w1")
        XCTAssertEqual(session.reminders["c1"]?.at.hasPrefix("2026-11-29T09:00:00"), true)
        try await session.setReminder("c1", at: nil)
        XCTAssertNil(session.reminders["c1"])

        // A reply ends the wait and the reminder (the core clears it on every device).
        try await session.setReminder("c1", at: later)
        try await session.send("On my way", in: "c1")
        XCTAssertNil(session.chat("c1")?.waitingSince)
        XCTAssertNil(session.reminders["c1"])
        try await session.refreshReminders()
        XCTAssertNil(session.reminders["c1"])
    }

    /// Marco, 5 Dec: deleted chats came back on the next sync with "… is waiting for your reply".
    func testADeletedChatStaysGoneWithoutRemindersUntilSomeoneWritesAgain() async throws {
        let (session, bridge) = try await signedIn()
        try await session.refreshChats()
        try await session.setReminder("c1", at: try XCTUnwrap(ChatActions.date("2026-11-29T09:00:00Z")))
        let row = bridge.chatList[0]
        try await session.deleteChat("c1")
        XCTAssertEqual(bridge.args(of: "chat_delete")?["id"], "c1")
        XCTAssertNil(session.chat("c1"))
        XCTAssertNil(session.reminders["c1"])

        // A list the server sent before it took the deletion doesn't bring it back.
        bridge.chatList = [row]
        try await session.refreshChats()
        XCTAssertNil(session.chat("c1"))
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil,
                         reminders: session.reminders.mapValues(\.at), to: &state)
        XCTAssertFalse(state.conversations.contains { $0.id == "c1" })
        let now = try XCTUnwrap(ChatActions.date("2026-12-10T09:00:00Z"))
        XCTAssertFalse(ReplyReminders.plan(state.conversations, now: now, delayMinutes: 60).contains { $0.chatId == "c1" })

        // The server confirms (no c1), then the friend writes again: back, waiting anew.
        bridge.chatList = []
        try await session.refreshChats()
        bridge.chatList = [["id": "c1", "sequence": 3, "deleted_through": 2, "waiting_since": "2026-12-05T12:00:00.000Z"]]
        try await session.refreshChats()
        XCTAssertEqual(session.chat("c1")?.waitingSince, "2026-12-05T12:00:00.000Z")
        XCTAssertNil(session.reminders["c1"])
    }

    func testTheDelayIsAnAccountSetting() async throws {
        let (session, bridge) = try await signedIn()
        try await session.loadReplyDelay()
        XCTAssertEqual(session.replyDelay, .some(2880))
        try await session.setReplyDelay(nil)
        XCTAssertEqual(bridge.args(of: "reply_reminders_set")?["delay_minutes"], .null)
        XCTAssertEqual(session.replyDelay, .some(nil))
        try await session.setReplyDelay(60)
        XCTAssertEqual(bridge.replyDelay, 60)
    }
}

final class ReminderPlanTests: XCTestCase {
    /// The lock-screen fix: notifications name the chat, never a message (it used to be the last
    /// message text).
    func testPlannedNotificationsNameTheChatOnly() throws {
        let now = try XCTUnwrap(ChatActions.date("2026-11-28T09:00:00Z"))
        let secret = "Meet me behind the station at 6"
        var lena = Conversation(id: "lena", personIds: ["lena"], title: "Lena", unread: 0,
                                messages: [Message(id: "m1", authorId: "lena", text: secret, time: "08:00", sentAt: now)],
                                reminder: "2026-11-28T18:00:00.000Z")
        var christopher = Conversation(id: "christopher", personIds: ["christopher"], title: "Christopher", unread: 0,
                                       messages: [Message(id: "m2", authorId: "christopher", text: secret, time: "08:30", sentAt: now)])
        let plan = ReplyReminders.plan([lena, christopher], now: now, delayMinutes: 60)
        XCTAssertEqual(plan.map(\.id), ["chat-reminder-lena", "reply-reminder-christopher"])
        XCTAssertEqual(plan[0].title, "Reminder: Lena")
        XCTAssertEqual(plan[0].body, "Time to follow up.")
        XCTAssertEqual(plan[1].title, "Waiting for your reply")
        XCTAssertEqual(plan[1].body, "Chat with Christopher is waiting for your reply")
        XCTAssertEqual(plan[1].date, now.addingTimeInterval(3600))
        for planned in plan { XCTAssertFalse(planned.title.contains(secret) || planned.body.contains(secret)) }
        // Lena's manual reminder means no reply reminder for her; off means none at all.
        XCTAssertEqual(ReplyReminders.plan([lena, christopher], now: now, delayMinutes: nil).map(\.id), ["chat-reminder-lena"])
        // A reply (on any device) ends the wait: its reply reminder leaves the plan. Cancelling
        // Lena's manual reminder brings back her reply reminder (her message still waits).
        christopher.messages.append(Message(id: "m3", authorId: "me", text: "Sure", time: "09:00", sentAt: now))
        lena.reminder = nil
        XCTAssertEqual(ReplyReminders.plan([lena, christopher], now: now, delayMinutes: 60).map(\.id), ["reply-reminder-lena"])
        lena.messages.append(Message(id: "m4", authorId: "me", text: "Yes", time: "09:00", sentAt: now))
        XCTAssertEqual(ReplyReminders.plan([lena, christopher], now: now, delayMinutes: 60), [])
    }

    func testDemoChatsAreStampedWhenFirstSeenWaiting() throws {
        let now = try XCTUnwrap(ChatActions.date("2026-11-28T09:00:00Z"))
        var chats = [Conversation(id: "sofia", personIds: ["sofia"], title: "Sofia", unread: 0,
                                  messages: [Message(id: "m1", authorId: "sofia", text: "Hi", time: "Monday")])]
        XCTAssertTrue(ReplyReminders.stamp(&chats, now: now))
        XCTAssertEqual(ReplyReminders.waitingSince(chats[0]).flatMap(ChatActions.date), now)
        XCTAssertFalse(ReplyReminders.stamp(&chats, now: now.addingTimeInterval(60)))
        chats[0].messages.append(Message(id: "m2", authorId: "me", text: "Hey", time: "now"))
        XCTAssertTrue(ReplyReminders.stamp(&chats, now: now))
        XCTAssertNil(chats[0].waitingStamp)
    }

    func testSettingsDecodeWithoutTheNewKeys() throws {
        let old = try JSONDecoder().decode(DemoSettings.self, from: Data(#"{"appearance":"dark","palette":"lagoon","nearbyPeople":72,"profileCards":"portrait"}"#.utf8))
        XCTAssertEqual(old.replyDelay, 2880)
        var settings = old
        settings.replyDelay = nil
        XCTAssertNil(settings.replyDelay)
        settings.replyDelay = 60
        XCTAssertEqual(settings.replyDelay, 60)
    }
}
