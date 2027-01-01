// Events and projects: the shared wording (exact web strings), errors, dates, links, mapping
// core views, the demo on this device, and the live ops against the fake core.
import XCTest
@testable import SocialHubKit

final class ItemsTests: XCTestCase {
    let berlin = TimeZone(identifier: "Europe/Berlin")!

    static func coreEvent(_ id: String = "ev1", author: String = "p2", username: String = "mika_42", visibility: String = "public",
                          audience: String? = nil, mine: String? = nil, media: [JSONValue] = [], status: String? = nil,
                          place: JSONValue = ["address": "Tempelhofer Feld, Berlin", "label": "Tempelhofer Feld", "lat_e6": 52_473_000, "lon_e6": 13_401_000],
                          external: String? = "https://www.lu.ma/abc") -> JSONValue {
        var item: [String: JSONValue] = ["title": "Picnic", "text": "Bring food", "starts_at": "2030-12-05T14:00:00+01:00",
                                         "ends_at": "2030-12-05T17:00:00+01:00", "timezone": "Europe/Berlin", "place": place]
        if let external { item["external"] = ["url": .string(external)] }
        var view: [String: JSONValue] = [
            "id": .string(id), "kind": "event", "author": .string(username), "author_id": .string(author),
            "created_at": "2026-11-28T10:00:00Z", "body_access": "available", "visibility": .string(visibility),
            "item": .object(item), "media": .array(media), "revision": 2,
            "rsvp": ["going": 3, "interested": 1, "mine": mine.map { .string($0) } ?? .null,
                     "connections_going": [["id": "p3", "username": "noa"]]],
        ]
        if let audience { view["audience_kind"] = .string(audience) }
        if let status { view["status"] = .string(status); view["moderation"] = ["reason": "Waiting for a person."] }
        return .object(view)
    }

    func testCommunityListingsKeepSourceWithoutAHost() throws {
        let source: JSONValue = ["name": "Community Workshop", "url": "https://example.org/workshop"]
        var view = Self.coreEvent()
        view["author"] = .null
        view["author_id"] = .null
        view["rsvp"] = .null
        view["listing_source"] = source
        let event = try XCTUnwrap(ItemViews.event(view, ownId: nil, hostPerson: nil, person: ItemPerson.init(id:name:)))
        XCTAssertNil(event.host)
        XCTAssertNil(event.hostId)
        XCTAssertNil(event.rsvp)
        XCTAssertEqual(event.own, false)
        XCTAssertEqual(event.listingSource?.name, "Community Workshop")
        let space = try XCTUnwrap(SpaceViews.item(["id": "one", "title": "Workshop", "listing_source": source, "saved": true]))
        XCTAssertEqual(space.listingSource, event.listingSource)
        XCTAssertTrue(space.saved)
    }

    // MARK: Wording and errors

    func testWordingMatchesTheWeb() {
        XCTAssertEqual(ItemCopy.eventAudiences.map(\.label), ["Everyone", "People you’ve met", "Close friends", "Only people I invite"])
        XCTAssertEqual(ItemCopy.projectAudiences.map(\.label), ["Everyone", "People you’ve met", "Close friends"])
        XCTAssertEqual(ItemCopy.eventAudiences[0].hint, "Public: anyone can find it, also on the map.")
        XCTAssertEqual(ItemCopy.badge(.invited), "Invited only")
        XCTAssertEqual(ItemCopy.onlineNudgeTitle, "Events work noticeably better in person")
        XCTAssertEqual(ItemCopy.externalLabel("lu.ma"), "Tickets / details on lu.ma")
        XCTAssertEqual(ItemCopy.externalLabel(nil), "Tickets / details")
        XCTAssertEqual(ItemCopy.summary(EventRsvp(going: 3, interested: 1)), "3 going", "the interested count stays private")
        XCTAssertEqual(ItemCopy.notice(.invited, title: "Picnic"), "You’re invited to Picnic.")
        XCTAssertEqual(ItemCopy.notice(.changed, title: "Picnic"), "Picnic has changed. Check the time and place.")
        XCTAssertEqual(ItemCopy.notice(.cancelled, title: "Picnic"), "Picnic was cancelled.")
        XCTAssertEqual(ItemCopy.rsvpNotice(.going), "You’re going! Added to your events.")
        XCTAssertEqual(ItemCopy.rsvpNotice(nil), "You’re no longer marked as going.")
        XCTAssertEqual(ItemCopy.progress(.uploading(done: 1, total: 4, file: 1, files: 1)), "Uploading the cover… 25%")
        XCTAssertEqual(ItemCopy.progress(.checking), "Checking against the community guidelines…")
        XCTAssertEqual(ItemCopy.saved(status: "published", editing: true, project: false), "Event updated. People who answered get a notice.")
        XCTAssertEqual(ItemCopy.saved(status: "published", editing: false, project: true), "Project created.")
        XCTAssertEqual(ItemCopy.blocked("It looks like a threat.", project: false), "This event wasn’t published: It looks like a threat.")
    }

