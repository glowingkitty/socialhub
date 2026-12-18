// Catch-up nudges (docs/specs/catch-up-nudges.md): candidate selection and priority, the two a
// week cap, cancel and re-pick on a message from any device, "we're in touch", and dedup across
// devices (booker lease, merged synced state).
//
// Web counterpart: frontend/tests/unit/catch-up.spec.ts
import XCTest
@testable import SocialHubKit

final class CatchUpTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }()
    // Friday 18 Dec 2026, 10:00 Berlin. The next slots: Saturday 19th 17:30 and Tuesday 22nd 18:30.
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10))! }
    func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }

    func person(_ id: String, met: Bool = false, dummy: Bool? = nil) -> Person {
        var value = Person(id: id, name: id.capitalized + " Example", handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
                           connected: met, following: false, mutual: 0, interests: [])
        value.dummy = dummy
        return value
    }
    func message(_ author: String, daysAgo: Double) -> Message {
        Message(id: UUID().uuidString, authorId: author, text: "hi", time: "10:00", sentAt: days(daysAgo))
    }
    func chat(_ id: String, _ messages: [Message]) -> Conversation {
        Conversation(id: "chat-\(id)", personIds: [id], title: id, unread: 0, messages: messages)
    }
    func contact(_ id: String, imported: Bool = true) -> SavedContact {
        let account = LinkedAccount(id: "a-\(id)", platform: .signal, kind: "phone", raw: "+4915100\(id.count)", href: "https://signal.me/#p/+4915100\(id.count)",
                                    label: "Signal", phone: "+4915100\(id.count)", addedAt: "2026-01-01", via: "typed")
        return SavedContact(id: id, name: id.capitalized, accounts: [account])
            .with(importSource: imported ? "signal" : nil)
    }
    func input(chats: [Conversation] = [], people: [Person] = [], contacts: [SavedContact] = [], state: CatchUp.State = .init()) -> CatchUp.Input {
        CatchUp.Input(conversations: chats, people: people, contacts: contacts, state: state, now: now, calendar: calendar)
    }
    func slot1(_ input: CatchUp.Input) -> CatchUp.Planned? { CatchUp.plan(input).first { $0.slot == .contact } }

    // MARK: Priority

    func testAnUnansweredChatBeatsAMetQuietChatBeatsAQuietContact() {
        let chats = [chat("quiet", [message("me", daysAgo: 30)]),
                     chat("met", [message("me", daysAgo: 20)]),
                     chat("waiting", [message("waiting", daysAgo: 5)])]
        let people = [person("quiet"), person("met", met: true), person("waiting")]
        var state = CatchUp.State()
        var all = input(chats: chats, people: people, state: state)
        XCTAssertEqual(slot1(all)?.key, "waiting")
        // Without the waiting chat: the person you met.
        all.conversations.removeLast()
        XCTAssertEqual(slot1(all)?.key, "met")
        all.conversations.removeLast()
        XCTAssertEqual(slot1(all)?.key, "quiet")
        state.setNever("quiet", true, now: now)
        all.state = state
        XCTAssertNil(slot1(all), "a slot without candidate stays empty")
    }

    func testThresholdsGroupsRequestsDummiesAndMutedChatsAreLeftOut() {
        var group = chat("grp", [message("grp", daysAgo: 30)]); group.group = GroupMeta(name: "Crew", admins: ["me"], creatorId: "me")
        var muted = chat("muted", [message("me", daysAgo: 30)]); muted.mutedUntil = "always"
        let recent = chat("recent", [message("recent", daysAgo: 2)])
        let freshQuiet = chat("fresh", [message("me", daysAgo: 13)])
        let filler = chat("filler", [message("me", daysAgo: 30)])
        let people = [person("grp"), person("muted"), person("recent"), person("fresh"), person("filler", dummy: true)]
        XCTAssertNil(slot1(input(chats: [group, muted, recent, freshQuiet, filler], people: people)))
        let waitingThree = chat("three", [message("three", daysAgo: 3.5)])
        XCTAssertEqual(slot1(input(chats: [waitingThree], people: [person("three")]))?.key, "three")
    }

    func testThePickInsideALevelIsStableWithinTheWeek() {
        let chats = (0..<6).map { chat("p\($0)", [message("me", daysAgo: 30)]) }
        let people = (0..<6).map { person("p\($0)") }
        let first = slot1(input(chats: chats, people: people))?.key
        XCTAssertNotNil(first)
        XCTAssertEqual(slot1(input(chats: chats.reversed(), people: people))?.key, first)
    }

    func testSlotTwoPicksAnImportedContactNeverNudgedFirst() {
        var state = CatchUp.State()
        state.noteNudged(CatchUp.contactKey("anna"), at: days(70), now: days(70))
        state.noteNudged(CatchUp.contactKey("bob"), at: days(30), now: days(30))
        let all = input(contacts: [contact("anna"), contact("bob"), contact("cleo")], state: state)
        XCTAssertEqual(CatchUp.plan(all).first { $0.slot == .imported }?.contactId, "cleo")
        var again = all
        again.contacts.removeLast()
        // bob was nudged 30 days ago (inside the 60 day cooldown): anna is next.
        XCTAssertEqual(CatchUp.plan(again).first { $0.slot == .imported }?.contactId, "anna")
        again.contacts = [contact("dan", imported: false)]
        XCTAssertNil(CatchUp.plan(again).first { $0.slot == .imported }, "only imported contacts")
    }

    // MARK: Slots and the weekly cap

    func testSlotsAreEveningsOnTuesdayAndSaturdayAndNeverMoreThanTwoAWeek() throws {
        let chats = [chat("waiting", [message("waiting", daysAgo: 5)])]
        let all = input(chats: chats, people: [person("waiting")], contacts: [contact("cleo")])
        let plan = CatchUp.plan(all)
        XCTAssertEqual(plan.count, 2)
        for planned in plan {
            let parts = calendar.dateComponents([.weekday, .hour], from: planned.date)
            XCTAssertTrue(parts.hour! >= 17 && parts.hour! <= 20, "an evening hour")
        }
        XCTAssertEqual(calendar.component(.weekday, from: try XCTUnwrap(plan.first { $0.slot == .contact }).date), 3)
        XCTAssertEqual(calendar.component(.weekday, from: try XCTUnwrap(plan.first { $0.slot == .imported }).date), 7)
        // The Saturday slot is the 19th; two nudges already shown in that week leave it empty.
        var busy = all
        busy.state.noteNudged("x", at: days(1), now: now)
        busy.state.noteNudged("y", at: days(2), now: now)
        XCTAssertEqual(CatchUp.nudges(inWeekOf: plan[1].date, state: busy.state, calendar: calendar), 2)
        XCTAssertNil(CatchUp.plan(busy).first { $0.slot == .imported })
    }

    func testTurnedOffPlansNothing() {
        var state = CatchUp.State()
        state.setEnabled(false, now: now)
        let all = input(chats: [chat("waiting", [message("waiting", daysAgo: 5)])], people: [person("waiting")], state: state)
        XCTAssertEqual(CatchUp.plan(all), [])
    }

    // MARK: Cancel and re-pick

    func testAMessageOnAnyDeviceCancelsTheBookedNudgeAndTheNextCandidateTakesTheSlot() throws {
        var chats = [chat("alex", [message("alex", daysAgo: 5)]), chat("mia", [message("me", daysAgo: 40)])]
        let people = [person("alex"), person("mia")]
        let booked = CatchUp.plan(input(chats: chats, people: people))
        XCTAssertEqual(booked.first?.key, "alex")
        // Alex writes again (a push), or you reply from your iPad: either way the chat is fresh.
        chats[0].messages.append(message("me", daysAgo: 0))
        let next = CatchUp.plan(input(chats: chats, people: people))
        XCTAssertEqual(next.first?.key, "mia")
        let change = CatchUp.reconcile(booked: booked, plan: next)
        XCTAssertEqual(change.cancel, [])
        XCTAssertEqual(change.add.map(\.key), ["mia"], "the same id is replaced")
        // Nobody left: the booking is cancelled.
        chats[1].messages.append(message("mia", daysAgo: 0))
        let none = CatchUp.plan(input(chats: chats, people: people))
        XCTAssertEqual(CatchUp.reconcile(booked: next, plan: none).cancel, [CatchUp.id(.contact)])
        XCTAssertEqual(CatchUp.reconcile(booked: next, plan: next).add, [], "nothing to do when nothing changed")
    }

    func testTheExtensionCancelsAndRebooksFromTheQueueWhileTheAppIsClosed() throws {
        var chats = [chat("alex", [message("alex", daysAgo: 5)]), chat("mia", [message("me", daysAgo: 40)]), chat("sam", [message("me", daysAgo: 50)])]
        let all = input(chats: chats, people: [person("alex"), person("mia"), person("sam")])
        var queue = CatchUp.Queue(booked: CatchUp.plan(all), spare: CatchUp.spares(all))
        XCTAssertEqual(queue.booked.first?.key, "alex")
        XCTAssertEqual(queue.spare.map(\.key).sorted(), ["mia", "sam"])
        // A push for Alex's chat (upper case, as a UUID might arrive): next alternate takes the slot.
        let first = queue.chatTouched("CHAT-ALEX")
        XCTAssertEqual(first.cancel, [])
        XCTAssertEqual(first.add.count, 1)
        let second = try XCTUnwrap(first.add.first)
        XCTAssertNotEqual(second.key, "alex")
        XCTAssertEqual(queue.booked.map(\.key), [second.key])
        // A push for a chat that is not booked changes nothing, but drops it from the alternates.
        let other = queue.spare.first!.chatId!
        XCTAssertEqual(queue.chatTouched(other).add, [])
        XCTAssertFalse(queue.spare.contains { $0.chatId == other })
        // The booked person's chat again, nobody left: the notification is cancelled.
        let again = queue.chatTouched(second.chatId!)
        XCTAssertTrue(again.add.isEmpty)
        XCTAssertEqual(again.cancel, [CatchUp.id(.contact)])
        chats.removeAll()
    }

    func testABirthdayReplacesThatDaysNudgeForTheSamePerson() throws {
        let chats = [chat("alex", [message("alex", daysAgo: 5)]), chat("mia", [message("me", daysAgo: 40)])]
        var all = input(chats: chats, people: [person("alex"), person("mia")])
        let first = try XCTUnwrap(slot1(all))
        XCTAssertEqual(first.key, "alex")
        all.occasions = [CatchUp.Occasion(key: "alex", day: first.date)]
        XCTAssertEqual(slot1(all)?.key, "mia")
    }

    // MARK: Choices

    func testWeAreInTouchSkipsThePersonForAboutAMonthAndNotNowForTwoWeeks() {
        let chats = [chat("alex", [message("alex", daysAgo: 5)])]
        let people = [person("alex")]
        let touch = CatchUp.apply(.inTouch, key: "alex", to: .init(), now: now)
        var all = input(chats: chats, people: people, state: touch)
        XCTAssertNil(slot1(all))
        all.now = now.addingTimeInterval(31 * 86_400)
        all.conversations = [chat("alex", [message("alex", daysAgo: -26)])]
        XCTAssertEqual(slot1(all)?.key, "alex", "after a month they can be suggested again")
        let later = CatchUp.apply(.notNow, key: "alex", to: .init(), now: now)
        all = input(chats: chats, people: people, state: later)
        XCTAssertNil(slot1(all))
        XCTAssertEqual(later.marks["alex"]?.skipUntil, now.addingTimeInterval(14 * 86_400))
    }

    func testDeliveredNudgesCountAndAreNotRepeated() {
        let booked = [CatchUp.Planned(id: "catchup.contact", slot: .contact, date: days(1), key: "alex", title: "", body: "")]
        let shown = CatchUp.delivered(booked, now: now)
        XCTAssertEqual(shown.count, 1)
        var state = CatchUp.State()
        for planned in shown { state.noteNudged(planned.key, at: planned.date, now: now) }
        let chats = [chat("alex", [message("alex", daysAgo: 8)])]
        XCTAssertNil(slot1(input(chats: chats, people: [person("alex")], state: state)))
        XCTAssertTrue(CatchUp.delivered([CatchUp.Planned(id: "x", slot: .contact, date: now.addingTimeInterval(3600), key: "", title: "", body: "")], now: now).isEmpty)
    }

    // MARK: Devices

    func testOnlyOneDeviceBooksAndAnotherTakesOverAfterTheLease() {
        let first = CatchUp.claim(.init(), device: "iphone", now: now)
        XCTAssertTrue(first.isBooker); XCTAssertTrue(first.changed)
        let ipad = CatchUp.claim(first.state, device: "ipad", now: now.addingTimeInterval(3600))
        XCTAssertFalse(ipad.isBooker); XCTAssertFalse(ipad.changed)
        let again = CatchUp.claim(first.state, device: "iphone", now: now.addingTimeInterval(3600))
        XCTAssertTrue(again.isBooker); XCTAssertFalse(again.changed, "the lease is refreshed at most once a day")
        let later = CatchUp.claim(first.state, device: "iphone", now: now.addingTimeInterval(2 * 86_400))
        XCTAssertTrue(later.changed)
        let gone = CatchUp.claim(first.state, device: "ipad", now: now.addingTimeInterval(8 * 86_400))
        XCTAssertTrue(gone.isBooker); XCTAssertEqual(gone.state.booker, "ipad")
    }

    func testTwoDevicesThatClaimAtOnceAgreeOnOneBooker() {
        let a = CatchUp.claim(.init(), device: "iphone", now: now).state
        let b = CatchUp.claim(.init(), device: "ipad", now: now).state
        let one = CatchUp.State.merged(a, b), two = CatchUp.State.merged(b, a)
        XCTAssertEqual(one.booker, two.booker)
        XCTAssertEqual(one.booker, "ipad", "the smaller device id wins a tie")
    }

    func testMergedStateKeepsTheNewestChoiceAndTheLatestNudge() {
        var a = CatchUp.State(), b = CatchUp.State()
        a.noteNudged("alex", at: days(10), now: days(10))
        b.inTouch("alex", now: days(1))
        b.setEnabled(false, now: days(2))
        let merged = CatchUp.State.merged(a, b)
        XCTAssertEqual(merged.marks["alex"]?.skipUntil, b.marks["alex"]?.skipUntil)
        XCTAssertEqual(merged.marks["alex"]?.nudgedAt, days(1))
        XCTAssertFalse(merged.enabled)
        var c = CatchUp.State(); c.setNever("zed", true, now: days(1))
        XCTAssertTrue(CatchUp.State.merged(merged, c).isNever("zed"))
    }

    func testTheSyncedJSONRoundTripsAndOldMarksArePruned() throws {
        var state = CatchUp.State()
        state.inTouch("alex", now: days(1))
        state.noteNudged("old", at: days(200), now: days(200))
        state.setNever("zed", true, now: days(300))
        state.booker = "iphone"; state.bookerSeen = days(1)
        let value: JSONValue = .object([CatchUp.preferenceKey: state.json()])
        let back = try XCTUnwrap(CatchUp.State.from(value))
        XCTAssertEqual(back.marks["alex"]?.skipUntil?.timeIntervalSince1970.rounded(), state.marks["alex"]?.skipUntil?.timeIntervalSince1970.rounded())
        XCTAssertEqual(back.booker, "iphone")
        XCTAssertNil(CatchUp.State.from(.object([:])))
        let pruned = state.pruned(now: now)
        XCTAssertNil(pruned.marks["old"]); XCTAssertNotNil(pruned.marks["alex"]); XCTAssertTrue(pruned.isNever("zed"))
    }

    // MARK: Words

    func testWordsNameThePersonAndNeverTheMessage() {
        let waiting = CatchUp.Candidate(slot: .contact, level: .unanswered, key: "alex", name: "Alex", personId: "alex", chatId: "c",
                                        contactId: nil, place: nil, metAt: nil, since: days(8))
        XCTAssertEqual(CatchUp.copy(waiting, now: now).body, "Alex wrote to you last week – want to reply?")
        var met = waiting
        met.level = .metQuiet; met.place = "xHain"; met.metAt = days(14)
        XCTAssertEqual(CatchUp.copy(met, now: now).body, "You met Alex at xHain 2 weeks ago. Want to catch up or meet up again?")
        XCTAssertEqual(CatchUp.copy(met, now: now).title, "Catch up with Alex")
        XCTAssertEqual(CatchUp.ago(days(1), now: now), "yesterday")
        XCTAssertEqual(CatchUp.span(days(40), now: now), "a month")
    }
}

private extension SavedContact {
    func with(importSource: String?) -> SavedContact { var copy = self; copy.importSource = importSource; return copy }
}
