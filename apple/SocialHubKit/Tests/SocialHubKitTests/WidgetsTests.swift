// Widgets (docs/specs/widgets.md): what the widgets show, the privacy rules, the Notification
// Service Extension's update, the links into the app and the events' Smart Stack relevance.
import Foundation
import XCTest
@testable import SocialHubKit

final class WidgetsTests: XCTestCase {
    private let now = SharedFormatters.parseISO("2026-12-14T12:00:00Z")!

    private func person(_ id: String, _ name: String, connected: Bool = true) -> Person {
        Person(id: id, name: name, handle: name.lowercased(), location: "", tagline: "", about: "", avatar: "", cover: "",
               connected: connected, following: false, mutual: 0, interests: [])
    }

    private func chat(_ id: String, _ personIds: [String], at: String?, text: String = "See you at 7?", unread: Int = 0) -> Conversation {
        let messages = at.map { [Message(id: "\(id)-m", authorId: personIds[0], text: text, time: "", sentAt: SharedFormatters.parseISO($0))] } ?? []
        return Conversation(id: id, personIds: personIds, title: id.capitalized, unread: unread, messages: messages)
    }

    private func post(_ id: String, _ author: String, at: String, audience: String = "met") -> Post {
        var post = Post(id: id, authorId: author, text: "Line one\nline   two", time: "", audience: audience,
                        liked: false, likes: 0, comments: [])
        post.createdAt = SharedFormatters.parseISO(at)
        return post
    }

    private func event(_ id: String, starts: String?, ends: String? = nil, going: Bool = true, own: Bool? = nil,
                       venue: String = "Garden", address: String = "Street 1", hidden: Bool? = nil) -> EventItem {
        var event = EventItem(host: nil, hostId: nil, id: id, title: id.capitalized, venue: venue, spaceId: "", date: "Sun, Oct 25",
                              time: "15:00–17:30", image: "", description: "", category: "", attendees: [], going: going,
                              address: address, x: 0, y: 0, latitude: nil, longitude: nil)
        event.startsAt = starts
        event.endsAt = ends
        event.own = own
        event.addressHidden = hidden
        return event
    }

    // MARK: Chats

    func testChatsAreNewestFirstWithoutArchivedRequestsChannelsOrBlocked() {
        var archived = chat("archived", ["a"], at: "2026-12-14T11:59:00Z")
        archived.archived = true
        var request = chat("request", ["r"], at: "2026-12-14T11:58:00Z")
        request.request = ChatRequest(personId: "r", state: .pending)
        var channel = chat("channel", ["c", "d"], at: "2026-12-14T11:57:00Z")
        channel.community = ChatCommunity(id: "k", title: "Climbing")
        var pending = chat("pending", ["e", "f"], at: "2026-12-14T11:56:00Z")
        pending.group = GroupMeta(name: "Crew", admins: [], creatorId: "me", pending: true)
        let list = [
            chat("old", ["lena"], at: "2026-12-10T09:00:00Z"),
            archived, request, channel, pending,
            chat("blocked", ["troll"], at: "2026-12-14T11:55:00Z"),
            chat("new", ["ari"], at: "2026-12-14T11:00:00Z"),
            chat("empty", ["bo"], at: nil),
            chat("group", ["lena", "ari"], at: "2026-12-13T10:00:00Z"),
        ]
        let picked = WidgetContent.chats(list, now: now, isBlocked: { $0 == "troll" })
        XCTAssertEqual(picked.map(\.id), ["new", "group", "old", "empty"])
        XCTAssertEqual(WidgetContent.chats(list, limit: 2).map(\.id), ["blocked", "new"])
    }

    func testMessagePreviewsAreOffByDefault() {
        let source = chat("lena", ["lena"], at: "2026-12-14T11:00:00Z", unread: 2)
        let off = WidgetContent.chat(source, showsPreviews: false, muted: false, preview: { "See you at 7?" }, picture: nil)
        XCTAssertNil(off.preview)
        XCTAssertEqual(off.unread, 2)
        XCTAssertEqual(off.kind, .direct)
        XCTAssertEqual(off.personId, "lena")
        XCTAssertTrue(off.callable)
        let on = WidgetContent.chat(source, showsPreviews: true, muted: false, preview: { "See you\nat 7?" }, picture: nil)
        XCTAssertEqual(on.preview, "See you at 7?")
        let group = WidgetContent.chat(chat("crew", ["lena", "ari"], at: nil), showsPreviews: true, muted: true,
                                       preview: { "Say hello" }, picture: Data(count: WidgetSnapshot.pictureLimit + 1))
        XCTAssertNil(group.preview, "an empty chat has no message to preview")
        XCTAssertFalse(group.callable)
        XCTAssertNil(group.picture, "an oversized picture is left out")
        XCTAssertEqual(group.avatarSeed, "crew")
    }