    func testErrorsBecomeTheWebSentences() {
        XCTAssertEqual(ItemCopy.error(CoreError("422: address_required")), "Add the address where you’ll meet. Events are about meeting in person.")
        XCTAssertEqual(ItemCopy.error(CoreError("422: online_link_required")), "Add the link people use to join online (starting with https://).")
        XCTAssertEqual(ItemCopy.error(CoreError("429: event_rate_limited")), "You’ve created a lot of events recently. Try again later. Your draft is still here.")
        XCTAssertEqual(ItemCopy.error(CoreError("403: host_only")), "Only the host sees who is coming.")
        XCTAssertEqual(ItemCopy.error(ItemValidationError("invites_required")), "Choose at least one person to invite.")
        XCTAssertEqual(ItemCopy.error(CoreError("500: boom")), "Something went wrong. Try again.")
    }

    // MARK: Dates and links

    func testDatesUseTheDeviceZone() {
        var c = DateComponents(); c.year = 2030; c.month = 12; c.day = 5; c.hour = 14
        var cal = Calendar(identifier: .gregorian); cal.timeZone = berlin
        let date = cal.date(from: c)!
        XCTAssertEqual(ItemDates.rfc3339(date, timeZone: berlin), "2030-12-05T14:00:00+01:00")
        XCTAssertEqual(ItemDates.dateLabel("2030-12-05T14:00:00+01:00", timeZone: berlin), "Thu 5 Dec")
        XCTAssertEqual(ItemDates.timeLabel("2030-12-05T14:00:00+01:00", "2030-12-05T17:00:00+01:00", timeZone: berlin), "14:00–17:00")
        XCTAssertEqual(ItemDates.timeLabel("2030-12-05T22:00:00+01:00", "2030-12-06T02:00:00+01:00", timeZone: berlin), "22:00 – Fri 6 Dec 02:00")
        XCTAssertEqual(ItemDates.zoneHint("America/New_York"), "Times are in America/New York.")
        XCTAssertTrue(ItemDates.isOver("2020-01-01T10:00:00Z"))
    }

    func testLinksAreNeverFetchedOnlyParsed() {
        XCTAssertEqual(ItemLinks.host("https://www.lu.ma/abc"), "lu.ma")
        XCTAssertEqual(ItemLinks.host("https://tickets.example.org/x?y=1"), "tickets.example.org")
        XCTAssertTrue(ItemLinks.validHttps("https://meet.example.org/a"))
        XCTAssertFalse(ItemLinks.validHttps("http://meet.example.org"))
        XCTAssertFalse(ItemLinks.validHttps("https://a b"))
    }

