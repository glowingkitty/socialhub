// Your own About me edited in place (OwnAbout.swift): public links, keep-only-sent-keys public
// profile changes, the serialized merge of private-profile saves, the demo copy, and other
// people's About me text and "From" line.
//
// Web counterparts: frontend/tests/flows/own-about.spec.ts, frontend/tests/real/own-about.spec.ts
import XCTest
@testable import SocialHubKit

final class OwnAboutTests: XCTestCase {
    func testPublicLinksMapFromTheServerAndSkipUnknownPlatforms() {
        let links = PublicLink.list([["platform": "instagram", "raw": "ari.bikes", "href": "https://instagram.com/ari.bikes", "label": "@ari.bikes"],
                                     ["platform": "myspace", "raw": "x"],
                                     ["platform": "email", "raw": "ari@example.org", "href": "mailto:ari@example.org", "label": .null]])
        XCTAssertEqual(links.map(\.platform), [.instagram, .email])
        XCTAssertEqual(links[0].name, "Instagram @ari.bikes")
        XCTAssertNil(links[1].label)
        XCTAssertEqual(links[1].json, ["platform": "email", "raw": "ari@example.org", "href": "mailto:ari@example.org"])
        let decoded = try? JSONDecoder().decode([PublicLink].self, from: JSONEncoder().encode(links))
        XCTAssertEqual(decoded, links)
    }

    func testOnlySafeLinksOpen() {
        XCTAssertEqual(PublicLink.safe("https://t.me/ari"), "https://t.me/ari")
        XCTAssertEqual(PublicLink.safe("tel:+491701234567"), "tel:+491701234567")
        XCTAssertEqual(PublicLink.safe("sgnl://signal.me/#p/+49"), "sgnl://signal.me/#p/+49")
        XCTAssertNil(PublicLink.safe("javascript:alert(1)"))
        XCTAssertNil(PublicLink.safe("ftp://example.org"))
        XCTAssertNil(PublicLink.safe(nil))
    }

    func testAPublicChangeSendsOnlyItsKeys() {
        XCTAssertEqual(PublicProfileChange.about("  I build bikes.\n ").args, ["about": "I build bikes."])
        XCTAssertEqual(PublicProfileChange.about("").args, ["about": .null])
        XCTAssertEqual(PublicProfileChange.name("Ari").args, ["name": "Ari"])
        XCTAssertEqual(PublicProfileChange.city("Berlin", point: GeoPoint(latitude: 52.52, longitude: 13.405)).args,
                       ["city": "Berlin", "city_point": [.number(52.52), .number(13.405)]])
        XCTAssertEqual(PublicProfileChange.city("", point: GeoPoint(latitude: 1, longitude: 2)).args, ["city": .null, "city_point": .null])
        XCTAssertEqual(PublicProfileChange.links([]).args, ["links": []])
        let stored: JSONValue = ["name": "Ari", "city": "Berlin", "city_point": .null, "about": .null, "links": []]
        XCTAssertEqual(PublicProfileChange.about("Hi").applied(to: stored),
                       ["name": "Ari", "city": "Berlin", "city_point": .null, "about": "Hi", "links": []])
    }

    func testOwnPublicProfileReadsAboutAndLinks() {
        let own = OwnPublicProfile(["name": "Ari", "city": .null, "city_point": .null, "about": "Say hi!",
                                    "links": [["platform": "telegram", "raw": "@ari", "href": "https://t.me/ari", "label": "@ari"]]])
        XCTAssertEqual(own.about, "Say hi!")
        XCTAssertEqual(own.links.map(\.href), ["https://t.me/ari"])
        XCTAssertNil(OwnPublicProfile(["about": ""]).about)
        XCTAssertEqual(OwnPublicProfile([:]).links, [])
    }

    func testPrivateFieldsKeepEverythingElse() {
        let shared: JSONValue = ["name": "Ari", "accounts": [], "interests": ["cycling"]]
        let noted = OwnAbout.withNote(shared, " Bread and bikes. ")
        XCTAssertEqual(noted["note"], "Bread and bikes.")
        XCTAssertEqual(noted["interests"], ["cycling"])
        XCTAssertEqual(OwnAbout.withNote(noted, "")["note"], .null)
        let city = OwnAbout.withHomeCity(noted, "Berlin, Germany", point: GeoPoint(latitude: 52.52, longitude: 13.405))
        XCTAssertEqual(city["home_city"], ["name": "Berlin, Germany", "lat_e6": 52_520_000, "lon_e6": 13_405_000])
        XCTAssertEqual(OwnAbout.homeCity(city), "Berlin, Germany")
        XCTAssertEqual(OwnAbout.note(city), "Bread and bikes.")
        XCTAssertEqual(OwnAbout.withHomeCity(city, " ", point: nil)["home_city"], .null)
        XCTAssertEqual(OwnAbout.cleaned("  Hello   \nworld\t \n\n"), "Hello\nworld")
    }