    func testUnreadTotalSkipsMutedArchivedAndRequests() {
        var archived = chat("a", ["a"], at: nil, unread: 4)
        archived.archived = true
        var request = chat("r", ["r"], at: nil, unread: 1)
        request.request = ChatRequest(personId: "r", state: .pending)
        let list = [chat("x", ["x"], at: nil, unread: 2), chat("m", ["m"], at: nil, unread: 7), archived, request]
        XCTAssertEqual(WidgetContent.unreadTotal(list, isMuted: { $0.id == "m" }), 2)
    }

    // MARK: Status and privacy

    func testLockedAndSignedOutCarryNothingPersonal() {
        let row = WidgetSnapshot.Chat(id: "c", title: "Lena", kind: .direct, personId: "lena", unread: 3)
        let event = WidgetSnapshot.Event(id: "e", title: "Walk", place: "Lake", dateLabel: "Sun", timeLabel: "11:00")
        for status in [WidgetSnapshot.Status.locked, .signedOut] {
            let snapshot = WidgetSnapshot(status: status, chats: [row], unreadTotal: 3, events: [event])
            XCTAssertTrue(snapshot.chats.isEmpty)
            XCTAssertTrue(snapshot.events.isEmpty)
            XCTAssertEqual(snapshot.unreadTotal, 0)
        }
    }

    func testNotificationExtensionMovesTheChatUpAndCounts() {
        let rows = [
            WidgetSnapshot.Chat(id: "first", title: "Ari", kind: .direct, personId: "ari"),
            WidgetSnapshot.Chat(id: "ABCD-1", title: "Lena", kind: .direct, personId: "lena", unread: 1),
        ]
        let off = WidgetSnapshot(status: .ready, chats: rows, unreadTotal: 1)
        let updated = off.receivingMessage(in: "abcd-1", preview: "Hi there", now: now)
        XCTAssertEqual(updated?.chats.map(\.id), ["ABCD-1", "first"])
        XCTAssertEqual(updated?.chats.first?.unread, 2)
        XCTAssertNil(updated?.chats.first?.preview, "previews stay off")
        XCTAssertEqual(updated?.unreadTotal, 2)
        XCTAssertEqual(updated?.chats.first?.activityAt, now)
        let on = WidgetSnapshot(status: .ready, showsPreviews: true, chats: rows, unreadTotal: 1)
        XCTAssertEqual(on.receivingMessage(in: "ABCD-1", preview: "Hi\nthere")?.chats.first?.preview, "Hi there")
        XCTAssertNil(on.receivingMessage(in: "unknown", preview: nil))
        XCTAssertNil(WidgetSnapshot.empty(.locked).receivingMessage(in: "first", preview: nil))
    }

    func testChangedKindsReloadOnlyWhatChanged() {
        let base = WidgetSnapshot(status: .ready, chats: [WidgetSnapshot.Chat(id: "c", title: "Lena", kind: .direct)])
        XCTAssertEqual(base.changedKinds(from: nil), WidgetKindID.allCases)
        XCTAssertEqual(base.changedKinds(from: base), [])
        var unread = base
        unread.chats[0].unread = 1
        XCTAssertEqual(unread.changedKinds(from: base), [.chats])
        var palette = base
        palette.palette = "lagoon"
        XCTAssertEqual(palette.changedKinds(from: base), WidgetKindID.allCases)
    }

    func testSnapshotRoundTrips() throws {
        let snapshot = WidgetSnapshot(status: .ready, savedAt: now, palette: "orchid", showsPreviews: true,
                                      chats: [WidgetSnapshot.Chat(id: "c", title: "Lena", kind: .direct, picture: Data([1, 2]))],
                                      unreadTotal: 0)
        XCTAssertEqual(WidgetSnapshot.decoded(try snapshot.encoded()), snapshot)
        XCTAssertNil(WidgetSnapshot.decoded(Data("{}".utf8)))
    }

    // MARK: Posts

    func testPostsComeFromPeopleYouMetNewestFirst() {
        let me = person("me", "Me")
        let people = [person("lena", "Lena"), person("stranger", "Stranger", connected: false), person("troll", "Troll")]
        let posts = [
            post("older", "lena", at: "2026-12-12T10:00:00Z"),
            post("mine", "me", at: "2026-12-14T11:00:00Z"),
            post("public-stranger", "stranger", at: "2026-12-14T10:00:00Z", audience: "public"),
            post("blocked", "troll", at: "2026-12-14T09:00:00Z"),
            post("newer", "lena", at: "2026-12-13T10:00:00Z"),
        ]
        let picked = WidgetContent.posts(posts, people: people, me: me, isBlocked: { $0 == "troll" })
        XCTAssertEqual(picked.map(\.id), ["newer", "older"])
        let row = WidgetContent.post(picked[0], author: "Lena", authorPicture: nil, thumbnail: Data(count: WidgetSnapshot.thumbnailLimit + 1))
        XCTAssertEqual(row.text, "Line one line two")
        XCTAssertNil(row.thumbnail)
        XCTAssertFalse(row.video)
    }

    func testClipCutsWithAnEllipsis() {
        XCTAssertEqual(WidgetContent.clip("abcdef", 4), "abc…")
        XCTAssertEqual(WidgetContent.clip("  a \n b  ", 10), "a b")
    }