    func testValidationMatchesTheComposer() {
        let ok = EventBody(title: "Picnic", text: "", startsAt: "2030-12-05T14:00:00+01:00", endsAt: "2030-12-05T17:00:00+01:00",
                           timezone: "Europe/Berlin", place: EventPlace(address: "Tempelhofer Feld", spaceId: "space-1"))
        XCTAssertNoThrow(try ItemValidation.check(ok, audience: .everyone, invitees: []))
        var noPlace = ok; noPlace.place = nil
        XCTAssertThrowsError(try ItemValidation.check(noPlace, audience: .everyone, invitees: [])) { XCTAssertEqual("\($0)", "address_required") }
        var online = noPlace; online.online = ItemLink(url: "meet.example.org")
        XCTAssertThrowsError(try ItemValidation.check(online, audience: .everyone, invitees: [])) { XCTAssertEqual("\($0)", "online_link_required") }
        online.online = ItemLink(url: "https://meet.example.org/a")
        XCTAssertNoThrow(try ItemValidation.check(online, audience: .everyone, invitees: []))
        XCTAssertThrowsError(try ItemValidation.check(ok, audience: .invited, invitees: [])) { XCTAssertEqual("\($0)", "invites_required") }
        var backwards = ok; backwards.endsAt = "2030-12-05T10:00:00+01:00"
        XCTAssertThrowsError(try ItemValidation.check(backwards, audience: .everyone, invitees: [])) { XCTAssertEqual("\($0)", "invalid_event_time") }
        XCTAssertThrowsError(try ItemValidation.check(ProjectBody(title: "P", text: "", links: [ItemLink(url: "ftp://x")]))) {
            XCTAssertEqual("\($0)", "invalid_link")
        }
    }

    // MARK: Mapping

    func testEventViewsMapLikeTheWeb() throws {
        let item = try XCTUnwrap(ItemViews.event(Self.coreEvent(media: [["index": 0, "mime": "video/mp4", "size": 10, "preview": true]]),
                                                 ownId: "me1", hostPerson: "acct:p2", timeZone: berlin,
                                                 person: { ItemPerson(id: "acct:\($0)", name: $1) }))
        XCTAssertEqual(item.title, "Picnic")
        XCTAssertEqual(item.date, "Thu 5 Dec")
        XCTAssertEqual(item.time, "14:00–17:00")
        XCTAssertEqual(item.address, "Tempelhofer Feld, Berlin")
        XCTAssertEqual(item.venue, "Tempelhofer Feld")
        XCTAssertEqual(item.latitude ?? 0, 52.473, accuracy: 1e-9)
        XCTAssertEqual(item.externalUrl, "https://www.lu.ma/abc")
        XCTAssertEqual(item.audience, .everyone)
        XCTAssertEqual(item.host, "mika_42")
        XCTAssertEqual(item.own, false)
        XCTAssertEqual(item.cover, "video")
        XCTAssertEqual(item.revision, 2)
        XCTAssertEqual(item.rsvp, EventRsvp(going: 3, interested: 1, mine: nil, connectionsGoing: [ItemPerson(id: "acct:p3", name: "noa")]))
        XCTAssertEqual(item.live, true)
        let invited = try XCTUnwrap(ItemViews.event(Self.coreEvent(visibility: "private", audience: "invited", mine: "going"),
                                                    ownId: "me1", hostPerson: "x", person: { ItemPerson(id: $0, name: $1) }))
        XCTAssertEqual(invited.audience, .invited)
        XCTAssertTrue(invited.going)
        let online = try XCTUnwrap(ItemViews.event(Self.coreEvent(place: .null), ownId: nil, hostPerson: "x", person: { ItemPerson(id: $0, name: $1) }))
        XCTAssertNil(online.latitude)
        XCTAssertEqual(online.address, "")
        var hidden = Self.coreEvent()
        hidden["body_access"] = "hidden"
        XCTAssertNil(ItemViews.event(hidden, ownId: nil, hostPerson: "x", person: { ItemPerson(id: $0, name: $1) }))
        let held = try XCTUnwrap(ItemViews.event(Self.coreEvent(author: "me1", status: "held"), ownId: "me1", hostPerson: "me",
                                                 person: { ItemPerson(id: $0, name: $1) }))
        XCTAssertEqual(held.status, "held")
        XCTAssertEqual(held.own, true)
        XCTAssertNil(held.host)
    }