    func testFieldErrorsAreFriendly() {
        XCTAssertEqual(OwnAbout.errorText(CoreError("422: about_guidelines")),
                       "This text can’t be public: it breaks the community guidelines. Change it or keep it for people you’ve met.")
        XCTAssertEqual(OwnAbout.errorText(CoreError("503: about_check_unavailable")),
                       "Public text can’t be checked right now, so it wasn’t saved. Try again later.")
        XCTAssertEqual(OwnAbout.errorText(CoreError("too_many_public_links")), "You can show up to 8 ways to reach you publicly.")
        XCTAssertEqual(OwnAbout.errorText(CoreError("private_profile_too_large")), "That’s too much text for your profile. Shorten it a little.")
        XCTAssertEqual(OwnAbout.errorText(OwnAbout.Problem("Add your name.")), "Add your name.")
        XCTAssertEqual(OwnAbout.errorText(CoreError("500: boom")), "Couldn’t save. Try again.")
    }

    // MARK: Ways to reach you

    private func entry(_ id: String, _ field: PrivateMessengers.Field, _ value: String, _ href: String?) -> PrivateMessengers.Entry {
        PrivateMessengers.Entry(id: id, field: field, value: value, href: href)
    }

    func testPublicLinkOfAnEntry() {
        let link = OwnAbout.publicLink(entry("a", .bluesky, "ari.bsky.social", "https://bsky.app/profile/ari.bsky.social"))
        XCTAssertEqual(link, PublicLink(platform: .link, raw: "ari.bsky.social", href: "https://bsky.app/profile/ari.bsky.social",
                                        label: "ari.bsky.social"))
        XCTAssertEqual(OwnAbout.publicLink(entry("p", .phone, "+49 170", "tel:+49170")).platform, .phone)
    }

    func testThePublicListFollowsTheSavedEntry() {
        let telegram = entry("t", .telegram, "@ari", "https://t.me/ari")
        let phone = entry("phone", .phone, "+49 170", "tel:+49170")
        let current = [OwnAbout.publicLink(telegram)]
        XCTAssertTrue(OwnAbout.isPublic(telegram, links: current))
        XCTAssertFalse(OwnAbout.isPublic(phone, links: current))

        // A new entry marked "Show to everyone" joins; the others keep their state.
        let insta = entry("i", .instagram, "ari.bikes", "https://www.instagram.com/ari.bikes/")
        let added = OwnAbout.publicLinks(before: [telegram, phone], after: [telegram, phone, insta], replacing: nil, publish: true, current: current)
        XCTAssertEqual(added.map(\.platform), [.telegram, .instagram])

        // Editing the Telegram entry with the toggle off takes it off the public profile.
        let off = OwnAbout.publicLinks(before: [telegram, phone], after: [telegram, phone], replacing: "t", publish: false, current: current)
        XCTAssertEqual(off, [])

        // A changed value (new link) replaces the old public one.
        let renamed = entry("t", .telegram, "@ari_b", "https://t.me/ari_b")
        let moved = OwnAbout.publicLinks(before: [telegram, phone], after: [renamed, phone], replacing: "t", publish: true, current: current)
        XCTAssertEqual(moved.map(\.href), ["https://t.me/ari_b"])

        // Removing an entry drops its public link.
        XCTAssertEqual(OwnAbout.publicLinks(before: [telegram, phone], after: [phone], replacing: nil, publish: nil, current: current), [])
    }

    // MARK: The audience switch (one switch at the top of own About me)

    func testTheSwitchSaysWhoReadsItAndGuestsHaveOnlyThePrivateVersion() {
        XCTAssertEqual(OwnAboutAudience.met.label, "People you’ve met")
        XCTAssertEqual(OwnAboutAudience.everyone.label, "Everyone")
        XCTAssertEqual(OwnAboutAudience.met.identifier, "about-audience-met")
        XCTAssertEqual(OwnAboutAudience.everyone.identifier, "about-audience-public")
        XCTAssertEqual(OwnAbout.audienceNote(.met, account: true), "End-to-end encrypted. Only people you’ve met can read it.")
        XCTAssertEqual(OwnAbout.audienceNote(.everyone, account: true),
                       "Shown on your public profile. Checked against the community guidelines.")
        XCTAssertEqual(OwnAbout.audienceNote(.everyone, account: false), "End-to-end encrypted. Only people you meet can read it.")
        XCTAssertEqual(OwnAbout.audience(.everyone, account: false), .met)
        XCTAssertEqual(OwnAbout.audience(.everyone, account: true), .everyone)
    }

