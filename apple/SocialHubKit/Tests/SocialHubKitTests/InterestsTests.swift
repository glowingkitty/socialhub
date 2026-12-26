// Interests (docs/specs/interests.md): the same cases as the web's unit spec, plus the live core
// ops (check, save, own and peers' interests) against the fake core and the filter counts.
// They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/unit/interests.spec.ts, frontend/src/lib/interests.ts,
// frontend/src/lib/backend/real.ts (interests), frontend/tests/real/interests.spec.ts
import XCTest
@testable import SocialHubKit

final class InterestsTests: XCTestCase {
    override func setUpWithError() throws {
        // Decoding the fixtures installs the exported catalog.
        _ = try SocialHubKitTests.fixtures()
    }

    private func person(_ id: String, connected: Bool = false, closeFriend: Bool? = nil, interests: [String] = [],
                        privateInterests: [String]? = nil, currentCity: String? = nil, homeCity: String? = nil) -> Person {
        var person = Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
                            connected: connected, following: false, mutual: 0, interests: interests,
                            currentCity: currentCity, homeCity: homeCity, country: nil, closeFriend: closeFriend,
                            privateName: nil, contacts: nil, homeAddress: nil, meetingPlace: nil)
        person.privateInterests = privateInterests
        return person
    }

    func testTheCatalogIsWellFormed() {
        let catalog = Interests.catalog
        let ids = catalog.interests.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        let pattern = try! NSRegularExpression(pattern: "^[a-z0-9_]{2,40}$")
        for id in ids { XCTAssertNotNil(pattern.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)), id) }
        let categories = Set(catalog.categories.map(\.id))
        for entry in catalog.interests { XCTAssertTrue(categories.contains(entry.category), entry.id) }
        XCTAssertGreaterThanOrEqual(ids.count, 300)
        for entry in catalog.interests { XCTAssertFalse((entry.label["en"] ?? "").isEmpty, entry.id) }
    }

    func testSearchFindsLabelsAndSynonyms() {
        XCTAssertEqual(Interests.search("bouldering").first, InterestMatch(id: "climbing", via: "bouldering"))
        XCTAssertEqual(Interests.search("Climbing").first, InterestMatch(id: "climbing"))
        XCTAssertEqual(Interests.search("BOULDER").first?.id, "climbing")
        XCTAssertEqual(Interests.search("coding").first, InterestMatch(id: "programming", via: "coding"))
        XCTAssertEqual(Interests.search("soccer").first?.id, "football")
        XCTAssertEqual(Interests.search(""), [])
        XCTAssertEqual(Interests.search("zzzzqq"), [])
        // Labels rank before synonyms of the same kind of match.
        XCTAssertEqual(Interests.search("run").first?.id, "running")
    }

    func testTypedCuratedTextBecomesThatInterest() {
        XCTAssertEqual(Interests.curatedFor("  Bouldering "), "climbing")
        XCTAssertEqual(Interests.curatedFor("Woodworking"), "woodworking")
        XCTAssertNil(Interests.curatedFor("Sourdough baking"))
        XCTAssertEqual(Interests.fold("Café  Crème"), "cafe creme")
    }

    func testCustomTagRulesAndTheLimitOfFive() {
        XCTAssertTrue(Interests.tagProblem("a").contains("at least 2"))
        XCTAssertTrue(Interests.tagProblem(String(repeating: "x", count: 41)).contains("at most 40"))
        XCTAssertTrue(Interests.tagProblem("<script>").contains("letters"))
        XCTAssertEqual(Interests.tagProblem("Lindy hop & swing"), "")
        XCTAssertEqual(Interests.tagProblem("Ölmalerei"), "")
        var list: [OwnInterest] = []
        for i in 1...Interests.maxCustomTags {
            let next = Interests.add(list, key: "custom:Tag \(i)", visibility: .private)
            XCTAssertNil(next.problem)
            list = next.list
        }
        let sixth = Interests.add(list, key: "custom:Tag 6", visibility: .private)
        XCTAssertTrue(sixth.problem?.contains("up to 5") ?? false)
        XCTAssertEqual(sixth.list.count, Interests.maxCustomTags)
        // Same tag in other case is not added twice; curated ones still fit.
        XCTAssertEqual(Interests.add(list, key: "custom:TAG 1", visibility: .public).list.count, Interests.maxCustomTags)
        XCTAssertEqual(Interests.add(list, key: "climbing", visibility: .public).list.count, Interests.maxCustomTags + 1)
        let entries = Interests.catalog.interests
        let many = entries.prefix(Interests.maxInterests).map { OwnInterest(key: $0.id, visibility: .public) }
        XCTAssertTrue(Interests.add(Array(many), key: entries[Interests.maxInterests].id, visibility: .public).problem?.contains("up to 30") ?? false)
    }

    func testVisibilityPublicForEveryonePrivateForPeopleYouHaveMet() {
        let lena = person("lena", interests: ["art", "coffee"], privateInterests: ["climbing", "custom:Night swimming"])
        let keys = { (items: [VisibleInterest]) in items.map(\.key) }
        XCTAssertEqual(keys(Interests.visible(lena, met: false)), ["art", "coffee"])
        XCTAssertEqual(keys(Interests.visible(lena, met: true)), ["art", "coffee", "climbing", "custom:Night swimming"])
        XCTAssertEqual(keys(Interests.visible(lena, own: true)), ["art", "coffee", "climbing", "custom:Night swimming"])
        XCTAssertEqual(keys(Interests.visible(lena, own: true, publicView: true)), ["art", "coffee"])
        XCTAssertEqual(Interests.visible(lena, met: true).filter(\.isPrivate).map(\.key), ["climbing", "custom:Night swimming"])
        // Unknown ids (from a newer catalog) are not shown.
        XCTAssertEqual(keys(Interests.visible(person("x", interests: ["not_an_id", "art"]))), ["art"])
    }

    func testSharedInterestsComparedOnTheDeviceOwnTagsByFoldedText() {
        let me = person("me", interests: ["design", "outdoors"], privateInterests: ["climbing", "custom:Sourdough baking"])
        let mine = Interests.ownMatchKeys(me)
        let chris = person("chris", connected: true, interests: ["design", "cycling"], privateInterests: ["custom:sourdough  BAKING", "climbing"])
        XCTAssertEqual(Interests.sharedCount(chris, mine, met: true), 3)
        // Not met: their private interests are not visible, so they don't count.
        XCTAssertEqual(Interests.sharedCount(chris, mine, met: false), 1)
        XCTAssertEqual(Interests.label("custom:Sourdough baking"), "Sourdough baking")
        XCTAssertEqual(Interests.label("climbing"), "Climbing")
    }

    func testFiltersMatchAnySelectedInterestOptionsListYoursFirst() {
        XCTAssertTrue(Interests.matches(["art", "coffee"], []))
        XCTAssertTrue(Interests.matches(["art", "coffee"], ["coffee", "climbing"]))
        XCTAssertFalse(Interests.matches(["art"], ["climbing"]))
        XCTAssertFalse(Interests.matches(nil, ["art"]))
        XCTAssertTrue(Interests.matches(["custom:Night Swimming"], ["custom:night swimming"]))
        XCTAssertEqual(Interests.options([["coffee", "tea"], ["art", "coffee"], nil], mine: ["tea"]), ["tea", "art", "coffee"])
    }

    func testSortingMoreInCommonFirstInsideACircleNeverAcross() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let me = person("me", interests: ["climbing", "tea", "art"])
        let mine = Interests.ownMatchKeys(me)
        let people = [
            person("met-none", connected: true, currentCity: "Berlin"),
            person("met-two", connected: true, interests: ["climbing", "tea"], currentCity: "Berlin"),
            person("met-one", connected: true, interests: ["art"], currentCity: "Berlin"),
            person("close-none", connected: true, closeFriend: true, currentCity: "Berlin"),
            person("stranger-three", interests: ["climbing", "tea", "art"], homeCity: "Berlin"),
        ]
        let groups = CircleOrder.group(.people, items: people, personOf: { $0 }, here: "Berlin",
                                       grouper: ListGrouper(knownCities: fixtures.knownCities)).map { group in
            Interests.bySharedInterests(group.items) { Interests.sharedCount($0, mine, met: CircleOrder.isMet($0)) }.map(\.id)
        }
        XCTAssertEqual(groups, [["close-none"], ["met-two", "met-one", "met-none"], ["stranger-three"]])
        // Ties keep the given (shuffled) order.
        XCTAssertEqual(Interests.bySharedInterests(["b", "a", "c"]) { _ in 0 }, ["b", "a", "c"])
    }

    func testWireShapeRoundTripDropsUnknownIdsAndBadTags() {
        let wire = Interests.toWire(["climbing", "custom:Sourdough baking"])
        XCTAssertEqual(wire.ids, ["climbing"])
        XCTAssertEqual(wire.custom, ["Sourdough baking"])
        XCTAssertEqual(Interests.fromWire(["ids": ["climbing", "nope"], "custom": ["Sourdough baking", "<b>"]]),
                       ["climbing", "custom:Sourdough baking"])
        XCTAssertEqual(Interests.fromWire(.null), [])
    }

    func testTheDemoStandInCheckRejectsClearlyBadTags() {
        XCTAssertTrue(Interests.demoTagCheck("Sourdough baking").ok)
        XCTAssertTrue(Interests.demoTagCheck("Krav maga").ok)
        let bad = Interests.demoTagCheck("beating up people")
        XCTAssertFalse(bad.ok)
        XCTAssertTrue(bad.reason?.contains("can\u{2019}t be used on SocialHub") ?? false)
        // The fixture check: a curated text is that interest; a good tag passes normalized.
        XCTAssertEqual(Interests.fixtureCheck("trekking"), .ok(curated: "hiking", tag: nil))
        XCTAssertEqual(Interests.fixtureCheck(" Tram   spotting "), .ok(curated: nil, tag: "Tram spotting"))
    }

    // MARK: Native extras

    func testFixturesCarryInterestsForPeopleEventsAndSpaces() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        XCTAssertEqual(fixtures.me.privateInterests, ["climbing", "custom:Sourdough baking"])
        XCTAssertEqual(fixtures.people.first { $0.id == "lena" }?.privateInterests, ["climbing"])
        XCTAssertEqual(fixtures.events.first { $0.id == "bike-repair-potsdam" }?.interests, ["cycling", "repair"])
        XCTAssertEqual(fixtures.spaces.first { $0.id == "cafe" }?.interests, ["coffee", "board_games", "food"])
    }

    func testFilterCountAndToggle() {
        XCTAssertEqual(Interests.filterCount(sectionFilterOn: false, interests: []), 0)
        XCTAssertEqual(Interests.filterCount(sectionFilterOn: true, interests: ["climbing", "board_games"]), 3)
        XCTAssertEqual(Interests.toggle("custom:night swimming", in: ["custom:Night Swimming", "art"]), ["art"])
        XCTAssertEqual(Interests.toggle("tea", in: ["art"]), ["art", "tea"])
    }

    func testPeopleFilterUsesPrivateInterestsOnlyForPeopleYouHaveMet() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let grouper = ListGrouper(knownCities: fixtures.knownCities)
        let all = PeopleDirectory.build(available: fixtures.people, contacts: [], me: fixtures.me, query: .init(),
                                        seed: "apple-reference", grouper: grouper)
        // Yoga is only Amina's private interest (not met): not an option.
        XCTAssertFalse(all.interests.contains("yoga"))
        XCTAssertTrue(all.interests.contains("climbing"))
        // Yours first: Climbing (yours, private) before an interest you don't have.
        XCTAssertLessThan(try XCTUnwrap(all.interests.firstIndex(of: "climbing")), try XCTUnwrap(all.interests.firstIndex(of: "art")))
        let climbing = PeopleDirectory.build(available: fixtures.people, contacts: [], me: fixtures.me,
                                             query: .init(interests: ["climbing"]), seed: "apple-reference", grouper: grouper)
        let ids = climbing.groups.flatMap(\.items).map(\.person.id)
        XCTAssertTrue(ids.contains("lena"))
        XCTAssertFalse(ids.contains("christopher"))
        XCTAssertFalse(ids.contains("amina"))
    }

    func testEventsAndSpacesFilterByInterestsAndSearchTheirLabels() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let repair = Gatherings.filterEvents(fixtures.events, search: "", goingOnly: false, interests: ["repair"])
        XCTAssertEqual(repair.map(\.title), ["Evening Bike Repair"])
        let games = Gatherings.filterSpaces(fixtures.spaces, search: "", savedOnly: false, interests: ["board_games"])
        XCTAssertEqual(games.map(\.title), ["Common Ground Café"])
        XCTAssertTrue(Gatherings.filterSpaces(fixtures.spaces, search: "board games", savedOnly: false).contains { $0.id == "cafe" })

    }

    // MARK: Live core

    var bridge: FakeBridge!

    @MainActor
    private func session() -> LiveSession {
        bridge = FakeBridge()
        let defaults = UserDefaults(suiteName: "InterestsTests-\(UUID().uuidString)")!
        let profileStore = LocalProfileStore(defaults: defaults)
        profileStore.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        return LiveSession(client: client, profileStore: profileStore, autoPoll: false, sleep: { _ in }, profileImageStore: ProfileImageStore())
    }

    @MainActor
    func testLiveCheckSendsTheNormalizedTagAndMapsTheResult() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.interestCheck = ["ok": true, "check_id": "chk1", "tag": "Tram spotting"]
        let first = try await live.checkInterestTag("  Tram   spotting ", visibility: .public)
        XCTAssertEqual(first, .ok(curated: nil, tag: "Tram spotting"))
        XCTAssertEqual(bridge.args(of: "interest_check")?["tag"], "Tram spotting")
        XCTAssertEqual(bridge.args(of: "interest_check")?["kind"], "public")
        bridge.interestCheck = ["ok": true, "curated": "hiking", "tag": "trekking"]
        let curated = try await live.checkInterestTag("trekking", visibility: .private)
        XCTAssertEqual(curated, .ok(curated: "hiking", tag: nil))
        bridge.interestCheck = ["ok": false, "code": "interest_tag_not_allowed", "reason": "This tag can’t be used on SocialHub: it looks like it promotes violence.", "strike": true]
        let rejected = try await live.checkInterestTag("beating up people", visibility: .public)
        XCTAssertEqual(rejected, .rejected(reason: "This tag can’t be used on SocialHub: it looks like it promotes violence.", strike: true))
        bridge.failing["interest_check"] = "503: interest_check_unavailable"
        do {
            _ = try await live.checkInterestTag("Kite building", visibility: .private)
            XCTFail("the check failed closed")
        } catch {
            XCTAssertEqual(Interests.errorText(error, fallback: "x"), "Tags can’t be checked right now, so they can’t be added. Try again later.")
        }
    }

    @MainActor
    func testLiveSaveSendsPublicWithCheckIdsAndMergesPrivateIntoTheSharedProfile() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.ownShared = ["name": "Ari", "signal": "+491515550101"]
        bridge.interestCheck = ["ok": true, "check_id": "chk1", "tag": "Tram spotting"]
        _ = try await live.checkInterestTag("Tram spotting", visibility: .public)
        try await live.saveInterests([
            OwnInterest(key: "climbing", visibility: .public), OwnInterest(key: "custom:Tram spotting", visibility: .public),
            OwnInterest(key: "yoga", visibility: .private), OwnInterest(key: "custom:Night swimming", visibility: .private),
        ])
        let sent = try XCTUnwrap(bridge.args(of: "public_interests_set"))
        XCTAssertEqual(sent["ids"], ["climbing"])
        XCTAssertEqual(sent["custom"], [["tag": "Tram spotting", "check_id": "chk1"]])
        XCTAssertEqual(live.ownInterests, ["climbing", "custom:Tram spotting"])
        // The other shared fields stay; interests join them.
        XCTAssertEqual(bridge.ownShared["signal"], "+491515550101")
        XCTAssertEqual(bridge.ownShared["interests"], ["ids": ["yoga"], "custom": ["Night swimming"]])
        XCTAssertEqual(live.ownPrivateInterests, ["yoga", "custom:Night swimming"])
        // No private ones: the field is cleared.
        try await live.saveInterests([OwnInterest(key: "climbing", visibility: .public)])
        XCTAssertTrue(bridge.ownShared["interests"].isNull)
        XCTAssertEqual(bridge.ownShared["name"], "Ari")
    }

    @MainActor
    func testAGuestCannotSavePublicInterests() async throws {
        let live = session()
        do {
            try await live.saveInterests([OwnInterest(key: "climbing", visibility: .public)])
            XCTFail("public needs an account")
        } catch {
            XCTAssertEqual(Interests.errorText(error, fallback: "x"), "Public interests need an account. Make them private or sign up.")
        }
        XCTAssertFalse(bridge.ops().contains("public_interests_set"))
    }

    @MainActor
    func testConnectionsCarryPublicInterestsAndPrivateOnesComeFromTheirPrivateProfile() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.connections = [["peer": ["id": "p2", "username": "lena", "interests": ["ids": ["art", "nope"], "custom": ["Night swimming"]]], "close": true]]
        bridge.peerShared["p2"] = ["interests": ["ids": ["climbing"]]]
        try await live.refreshConnections()
        XCTAssertEqual(live.person("acct:p2")?.interests, ["art", "custom:Night swimming"])
        await live.refreshPeerInterests()
        XCTAssertEqual(live.person("acct:p2")?.privateInterests, ["climbing"])
        XCTAssertEqual(live.person("acct:p2")?.asPerson.privateInterests, ["climbing"])
        // Within five minutes it is not read again.
        let reads = bridge.ops().filter { $0 == "private_profile_refresh" }.count
        await live.refreshPeerInterests()
        XCTAssertEqual(bridge.ops().filter { $0 == "private_profile_refresh" }.count, reads)
        // Removed all public interests: the field is left out, so none are shown.
        bridge.connections = [["peer": ["id": "p2", "username": "lena"], "close": true]]
        try await live.refreshConnections()
        XCTAssertEqual(live.person("acct:p2")?.interests, [])
    }

    /// Marco, 6 Dec 2026: right after a QR connect the private profile can't be read yet (the
    /// person's card with the key is still on its way). A failed read is retried after 30
    /// seconds (web `PEER_INTERESTS_RETRY_MS`), not after five minutes.
    @MainActor
    func testAFailedPrivateProfileReadIsRetriedAfterThirtySeconds() async throws {
        bridge = FakeBridge()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let defaults = UserDefaults(suiteName: "InterestsTests-\(UUID().uuidString)")!
        let profileStore = LocalProfileStore(defaults: defaults)
        profileStore.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let live = LiveSession(client: client, profileStore: profileStore, autoPoll: false, sleep: { _ in }, clock: { now },
                               profileImageStore: ProfileImageStore())
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.connections = [["peer": ["id": "p2", "username": "lena"], "close": false]]
        try await live.refreshConnections()
        await live.refreshPeerInterests()
        let reads = { self.bridge.ops().filter { $0 == "private_profile_refresh" }.count }
        let failed = reads()
        XCTAssertGreaterThan(failed, 0)
        XCTAssertNil(live.person("acct:p2")?.privateAbout)
        // The key arrives; ten seconds later nothing is read yet, after 31 seconds it is.
        bridge.peerShared["p2"] = ["note": "Met at the climbing gym"]
        now = now.addingTimeInterval(10)
        await live.refreshPeerInterests()
        XCTAssertEqual(reads(), failed)
        now = now.addingTimeInterval(21)
        await live.refreshPeerInterests()
        XCTAssertEqual(reads(), failed + 1)
        XCTAssertEqual(live.person("acct:p2")?.privateAbout, "Met at the climbing gym")
    }

    @MainActor
    func testOwnInterestsAfterSignInAndTheSignupOffersInterests() async throws {
        let live = session()
        bridge.meInterests = ["ids": ["design"], "custom": ["Tram spotting"]]
        bridge.ownShared = ["interests": ["ids": ["climbing"]], "name": " Ari Lindqvist "]
        try await live.signUp(email: "ari@example.org", username: "ari", password: "a long password!", verificationId: "ver1", code: "123456")
        await live.refreshOwnInterests()
        XCTAssertEqual(live.ownInterests, ["design", "custom:Tram spotting"])
        XCTAssertEqual(live.ownPrivateInterests, ["climbing"])
        // The own private name comes with the same `profile` read (web real.ts signedIn).
        XCTAssertEqual(live.ownPrivateName, "Ari Lindqvist")
        XCTAssertEqual(live.signupPhotoStep, .public)
        live.nextSignupPhotoStep()
        XCTAssertEqual(live.signupPhotoStep, .private)
        XCTAssertFalse(live.signupInterestsStep)
        live.nextSignupPhotoStep()
        XCTAssertNil(live.signupPhotoStep)
        XCTAssertTrue(live.signupBackgroundStep, "step 3 of 4: backgrounds")
        XCTAssertFalse(live.signupInterestsStep)
        live.nextSignupPhotoStep()
        XCTAssertFalse(live.signupBackgroundStep)
        XCTAssertTrue(live.signupInterestsStep, "step 4 of 5: interests")
        try await live.signOut()
        XCTAssertEqual(live.ownInterests, [])
        XCTAssertNil(live.ownPrivateName, "signing out forgets the private name")
        XCTAssertFalse(live.signupInterestsStep)
    }

    /// The filter setup sheet edits what is stored, not what the app happened to have loaded; a
    /// failed read throws, so the sheet stays locked instead of saving over it.
    @MainActor
    func testFilterDetailsAreReadBeforeTheyCanBeEdited() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.meInterests = ["ids": ["design"]]
        bridge.ownPublicProfile = ["city": "Berlin", "filter_profile": ["languages": ["English"]]]
        bridge.ownShared = ["interests": ["ids": ["climbing"]], "filter_profile": ["languages": ["English", "Finnish"]]]
        let fields = try await live.loadFilterDetails()
        XCTAssertEqual(fields?.filterProfile?.languages, ["English"])
        XCTAssertEqual(fields?.filterProfile?.city, "Berlin")
        XCTAssertEqual(live.ownPrivateFilterProfile?.languages, ["English", "Finnish"])
        XCTAssertEqual(live.ownInterests, ["design"])
        XCTAssertEqual(live.ownPrivateInterests, ["climbing"])

        bridge.failing["profile"] = "network_unreachable"
        do {
            _ = try await live.loadFilterDetails()
            XCTFail("a failed read must not unlock the sheet")
        } catch {}
        XCTAssertEqual(live.ownPrivateFilterProfile?.languages, ["English", "Finnish"], "a failed read keeps what was shown")
        await live.refreshOwnInterests()
        XCTAssertEqual(live.ownPrivateInterests, ["climbing"], "a failed refresh doesn't empty the list")
    }

    /// The core answers although it never read the private profile: unknown, not empty.
    @MainActor
    func testAnUnreadPrivateProfileNeverPassesForAnEmptyOne() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.ownShared = ["name": "Ari", "interests": ["ids": ["climbing"]]]
        await live.refreshOwnInterests()
        bridge.sharedLoaded = false
        do {
            _ = try await live.loadFilterDetails()
            XCTFail("an unread profile must not unlock the editors")
        } catch {}
        do {
            _ = try await live.sharedProfile()
            XCTFail("About me must not edit an unread profile")
        } catch {}
        await live.refreshOwnInterests()
        XCTAssertEqual(live.ownPrivateInterests, ["climbing"])
        XCTAssertEqual(live.ownPrivateName, "Ari")
    }

    /// Opened before the sign-in is restored: the load waits for it. Nobody signed in and no
    /// guest identity is the only "nothing stored".
    @MainActor
    func testFilterDetailsWaitForTheSessionAndNothingStoredNeedsNoIdentity() async throws {
        let live = session()
        XCTAssertEqual(live.phase, .starting)
        let fields = try await live.loadFilterDetails()
        XCTAssertNil(fields)
        XCTAssertEqual(live.phase, .signedOut)
        XCTAssertNil(bridge.args(of: "profile"), "nothing to read without an identity")
    }

    /// A guest's private profile is on this device: a failed read is an error here too.
    @MainActor
    func testAGuestsFailedReadKeepsTheEditorsLocked() async throws {
        let live = session()
        try await live.ensureGuestIdentity(.share)
        XCTAssertEqual(live.phase, .guest)
        bridge.ownShared = ["name": "Ari", "interests": ["ids": ["climbing"]]]
        let fields = try await live.loadFilterDetails()
        XCTAssertNil(fields)
        XCTAssertEqual(live.ownPrivateInterests, ["climbing"])
        bridge.failing["profile"] = "storage"
        do {
            _ = try await live.loadFilterDetails()
            XCTFail("a failed read must not unlock the editors")
        } catch {}
        XCTAssertEqual(live.ownPrivateInterests, ["climbing"])
    }
}