    func testProjectViewsAndBodiesForTheCore() throws {
        let view: JSONValue = ["id": "pr1", "kind": "project", "author": "ari", "author_id": "me1", "body_access": "available",
                               "visibility": "private", "audience_kind": "close",
                               "item": ["title": "Garden", "text": "Raised beds", "links": [["url": "https://example.org", "label": "Plan"]]],
                               "media": [["index": 0, "mime": "image/jpeg", "size": 1, "preview": true]], "labels": [["index": 0, "ai": true]]]
        let project = try XCTUnwrap(ItemViews.project(view, ownId: "me1", memberId: "me"))
        XCTAssertEqual(project.audience, .close)
        XCTAssertEqual(project.own, true)
        XCTAssertEqual(project.links, [ItemLink(url: "https://example.org", label: "Plan")])
        XCTAssertEqual(project.mediaCount, 1)
        XCTAssertEqual(project.ai, true)
        let body = EventBody(title: "Picnic", text: "", startsAt: "a", endsAt: "b", timezone: "UTC", online: ItemLink(url: "https://m.example.org"))
        let json = ItemViews.json(body)
        XCTAssertEqual(json["starts_at"], "a")
        XCTAssertEqual(json["online"]["url"], "https://m.example.org")
        XCTAssertTrue(json["place"].isNull, "nil fields are left out")
        XCTAssertNil(json.object?["place"])
    }

    // MARK: Demo on this device

    func testHiddenAddressesMapToTheAreaCircle() throws {
        let hidden: JSONValue = ["visibility": "attendees", "hidden": true,
                                 "area": ["lat_e6": 52_540_000, "lon_e6": 13_412_000, "radius_m": 500]]
        let event = try XCTUnwrap(ItemViews.event(Self.coreEvent(place: hidden), ownId: nil, hostPerson: "p2", timeZone: berlin,
                                                  person: ItemPerson.init(id:name:)))
        XCTAssertEqual(event.addressHidden, true)
        XCTAssertEqual(event.address, "")
        XCTAssertEqual(event.venue, "")
        XCTAssertEqual(event.area, EventAreaCircle(latitude: 52.54, longitude: 13.412, radiusM: 500))
        XCTAssertEqual(event.latitude, 52.54, "the pin sits on the circle's centre, never the real place")
        XCTAssertEqual(ItemCopy.hiddenAddress(event.rsvp), "The exact address is shown to people who sign up.")
        // An attendee sees the exact place (merged and checked by the core).
        let seen: JSONValue = ["address": "Kastanienallee 12", "label": "Hinterhof", "lat_e6": 52_538_100, "lon_e6": 13_410_200,
                               "visibility": "attendees", "area": ["lat_e6": 52_540_000, "lon_e6": 13_412_000, "radius_m": 500]]
        let attendee = try XCTUnwrap(ItemViews.event(Self.coreEvent(mine: "going", place: seen), ownId: nil, hostPerson: "p2",
                                                     person: ItemPerson.init(id:name:)))
        XCTAssertNil(attendee.addressHidden)
        XCTAssertEqual(attendee.address, "Kastanienallee 12")
        XCTAssertEqual(attendee.latitude, 52.5381)
        // Saving never sends the circle or the hidden flag back.
        let encoded = ItemViews.json(try XCTUnwrap(attendee.body?.place))
        XCTAssertEqual(encoded["visibility"], "attendees")
        XCTAssertEqual(encoded["area"], .null)
        XCTAssertEqual(encoded["hidden"], .null)
    }