    func testEachTabShowsItsWaysToReachYou() {
        let telegram = entry("t", .telegram, "@ari", "https://t.me/ari")
        let phone = entry("phone", .phone, "+49 170", "tel:+49170")
        let links = [OwnAbout.publicLink(telegram)]
        XCTAssertEqual(OwnAbout.entries([telegram, phone], links: links, audience: .met).map(\.id), ["t", "phone"])
        XCTAssertEqual(OwnAbout.entries([telegram, phone], links: links, audience: .everyone).map(\.id), ["t"])
        XCTAssertEqual(OwnAbout.publishable([telegram, phone], links: links).map(\.id), ["phone"])
        XCTAssertEqual(OwnAbout.showExistingLabel(phone), "Show Phone +49 170 to everyone")
        XCTAssertEqual(OwnAbout.hideFromEveryone(telegram), "Hide Telegram @ari from everyone")

        // Showing an existing one adds its link once; hiding takes only that one off.
        let shown = OwnAbout.linksShowing(phone, current: links)
        XCTAssertEqual(shown.map(\.platform), [.telegram, .phone])
        XCTAssertEqual(OwnAbout.linksShowing(telegram, current: links), links)
        XCTAssertEqual(OwnAbout.linksHiding(telegram, current: shown).map(\.platform), [.phone])

        // Saving: always public on Everyone; on the met tab new stays private, edits keep it.
        XCTAssertTrue(OwnAbout.publishOnSave(.everyone, replacing: nil, links: links))
        XCTAssertFalse(OwnAbout.publishOnSave(.met, replacing: nil, links: links))
        XCTAssertTrue(OwnAbout.publishOnSave(.met, replacing: telegram, links: links))
        XCTAssertFalse(OwnAbout.publishOnSave(.met, replacing: phone, links: links))

        // Hints only when the tab has none.
        XCTAssertEqual(OwnAbout.messengersHint(.met, empty: true), "Add how people you’ve met can reach you.")
        XCTAssertEqual(OwnAbout.messengersHint(.everyone, empty: true), "Add a link everyone can see on your public profile.")
        XCTAssertEqual(OwnAbout.messengersHint(.everyone, empty: false), "")
    }

    func testTheEveryoneTabReordersOnlyPublicCardsAndKeepsPrivateOnesInPlace() {
        func card(_ id: String, _ visibility: StoryVisibility) -> StoryItem {
            StoryItem(id: id, visibility: visibility, content: .prompt(prompt: "p", answer: id))
        }
        let items = [card("m1", .met), card("p1", .everyone), card("m2", .met), card("p2", .everyone), card("p3", .everyone)]
        XCTAssertEqual(OwnAbout.story(items, audience: .met).map(\.id), ["m1", "p1", "m2", "p2", "p3"])
        XCTAssertEqual(OwnAbout.story(items, audience: .everyone).map(\.id), ["p1", "p2", "p3"])
        XCTAssertEqual(OwnAbout.moveStory(items, audience: .everyone, from: 2, to: 0).map(\.id), ["m1", "p3", "m2", "p1", "p2"])
        XCTAssertEqual(OwnAbout.moveStory(items, audience: .met, from: 0, to: 1).map(\.id), ["p1", "m1", "m2", "p2", "p3"])
        XCTAssertEqual(OwnAboutAudience.everyone.storyVisibility, .everyone)
        XCTAssertEqual(OwnAboutAudience.met.storyVisibility, .met)
    }

    // MARK: Other people's About me

    private func person(about: String = "Demo bio", publicAbout: String? = nil, privateAbout: String? = nil,
                        homeCity: String? = "Hamburg", privateHomeCity: String? = nil, directory: Bool? = nil) -> Person {
        var person = Person.live(id: "acct:a1", name: "Lena Berg", handle: "lena")
        person.about = about
        person.publicAbout = publicAbout
        person.privateAbout = privateAbout
        person.homeCity = homeCity
        person.privateHomeCity = privateHomeCity
        person.publicDirectory = directory
        return person
    }