    // MARK: Events

    func testEventsYouJoinedThatArentOverSoonestFirst() {
        let events = [
            event("later", starts: "2026-12-20T18:00:00Z"),
            event("past", starts: "2026-12-13T10:00:00Z", ends: "2026-12-13T12:00:00Z"),
            event("running", starts: "2026-12-14T11:00:00Z", ends: "2026-12-14T13:00:00Z"),
            event("not-going", starts: "2026-12-15T10:00:00Z", going: false),
            event("hosting", starts: "2026-12-16T10:00:00Z", going: false, own: true),
            event("undated", starts: nil),
        ]
        let picked = WidgetContent.events(events, now: now)
        XCTAssertEqual(picked.map(\.id), ["running", "hosting", "later", "undated"])
        XCTAssertEqual(picked.last?.dateLabel, "Sun, Oct 25")
        XCTAssertEqual(picked.last?.timeLabel, "15:00–17:30")
        let snapshot = WidgetSnapshot(status: .ready, events: picked)
        XCTAssertEqual(snapshot.nextEvent(now: now)?.id, "running")
    }

    func testEventPlaceNeverShowsAHiddenAddress() {
        XCTAssertEqual(WidgetContent.event(event("a", starts: nil)).place, "Garden")
        XCTAssertEqual(WidgetContent.event(event("b", starts: nil, venue: " ")).place, "Street 1")
        XCTAssertEqual(WidgetContent.event(event("c", starts: nil, venue: "", hidden: true)).place, "")
    }

    func testRelevanceRisesBeforeTheStart() {
        let start = now.addingTimeInterval(2 * 3600)
        let soon = WidgetSnapshot.Event(id: "e", title: "Walk", place: "", startsAt: start, endsAt: start.addingTimeInterval(3600),
                                        dateLabel: "", timeLabel: "")
        XCTAssertEqual(WidgetRelevance.score(soon, at: now), 100)
        XCTAssertEqual(WidgetRelevance.score(soon, at: now.addingTimeInterval(-2 * 3600)), 60)
        XCTAssertEqual(WidgetRelevance.score(soon, at: now.addingTimeInterval(-30 * 3600)), 30)
        XCTAssertEqual(WidgetRelevance.score(soon, at: now.addingTimeInterval(-72 * 3600)), 5)
        XCTAssertEqual(WidgetRelevance.score(soon, at: start.addingTimeInterval(3601)), 5)
        XCTAssertEqual(WidgetRelevance.score(nil, at: now), 0)
        let dates = WidgetRelevance.timelineDates([soon], now: now)
        XCTAssertEqual(dates, [now, start, start.addingTimeInterval(3600)], "the lead (−3 h) is already past")
    }

    // MARK: Links

    func testLinksRoundTrip() {
        let links: [WidgetLink] = [.chat("8f1c-ab"), .compose("acct:lena/x"), .post("p 1"), .event("e1"), .section(.events), .section(.people)]
        for link in links {
            XCTAssertEqual(WidgetLink(url: link.url), link, link.url.absoluteString)
        }
        XCTAssertEqual(WidgetLink.chat("c1").url.absoluteString, "socialhub://widget/chat/c1")
        XCTAssertNil(WidgetLink(url: URL(string: "socialhub://widget/call/lena")!), "no link starts a call")
        XCTAssertNil(WidgetLink(url: URL(string: "socialhub://contact/lena")!))
        XCTAssertNil(WidgetLink(url: URL(string: "https://widget/chat/c1")!))
        // People opens from the check-in Live Activity; unknown sections still open nothing.
        XCTAssertNil(WidgetLink(url: URL(string: "socialhub://widget/open/billing")!))
    }

    /// Tapping an event's Live Activity opens the event, also for a session id with a slash.
    func testEventLinkOfTheLiveActivityRoundTrips() {
        XCTAssertEqual(WidgetLink.event("ev-1").url.absoluteString, "socialhub://widget/event/ev-1")
        for id in ["ev-1", "conf/talk 1", "über"] {
            XCTAssertEqual(WidgetLink(url: WidgetLink.event(id).url), .event(id), id)
        }
    }

    #if canImport(CryptoKit)
    func testStoreSealsAndOpensOnlyWithItsKey() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = Data((0..<32).map { UInt8($0) })
        let store = WidgetStore(directory: folder, widgetKey: key)
        let snapshot = WidgetSnapshot(status: .ready, savedAt: now,
                                      chats: [WidgetSnapshot.Chat(id: "c", title: "Lena", kind: .direct)])
        try store.write(snapshot)
        XCTAssertEqual(store.read(), snapshot)
        let raw = try Data(contentsOf: folder.appendingPathComponent(WidgetStore.fileName))
        XCTAssertNil(raw.range(of: Data("Lena".utf8)), "the name is not readable on disk")
        XCTAssertNil(WidgetStore(directory: folder, widgetKey: Data(repeating: 9, count: 32)).read())
        store.clear()
        XCTAssertNil(store.read())
    }
    #endif
}