    #if DEBUG
    func testSignupsWaitForTheHostAndCheckTheForm() throws {
        var view = Self.coreEvent(mine: "going")
        view["rsvp"]["approval"] = "pending"
        view["rsvp"]["pending"] = 2
        let event = try XCTUnwrap(ItemViews.event(view, ownId: nil, hostPerson: "p2", person: ItemPerson.init(id:name:)))
        XCTAssertEqual(event.rsvp?.approval, .pending)
        XCTAssertEqual(event.rsvp?.pending, 2)
        XCTAssertFalse(event.going, "a sign-up waiting for the host is not going yet")
        XCTAssertEqual(ItemCopy.hiddenAddress(event.rsvp), "You’ll see the exact address once the host accepts your sign-up.")
        XCTAssertEqual(ItemCopy.seeWhoIsComing(pending: 2), "See who’s coming (2 waiting)")
        XCTAssertEqual(ItemCopy.notice(.signup, title: "Picnic"), "Someone asked to join Picnic.")
        XCTAssertEqual(ItemCopy.message("422: answers_required"), "Answer the required questions.")

        let questions = [SignupQuestion(id: "q1", text: "Allergies?", required: true), SignupQuestion(id: "q2", text: "Bringing?", required: false)]
        XCTAssertEqual(ItemValidation.checkAnswers(questions, [:]), "answers_required")
        XCTAssertEqual(ItemValidation.checkAnswers(questions, ["q1": "  "]), "answers_required")
        XCTAssertNil(ItemValidation.checkAnswers(questions, ["q1": "None"]))
        XCTAssertEqual(ItemValidation.checkAnswers(questions, ["q1": String(repeating: "a", count: 1001)]), "answer_too_long")
        XCTAssertEqual(ItemValidation.questionId(questions), "q3")
        XCTAssertEqual(ItemValidation.questionId([SignupQuestion(id: "q2", text: "x", required: true)]), "q3")

        let attendee = try XCTUnwrap(ItemViews.attendee(["id": "p4", "username": "lea", "status": "going", "approval": "pending",
                                                         "answers": ["q1": "None"]], person: ItemPerson.init(id:name:)))
        XCTAssertEqual(attendee, ItemAttendee(id: "p4", name: "lea", status: .going, approval: .pending, answers: ["q1": "None"]))
        let plain = try XCTUnwrap(ItemViews.attendee(["id": "p5", "username": "kim", "status": "going", "approval": "none"],
                                                      person: ItemPerson.init(id:name:)))
        XCTAssertNil(plain.approval)

        var body = EventBody(title: "Party", text: "", startsAt: "2030-12-05T20:00:00+01:00", endsAt: "2030-12-06T02:00:00+01:00",
                             timezone: "Europe/Berlin", place: EventPlace(address: "Kastanienallee 12", visibility: .attendees, spaceId: "space-1"),
                             signup: EventSignup(approval: true, questions: [SignupQuestion(id: "q1", text: " ", required: true)]))
        XCTAssertThrowsError(try ItemValidation.check(body, audience: .everyone, invitees: [])) {
            XCTAssertEqual(($0 as? ItemValidationError)?.code, "question_required")
        }
        body.signup?.questions = questions
        XCTAssertNoThrow(try ItemValidation.check(body, audience: .everyone, invitees: []))
        let json = ItemViews.json(body)
        XCTAssertEqual(json["signup"]["approval"], true)
        XCTAssertEqual(json["signup"]["questions"][0]["required"], true)
        XCTAssertEqual(json["place"]["visibility"], "attendees")

        // The demo: an approval event's sign-up waits; leaving withdraws it.
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.events = []
        let id = try ItemFixtures.saveEvent(body, audience: .everyone, invitees: [], cover: nil, keepCover: false, id: nil, meId: "me", in: &state)
        XCTAssertThrowsError(try ItemFixtures.signup(id, answers: [:], in: &state))
        try ItemFixtures.signup(id, answers: ["q1": "None"], in: &state)
        XCTAssertEqual(state.events[0].rsvp?.approval, .pending)
        XCTAssertEqual(state.events[0].rsvp?.going, 0)
        XCTAssertFalse(state.events[0].going)
        ItemFixtures.rsvp(id, status: nil, in: &state)
        XCTAssertNil(state.events[0].rsvp?.approval)
        XCTAssertEqual(state.events[0].rsvp?.going, 0)
    }