    func testConnectionsSeeThePrivateTextStrangersThePublicOne() {
        let both = person(about: "", publicAbout: "For everyone", privateAbout: "For friends")
        XCTAssertEqual(OwnAbout.text(both, connected: true), "For friends")
        XCTAssertEqual(OwnAbout.text(both, connected: false), "For everyone")
        XCTAssertEqual(OwnAbout.text(person(about: "", publicAbout: "For everyone"), connected: true), "For everyone")
        XCTAssertEqual(OwnAbout.text(person(), connected: false), "Demo bio", "demo sample people keep their bio")
        XCTAssertEqual(OwnAbout.text(person(directory: true), connected: false), "", "listed accounts: only the public text")
        XCTAssertEqual(OwnAbout.empty(firstName: "Lena", own: false), "Lena hasn’t written anything yet.")
        XCTAssertEqual(OwnAbout.empty(firstName: "Alex", own: true), "Nothing here yet.")
    }

    func testTheFromLineHasOnlyACity() {
        let met = person(privateHomeCity: "Leipzig")
        XCTAssertEqual(OwnAbout.city(met, connected: true), "Leipzig")
        XCTAssertEqual(OwnAbout.city(met, connected: false), "Hamburg")
        XCTAssertEqual(OwnAbout.fromLine(city: "Hamburg", country: "Germany"), "From Hamburg, Germany")
        XCTAssertEqual(OwnAbout.fromLine(city: "Leipzig, Germany", country: "Germany"), "From Leipzig, Germany")
        XCTAssertNil(OwnAbout.fromLine(city: "", country: "Germany"))
        XCTAssertEqual(OwnAbout.city(person(homeCity: nil), connected: false), "")
    }