    func testDemoEventsAndProjectsAreSavedInTheState() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.events = []
        state.projects = []
        let body = EventBody(title: " Picnic ", text: "Food", startsAt: "2030-12-05T14:00:00+01:00", endsAt: "2030-12-05T17:00:00+01:00",
                             timezone: "Europe/Berlin", place: EventPlace(address: "Tempelhofer Feld", latE6: 52_473_000, lonE6: 13_401_000, spaceId: "space-1"))
        let id = try ItemFixtures.saveEvent(body, audience: .met, invitees: [], cover: "image", keepCover: false, id: nil, meId: "me", in: &state, timeZone: berlin)
        XCTAssertEqual(state.events.first?.title, "Picnic")
        XCTAssertEqual(state.events.first?.own, true)
        XCTAssertEqual(state.events.first?.cover, "image")
        XCTAssertEqual(state.events.first?.revision, 0)
        ItemFixtures.rsvp(id, status: .going, in: &state)
        XCTAssertEqual(state.events.first?.rsvp?.going, 1)
        ItemFixtures.rsvp(id, status: .interested, in: &state)
        XCTAssertEqual(state.events.first?.rsvp, EventRsvp(going: 0, interested: 1, mine: .interested))
        var edited = body; edited.title = "Picnic, moved"
        try ItemFixtures.saveEvent(edited, audience: .met, invitees: [], cover: nil, keepCover: true, id: id, meId: "me", in: &state)
        XCTAssertEqual(state.events.count, 1)
        XCTAssertEqual(state.events.first?.revision, 1)
        XCTAssertEqual(state.events.first?.cover, "image")
        let ics = ItemFixtures.ics(state.events[0])
        XCTAssertTrue(ics.contains("DTSTART:20301205T130000Z"))
        XCTAssertTrue(ics.contains("SUMMARY:Picnic\\, moved"))
        XCTAssertEqual(ItemFixtures.fileName("Picnic, moved!"), "picnic-moved.ics")
        var noPlace = body; noPlace.place = nil
        XCTAssertThrowsError(try ItemFixtures.saveEvent(noPlace, audience: .everyone, invitees: [], cover: nil, keepCover: false, id: nil, meId: "me", in: &state))
        try ItemFixtures.saveProject(ProjectBody(title: "Garden", text: ""), audience: .everyone, mediaCount: 2, id: nil, meId: "me", in: &state)
        XCTAssertEqual(state.projects.first?.mediaCount, 2)
        XCTAssertEqual(state.projects.first?.memberIds, ["me"])
        // Live items never reach the demo JSON.
        state.events[0].live = true
        XCTAssertTrue(LiveMirror.persistable(state).events.isEmpty)
    }
    #endif
}

@MainActor
final class ItemsLiveTests: XCTestCase {
    static func coreEvent(_ id: String = "ev1", media: [JSONValue] = []) -> JSONValue { ItemsTests.coreEvent(id, media: media) }

    // MARK: Live ops

    func signedIn(_ bridge: FakeBridge) async throws -> LiveSession {
        let defaults = UserDefaults(suiteName: "ItemsTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        for _ in 0..<2000 where session.posts == nil { try await Task.sleep(nanoseconds: 1_000_000) }
        return session
    }

    func testLiveEventsRsvpNoticesAndCalendar() async throws {
        let bridge = FakeBridge()
        bridge.items = [Self.coreEvent(media: [["index": 0, "mime": "image/jpeg", "size": 10, "preview": true]])]
        let live = try await signedIn(bridge)
        try await live.refreshEvents(interests: ["picnics", "climbing"])
        XCTAssertEqual(bridge.args(of: "events")?["interests"], "picnics,climbing")
        XCTAssertEqual(live.events?.map(\.title), ["Picnic"])
        XCTAssertEqual(live.postMediaItems["ev1"]?.count, 1, "the cover loads like post media")
        XCTAssertEqual(live.events?.first?.rsvp?.connectionsGoing.first?.id, "acct:p3")

        try await live.rsvp("ev1", status: .going)
        XCTAssertEqual(bridge.args(of: "event_rsvp")?["status"], "going")
        XCTAssertEqual(live.events?.first?.going, true)
        XCTAssertEqual(live.events?.first?.rsvp?.going, 1)
        try await live.rsvp("ev1", status: nil)
        XCTAssertEqual(bridge.ops().last, "event_leave")

        let attendees = try await live.attendees("ev1")
        XCTAssertEqual(attendees, [ItemAttendee(id: "acct:p2", name: "mika_42", status: .going)])
        let calendar = try await live.eventCalendar("ev1")
        XCTAssertEqual(calendar.filename, "picnic.ics")

        bridge.itemNotices = [["id": "n1", "post_id": "ev1", "kind": "changed", "title": .null, "seen": false],
                              ["id": "n2", "post_id": "ev9", "kind": "cancelled", "title": "Book swap", "seen": true]]
        let notices = try await live.itemNotices()
        XCTAssertEqual(notices, [ItemNotice(id: "n1", postId: "ev1", kind: .changed), ItemNotice(id: "n2", postId: "ev9", kind: .cancelled, title: "Book swap", seen: true)])
        try await live.itemNoticesSeen(["n1"])
        XCTAssertEqual(bridge.args(of: "item_notices_seen")?["ids"], ["n1"])

        try await live.reportItem("ev1", reason: "spam", note: "")
        XCTAssertEqual(bridge.args(of: "report")?["kind"], "post")
        XCTAssertTrue(live.events?.isEmpty ?? false, "a reported event is hidden for the reporter")
    }

    func testLiveSignupSendsAnswersAndTheHostDecides() async throws {
        let bridge = FakeBridge()
        bridge.items = [Self.coreEvent()]
        bridge.rsvpResult = ["going": 3, "interested": 1, "mine": "going", "approval": "pending", "connections_going": []]
        bridge.attendeeList = [["id": "p4", "username": "lea", "status": "going", "approval": "pending", "answers": ["q1": "None"]]]
        let live = try await signedIn(bridge)
        try await live.refreshEvents()
        try await live.signup("ev1", answers: ["q1": "None"])
        XCTAssertEqual(bridge.args(of: "event_signup")?["answers"], ["q1": "None"])
        XCTAssertEqual(live.events?.first?.rsvp?.approval, .pending)
        XCTAssertEqual(live.events?.first?.going, false)
        let list = try await live.attendees("ev1")
        XCTAssertEqual(list.first?.approval, .pending)
        XCTAssertEqual(list.first?.answers, ["q1": "None"])
        try await live.decideSignup("ev1", person: try XCTUnwrap(list.first?.id), accepted: true)
        XCTAssertEqual(bridge.args(of: "event_decide")?["account"], "p4")
        XCTAssertEqual(bridge.args(of: "event_decide")?["decision"], "accepted")
    }

    func testAGuestJoinsAfterTheDeviceIsRegistered() async throws {
        let bridge = FakeBridge()
        bridge.items = [Self.coreEvent()]
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "ItemsTests-\(UUID().uuidString)")!)
        store.accept(name: "robin")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let live = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await live.connectDevice(.event)
        XCTAssertEqual(live.phase, .guest)
        try await live.rsvp("ev1", status: .going)
        XCTAssertEqual(bridge.args(of: "event_rsvp")?["status"], "going")
        XCTAssertLessThan(try XCTUnwrap(bridge.ops().firstIndex(of: "guest_connect")), try XCTUnwrap(bridge.ops().firstIndex(of: "event_rsvp")))
        do {
            try await live.rsvp("ev1", status: .interested)
            XCTFail("the star is kept in an account")
        } catch { XCTAssertEqual(CoreErrors.code(error), CoreError.accountRequired.code) }
    }

    func testTheHostDecidesAboutEveryoneOnTheList() async throws {
        let bridge = FakeBridge()
        bridge.items = [Self.coreEvent()]
        bridge.attendeeList = [
            ["id": "g1", "username": "robin", "status": "going", "approval": "pending", "guest": true, "updated_at": "2027-01-01T10:00:00Z"],
            ["id": "g2", "username": "elif", "status": "going", "approval": "pending", "guest": true, "updated_at": "2027-01-01T10:05:00Z"],
            ["id": "p4", "username": "lea", "status": "going", "approval": "accepted"],
        ]
        let live = try await signedIn(bridge)
        try await live.refreshEvents()
        let waiting = HostRequestsList.waiting(try await live.attendees("ev1"))
        XCTAssertEqual(waiting.map(\.name), ["elif", "robin"], "only those who wait, latest first")
        XCTAssertEqual(HostRequestsList.title(waiting), "2 guests want to join")
        try await live.decideSignups("ev1", people: waiting.map(\.id), accepted: false, who: .plus)
        let args = try XCTUnwrap(bridge.args(of: "event_decide_all"))
        XCTAssertEqual(args["accounts"], ["g2", "g1"], "exactly the people on the list")
        XCTAssertEqual(args["decision"], "declined")
        XCTAssertEqual(args["who"], "plus")
        _ = try await live.eventJoining("ev1", who: .plus)
        XCTAssertEqual(bridge.args(of: "event_joining")?["who"], "plus")
        XCTAssertEqual(ItemViews.json(EventBody(title: "A", text: "", startsAt: "", endsAt: "", timezone: "", whoCanJoin: .plus))["who_can_join"], "plus")
    }

    func testSavingAnInvitedEventSendsTheCoreArgs() async throws {
        let bridge = FakeBridge()
        let live = try await signedIn(bridge)
        let body = EventBody(title: "Surprise", text: "", startsAt: "2030-12-05T14:00:00+01:00", endsAt: "2030-12-05T17:00:00+01:00",
                             timezone: "Europe/Berlin", place: EventPlace(address: "Somewhere 1", spaceId: "space-1"))
        let outcome = try await live.saveEvent(body, audience: .invited, invitees: ["acct:p2"], media: [.keep(0)], id: nil)
        XCTAssertEqual(outcome, ItemSaveOutcome(id: "ev1", status: "published", reason: nil))
        let args = try XCTUnwrap(bridge.args(of: "item_create"))
        XCTAssertEqual(args["kind"], "event")
        XCTAssertEqual(args["audience"], "invited")
        XCTAssertEqual(args["invitees"], ["p2"], "account ids, not the app's person ids")
        XCTAssertEqual(args["media"], [["keep": 0]])
        XCTAssertEqual(args["item"]["place"]["address"], "Somewhere 1")
        XCTAssertTrue(bridge.ops().contains("events"), "the list reloads after saving")

        bridge.itemResult = ["id": "ev1", "status": "blocked", "moderation": ["reason": "It looks like a threat."]]
        let blocked = try await live.saveEvent(body, audience: .everyone, invitees: ["acct:p2"], media: [], id: "ev1")
        XCTAssertTrue(blocked.blocked)
        XCTAssertEqual(blocked.reason, "It looks like a threat.")
        let update = try XCTUnwrap(bridge.args(of: "item_update"))
        XCTAssertEqual(update["id"], "ev1")
        XCTAssertEqual(update["invitees"], [], "only invited events send invitees")

        bridge.projectItems = [["id": "pr1", "author": "ari", "author_id": "me1", "body_access": "available", "visibility": "public",
                                "item": ["title": "Garden", "text": ""]]]
        let projects = try await live.projects(of: "me")
        XCTAssertEqual(projects.map(\.title), ["Garden"])
        XCTAssertEqual(bridge.args(of: "author_items")?["kind"], "project")
        try await live.deleteItem("pr1")
        XCTAssertEqual(live.projects["me"], [])
    }

    /// Own projects: a met-only project with a photo is created, the own list reloads with it
    /// (audience, AI label), and a project page opened by its link is fetched by id; one that
    /// isn't shared with this account is not available (web tests/real/projects.spec.ts).
    func testProjectsSaveReloadTheOwnListAndOpenByLink() async throws {
        let bridge = FakeBridge()
        let live = try await signedIn(bridge)
        bridge.itemResult = ["id": "pr2", "status": "published"]
        bridge.projectItems = [["id": "pr2", "kind": "project", "author": "ari", "author_id": "me1", "body_access": "available",
                                "visibility": "private", "audience_kind": "met", "labels": [["index": 0, "ai": true]],
                                "item": ["title": "Repair corner", "text": "Lamps"]]]
        let outcome = try await live.saveProject(ProjectBody(title: "Repair corner", text: "Lamps"), audience: .met, media: [.keep(0)], id: nil)
        XCTAssertEqual(outcome.id, "pr2")
        let args = try XCTUnwrap(bridge.args(of: "item_create"))
        XCTAssertEqual(args["kind"], "project")
        XCTAssertEqual(args["audience"], "met")
        XCTAssertEqual(bridge.args(of: "author_items")?["id"], "me", "the own Projects tab reloads after saving")
        let mine = try XCTUnwrap(live.projects["me"]?.first)
        XCTAssertEqual(mine.title, "Repair corner")
        XCTAssertEqual(mine.audience, .met)
        XCTAssertEqual(mine.own, true)
        XCTAssertEqual(mine.ai, true)

        bridge.items = [["id": "pr9", "kind": "project", "author": "mika_42", "author_id": "p2", "body_access": "available",
                         "visibility": "public", "item": ["title": "Seed library", "text": ""]]]
        let opened = try await live.project("pr9")
        XCTAssertEqual(opened?.title, "Seed library")
        XCTAssertEqual(opened?.own, false)
        XCTAssertEqual(bridge.args(of: "item_get")?["id"], "pr9")
        XCTAssertEqual(live.projects[LiveSession.openedKey]?.map(\.id), ["pr9"])
        let missing = try await live.project("pr404")
        XCTAssertNil(missing, "not shared with this account: not available")
    }
}