    func testDirectoryPersonCarriesAboutAndLinks() throws {
        let data = Data(#"{"id":"a1","username":"mika_42","name":"Mika","city":"Berlin","message_requests":true,"about":"Hi there","links":[{"platform":"signal","raw":"mika.01","href":null,"label":"mika.01"}]}"#.utf8)
        let entry = try PublicDirectory.decodePerson(data)
        XCTAssertEqual(entry.about, "Hi there")
        XCTAssertEqual(entry.links?.first?.platform, .signal)
        let card = PublicDirectory.person(entry, api: nil, signedIn: true)
        XCTAssertEqual(card.publicAbout, "Hi there")
        XCTAssertEqual(card.publicLinks?.count, 1)
        let listed = try PublicDirectory.decodePerson(Data(#"{"id":"a2","username":"lu","name":"Lu","message_requests":true}"#.utf8))
        XCTAssertNil(PublicDirectory.person(listed, api: nil).publicLinks, "directory pages carry no about text or links")
    }

    func testDemoCopyStartsFromTheDemoPersonAndUpdatesIt() {
        var me = Person.live(id: "me", name: "Alex", handle: "alex")
        me.about = "Maker."
        me.homeCity = "Berlin"
        var own = DemoOwnProfile(me: me)
        XCTAssertEqual(own.shared["note"], "Maker.")
        XCTAssertEqual(own.publicFields["city"], "Berlin")
        own.shared = OwnAbout.withNote(own.shared, "New text")
        own.publicFields = PublicProfileChange.about("Public text").applied(to: own.publicFields)
        own.apply(to: &me)
        XCTAssertEqual(me.about, "New text")
        XCTAssertEqual(me.privateAbout, "New text")
        XCTAssertEqual(me.publicAbout, "Public text")
        XCTAssertEqual(me.privateHomeCity, "Berlin")
    }
}

@MainActor
final class OwnProfileStoreTests: XCTestCase {
    /// Two fields saved at once both land: each save reads the profile the previous one wrote.
    func testSavesAreSerializedAndMerged() async throws {
        var stored: JSONValue = ["name": "Ari"]
        var writes = 0
        let store = OwnProfileStore(
            shared: {
                await Task.yield()
                return stored
            },
            setShared: { next in
                await Task.yield()
                writes += 1
                stored = next
                return next
            },
            setPrivateName: { _ in })
        async let note = store.updateShared { OwnAbout.withNote($0, "About") }
        async let city = store.updateShared { OwnAbout.withHomeCity($0, "Berlin", point: nil) }
        _ = try await (note, city)
        XCTAssertEqual(writes, 2)
        XCTAssertEqual(stored["note"], "About")
        XCTAssertEqual(stored["home_city"]["name"], "Berlin")
        XCTAssertEqual(stored["name"], "Ari")
        XCTAssertFalse(store.account)
        do {
            _ = try await store.updatePublic(.about("x"))
            XCTFail("guests have no public profile")
        } catch {}
    }

    /// A failed save doesn't block the next one.
    func testAFailedSaveLetsTheNextRun() async throws {
        var stored: JSONValue = [:]
        let store = OwnProfileStore(shared: { stored }, setShared: { next in
            if next["note"] == "bad" { throw CoreError("private_profile_too_large") }
            stored = next
            return next
        }, setPrivateName: { _ in })
        do { try await store.updateShared { OwnAbout.withNote($0, "bad") } } catch {
            XCTAssertEqual(OwnAbout.errorText(error), "That’s too much text for your profile. Shorten it a little.")
        }
        try await store.updateShared { OwnAbout.withNote($0, "good") }
        XCTAssertEqual(stored["note"], "good")
    }

    /// Accounts: `public_profile_set` gets only the changed keys, the server keeps the rest; the
    /// private profile's note and home city show on your own profile and a connection's.
    func testLiveStoreSendsOnlyChangedPublicKeys() async throws {
        let bridge = FakeBridge()
        let defaults = UserDefaults(suiteName: "OwnAboutTests-\(UUID().uuidString)")!
        let profiles = LocalProfileStore(defaults: defaults)
        profiles.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: profiles, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.ownPublicProfile = ["name": "Ari", "city": "Berlin", "city_point": [.number(52.52), .number(13.4)], "username": "ari_b"]

        let store = session.ownProfileStore
        XCTAssertTrue(store.account)
        let saved = try await store.updatePublic(.about("I build bikes."))
        XCTAssertEqual(bridge.args(of: "public_profile_set"), ["about": "I build bikes."])
        XCTAssertEqual(saved.about, "I build bikes.")
        XCTAssertEqual(saved.name, "Ari", "the name was not sent and stays")
        XCTAssertEqual(saved.city, "Berlin")

        let link = PublicLink(platform: .telegram, raw: "@ari", href: "https://t.me/ari", label: "@ari")
        let linked = try await store.updatePublic(.links([link]))
        XCTAssertEqual(bridge.args(of: "public_profile_set"), ["links": [link.json]])
        XCTAssertEqual(linked.links, [link])
        XCTAssertEqual(linked.about, "I build bikes.")

        try await store.updateShared { OwnAbout.withHomeCity(OwnAbout.withNote($0, "Hello friends"), "Berlin", point: nil) }
        XCTAssertEqual(session.ownPrivateAbout, "Hello friends")
        XCTAssertEqual(session.ownPrivateHomeCity, "Berlin")
        XCTAssertEqual(bridge.args(of: "profile_shared_set")?["shared"]["note"], "Hello friends")
    }

    // MARK: A field while it is edited (AboutDraft)

    func testAnUntouchedFieldFollowsALateValueAndSavesNothing() {
        var draft = AboutDraft()
        draft.begin("")
        XCTAssertNil(draft.change(from: ""))
        draft.follow("Robin Example")
        XCTAssertEqual(draft.text, "Robin Example")
        // The text field reports the text it was given.
        draft.enter("Robin Example")
        XCTAssertFalse(draft.typed)
        XCTAssertNil(draft.change(from: "Robin Example"))
        // Even before the late value was taken over, the empty text is never saved over it.
        draft.begin("")
        XCTAssertNil(draft.change(from: "Robin Example"))
    }

    func testTypedTextIsKeptAndSavedWhenTheValueArrivesLate() {
        var draft = AboutDraft()
        draft.begin("")
        draft.enter("Robin Typed  ")
        draft.follow("Robin Example")
        XCTAssertEqual(draft.text, "Robin Typed  ")
        XCTAssertEqual(draft.change(from: "Robin Example"), "Robin Typed")
        // Emptying the field by hand clears the value.
        draft.begin("Robin Example")
        draft.enter("")
        XCTAssertEqual(draft.change(from: "Robin Example"), "")
        // Typing back what is saved needs no save; editing again starts untouched.
        draft.enter("Robin Example")
        XCTAssertNil(draft.change(from: "Robin Example"))
        draft.begin("Robin Example")
        XCTAssertFalse(draft.typed)
    }

    func testAPickedCityCountsLikeTyping() {
        var draft = AboutDraft()
        draft.begin("")
        draft.pick("Berlin, Germany")
        draft.follow("Hamburg, Germany")
        XCTAssertEqual(draft.change(from: "Hamburg, Germany"), "Berlin, Germany")
    }
}
