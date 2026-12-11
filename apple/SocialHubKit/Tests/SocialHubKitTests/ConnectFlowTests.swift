// Scan into the prefilled contact form: the QR text with the profile key (old codes without
// `k` still parse), the decrypted shared profile → draft, the fixture person's stand-in, About
// me entries with the shared flag (no lock), your own shared profile, the event or space within
// 300 m as where you met, and the scanner ↔ form progress with an injected clock.
//
// Web counterparts: frontend/tests/flows/connect-flow.spec.ts, frontend/src/lib/connection-qr.ts,
// frontend/src/lib/backend/contact-map.ts (sharedToDraft), frontend/src/lib/reveal-flow.ts
import XCTest
@testable import SocialHubKit

final class ConnectFlowTests: XCTestCase {
    let token = "v1.k3_-x.1796000000.\(String(repeating: "0f", count: 32)).\(String(repeating: "A", count: 42))_"
    let key = "Zx0_-" + String(repeating: "q", count: 38)
    let now = Date(timeIntervalSince1970: 1_796_000_000)

    // MARK: QR text

    func testConnectionQRCarriesTheProfileKeyAndOldCodesStillParse() throws {
        let text = ConnectionQR.text(token: token, username: "river_jo", key: key)
        XCTAssertEqual(text, "\(token)#u=river_jo&k=\(key)")
        XCTAssertEqual(ConnectionQR.parse(text), ConnectionQR.Code(token: token, username: "river_jo", key: key))
        // Order does not matter; a key alone works; old codes have no key.
        XCTAssertEqual(ConnectionQR.parse("\(token)#k=\(key)&u=river_jo")?.key, key)
        XCTAssertEqual(ConnectionQR.parse("\(token)#k=\(key)"), ConnectionQR.Code(token: token, username: "", key: key))
        XCTAssertEqual(ConnectionQR.text(token: token, username: "", key: key), "\(token)#k=\(key)")
        XCTAssertEqual(ConnectionQR.parse("\(token)#u=river_jo"), ConnectionQR.Code(token: token, username: "river_jo"))
        XCTAssertNil(ConnectionQR.parse("\(token)#u=river_jo")?.key)
        XCTAssertEqual(ConnectionQR.text(token: token, username: "river_jo", key: nil), "\(token)#u=river_jo")
        // An invalid key is dropped, the token and name kept.
        let short = try XCTUnwrap(ConnectionQR.parse("\(token)#u=river_jo&k=tooShort"))
        XCTAssertNil(short.key)
        XCTAssertEqual(short.username, "river_jo")
        XCTAssertNil(ConnectionQR.parse("\(token)#k=\(key)!")?.key)
        XCTAssertNil(ConnectionQR.parse("https://example.org/#k=\(key)"))
    }

    // MARK: Shared profile → draft

    func testSharedProfileBecomesTheDraftWithEverythingMarkedShared() throws {
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        let shared: JSONValue = [
            "name": "Noa Example", "username": "noa",
            "photo": ["mime": "image/jpeg", "data": .string(photo.base64EncodedString())],
            "accounts": [
                ["platform": "signal", "raw": "noa.01", "label": "noa.01", "href": "https://signal.me/#eu/noa.01", "kind": "username"],
                ["id": "insta", "platform": "instagram", "raw": "https://www.instagram.com/noa/", "label": "@noa", "handle": "noa"],
                ["platform": "unknown", "raw": "x"],
            ],
            "phone": "+49 151 555 0101", "email": "noa@example.org",
            "home_city": ["name": "Berlin, Germany", "latitude": .number(52.52), "longitude": .number(13.405)],
            "home_address": ["label": "Torstraße 1, Berlin", "street": "Torstraße", "housenumber": "1", "city": "Berlin"],
            "note": "Say hi",
        ]
        let (draft, data) = PrivateProfile.draft(from: shared, now: now)
        XCTAssertEqual(draft.name, "Noa Example")
        XCTAssertEqual(data, photo)
        XCTAssertEqual(draft.accounts.map(\.platform), [.signal, .instagram, .link, .link], "unknown platforms are dropped")
        XCTAssertTrue(draft.accounts.allSatisfy { $0.via == "shared" })
        XCTAssertEqual(draft.accounts[0].id, "shared-0-signal")
        XCTAssertEqual(draft.accounts[1].id, "insta")
        XCTAssertEqual(draft.accounts[2].href, "tel:+491515550101")
        XCTAssertEqual(draft.accounts[3].href, "mailto:noa@example.org")
        XCTAssertEqual(draft.homeCities, ["Berlin, Germany"])
        XCTAssertEqual(draft.homeCityPoints["Berlin, Germany"], GeoPoint(latitude: 52.52, longitude: 13.405))
        XCTAssertEqual(draft.homeAddress?.label, "Torstraße 1, Berlin")
        XCTAssertEqual(draft.homeAddress?.housenumber, "1")
        XCTAssertNil(draft.homeAddress?.point)
        XCTAssertEqual(draft.phone, "", "phone and email are link accounts, not the contact's own fields")

        // About me: phone and email show as their fields, all without a lock.
        let entries = PrivateMessengers.entries(draft)
        XCTAssertEqual(entries.map(\.field), [.signal, .instagram, .phone, .email])
        XCTAssertTrue(entries.allSatisfy(\.shared))

        // A data URL photo, a bare string and the username as the name fallback.
        let other = PrivateProfile.draft(from: ["username": "noa", "photo": .string("data:image/png;base64,\(photo.base64EncodedString())")])
        XCTAssertEqual(other.draft.name, "noa")
        XCTAssertEqual(other.photo, photo)
        XCTAssertNil(PrivateProfile.draft(from: [:]).photo)
    }

    func testScannedCodePrefillLinksTheOwnerAndFallsBackToTheUsername() {
        let code = ConnectionQR.Code(token: token, username: "noa", key: key)
        let prefill = PrivateProfile.prefill(code: code, personId: "acct:p9", shared: ["name": "Noa"], now: now)
        XCTAssertEqual(prefill.name, "Noa")
        XCTAssertEqual(prefill.draft.accounts.first?.kind, "socialhub-profile")
        XCTAssertEqual(prefill.draft.accounts.first?.raw, "acct:p9")
        XCTAssertEqual(prefill.draft.accounts.first?.platform, .text)
        // No key or a failed fetch: the username names them, nothing else is prefilled.
        let bare = PrivateProfile.prefill(code: ConnectionQR.Code(token: token, username: "noa"), personId: nil, shared: nil)
        XCTAssertEqual(bare.name, "noa")
        XCTAssertEqual(bare.draft.name, "noa")
        XCTAssertTrue(bare.draft.accounts.isEmpty)
        XCTAssertEqual(PrivateProfile.prefill(code: ConnectionQR.Code(token: token, username: ""), personId: nil, shared: nil).name,
                       "Someone nearby")
    }

    func testFixturePersonSharesSignalEmailAndHomeCity() throws {
        var person = Person.live(id: "lena", name: "Lena Berg", handle: "lena", connected: true)
        person.homeCity = "Berlin"
        person.country = "Germany"
        var counter = 0
        let prefill = PrivateProfile.fixturePrefill(person, photo: Data([1]), now: now, makeId: { counter += 1; return "id\(counter)" })
        XCTAssertEqual(prefill.personId, "lena")
        XCTAssertEqual(prefill.photo, Data([1]))
        XCTAssertEqual(prefill.draft.name, "Lena Berg")
        XCTAssertEqual(prefill.draft.homeCities, ["Berlin, Germany"])
        XCTAssertEqual(prefill.draft.accounts.map(\.kind).first, "socialhub-profile")
        let shared = prefill.draft.accounts.dropFirst()
        XCTAssertEqual(shared.map(\.platform), [.signal, .link])
        XCTAssertTrue(shared.allSatisfy { $0.via == "shared" })
        XCTAssertEqual(shared.last?.href, "mailto:lena@example.test")
        XCTAssertEqual(PrivateMessengers.entries(prefill.draft).map(\.field), [.signal, .email])
    }

    // MARK: About me entries

    func testSharedEntriesHaveNoLockAndYourOwnAreMergedWithoutDuplicates() throws {
        var person = Person.live(id: "lena", name: "Lena", handle: "lena", connected: true)
        let fixture = PrivateMessengers.fixtureSharedEntries(person)
        XCTAssertEqual(fixture.map(\.field), [.signal, .email])
        XCTAssertEqual(fixture.map(\.value), ["lena.01", "lena@example.test"])
        XCTAssertEqual(fixture.last?.href, "mailto:lena@example.test")
        XCTAssertTrue(fixture.allSatisfy(\.shared))
        person.contacts = ProfileContacts(phone: "+49 30 1234", instagram: "@lena.draws")
        XCTAssertEqual(PrivateMessengers.fixtureSharedEntries(person).map(\.field), [.instagram, .phone])
        XCTAssertEqual(PrivateMessengers.fixtureSharedEntries(person).first?.href, "https://www.instagram.com/lena.draws/")

        var draft = PrivateMessengers.draft(record: nil, personId: "lena", name: "Lena")
        draft = try XCTUnwrap(PrivateMessengers.with(draft, .whatsapp, "+49 151 5550102").draft)
        draft = try XCTUnwrap(PrivateMessengers.with(draft, .email, "lena@example.test").draft)
        let own = PrivateMessengers.entries(draft)
        XCTAssertTrue(own.allSatisfy { !$0.shared }, "what you add is private (locked)")
        let merged = PrivateMessengers.merged(shared: fixture, own: own)
        XCTAssertEqual(merged.map(\.field), [.signal, .whatsapp, .email])
        XCTAssertEqual(merged.map(\.shared), [true, false, false])
    }

    func testOwnSharedProfileRoundTripKeepsTheOtherFields() throws {
        let base: JSONValue = ["name": "Ari", "phone": "+49 30 1", "accounts": [["platform": "telegram", "raw": "@ari", "label": "@ari"]]]
        XCTAssertEqual(PrivateProfile.ownEntries(base).map(\.field), [.telegram, .phone])
        var draft = PrivateProfile.ownDraft(base)
        draft = try XCTUnwrap(PrivateMessengers.with(draft, .signal, "ari.01").draft)
        draft = PrivateMessengers.without(draft, "phone")
        let stored = PrivateProfile.sharedObject(base, with: draft)
        XCTAssertEqual(stored["name"], "Ari")
        XCTAssertEqual(stored["phone"], .null)
        XCTAssertEqual(stored["email"], .null)
        XCTAssertEqual(stored["accounts"].array?.compactMap { $0["platform"].string }, ["telegram", "signal"])
        XCTAssertEqual(PrivateProfile.ownEntries(stored).map(\.field), [.signal, .telegram])
        XCTAssertTrue(PrivateProfile.ownEntries(stored).allSatisfy { !$0.shared })
    }

    // MARK: Where you met

    func testAnEventOrSpaceWithin300MetresIsPreferred() throws {
        let here = GeoPoint(latitude: 52.5132, longitude: 13.4537)
        let space = { (place: MeetingPlace) in GatheringPlace(place: place, gathering: .space(kind: nil)) }
        let near = space(MeetingPlace(name: "Crafting Night", latitude: 52.5140, longitude: 13.4540, source: "nearby"))
        let nearer = space(MeetingPlace(name: "xHain", latitude: 52.5133, longitude: 13.4538, source: "nearby"))
        let far = space(MeetingPlace(name: "Far away", latitude: 52.53, longitude: 13.40, source: "nearby"))
        let unplaced = space(MeetingPlace(name: "No coordinates"))
        let found = try XCTUnwrap(PrivateProfile.nearestGathering(to: here, in: [far, near, unplaced, nearer], now: now))
        XCTAssertEqual(found.place.name, "xHain")
        XCTAssertLessThan(found.distance, 20)
        XCTAssertNil(PrivateProfile.nearestGathering(to: here, in: [far, unplaced], now: now))
        XCTAssertEqual(PrivateProfile.metres(here, here), 0, accuracy: 0.001)
        // About 300 m north: in at 290 m, out at 310 m.
        let metre = 1 / 111_195.0
        XCTAssertNotNil(PrivateProfile.nearestGathering(to: here, in: [space(MeetingPlace(name: "a", latitude: here.latitude + 290 * metre, longitude: here.longitude))], now: now))
        XCTAssertNil(PrivateProfile.nearestGathering(to: here, in: [space(MeetingPlace(name: "b", latitude: here.latitude + 310 * metre, longitude: here.longitude))], now: now))
    }

    // MARK: Scanner ↔ form progress

    /// A clock the test moves by hand.
    final class TestClock {
        var now = 0.0
    }

    func testTheRevealEasesOutFromAnyStartWithAnInjectedClock() {
        let clock = TestClock()
        let started = clock.now
        let run = RevealFlow.Animation(from: 0.3, to: 1)
        XCTAssertEqual(run.duration, 0.38 * 0.7, accuracy: 0.0001)
        XCTAssertEqual(run.value(at: -0.016), 0.3, accuracy: 0.0001)
        XCTAssertEqual(run.value(at: clock.now - started), 0.3, accuracy: 0.0001, "starts where the drag left it: no jump")
        var previous = 0.3
        var steps: [Double] = []
        while !run.isFinished(at: clock.now - started) {
            clock.now += 1.0 / 60
            let value = run.value(at: clock.now - started)
            XCTAssertGreaterThanOrEqual(value, previous)
            steps.append(value - previous)
            previous = value
        }
        XCTAssertEqual(previous, 1, accuracy: 0.0001)
        XCTAssertGreaterThan(steps.first!, steps.last!, "ease-out: fast first, slow at the end")
        XCTAssertEqual(run.value(at: 10), 1)
        // Halfway in time is past halfway in distance (cubic ease-out: 87.5 %).
        XCTAssertEqual(run.value(at: run.duration / 2), 0.3 + 0.7 * 0.875, accuracy: 0.0001)

        // Back to the scanner, a fling shortens it, Reduce Motion uses the fade, zero is instant.
        let back = RevealFlow.Animation(from: 0.6, to: 0)
        XCTAssertEqual(back.value(at: back.duration / 2), 0.6 - 0.6 * 0.875, accuracy: 0.0001)
        XCTAssertLessThan(RevealFlow.Animation(from: 0, to: 1, velocity: 1.5).duration, RevealFlow.Animation(from: 0, to: 1).duration)
        XCTAssertEqual(RevealFlow.Animation(from: 0, to: 1, velocity: 9).duration, 0.38 / 3, accuracy: 0.0001)
        XCTAssertEqual(RevealFlow.Animation(from: 0, to: 1, reduced: true).duration, 0.2, accuracy: 0.0001)
        XCTAssertEqual(RevealFlow.Animation(from: 0.98, to: 1).duration, 0.09, accuracy: 0.0001, "at least 90 ms")
        XCTAssertEqual(RevealFlow.Animation(from: 1, to: 1).duration, 0)
        XCTAssertTrue(RevealFlow.Animation(from: 1, to: 1).isFinished(at: 0))
    }

    func testDragFollowsTheFingerBothWaysAndReleaseGoesToTheNearerEnd() {
        let height = 800.0
        // 0.6 × 800 = 480 points for the whole transition.
        XCTAssertEqual(RevealFlow.dragProgress(start: 0, dy: -120, height: height), 0.25, accuracy: 0.0001)
        XCTAssertEqual(RevealFlow.dragProgress(start: 0, dy: -240, height: height), 0.5, accuracy: 0.0001)
        XCTAssertEqual(RevealFlow.dragProgress(start: 0.5, dy: 120, height: height), 0.25, accuracy: 0.0001)
        XCTAssertEqual(RevealFlow.dragProgress(start: 1, dy: 240, height: height), 0.5, accuracy: 0.0001, "pulling the form down")
        XCTAssertEqual(RevealFlow.dragProgress(start: 0, dy: -2000, height: height), 1)
        XCTAssertEqual(RevealFlow.dragProgress(start: 0, dy: 300, height: height), 0)

        XCTAssertEqual(RevealFlow.releaseTarget(progress: 0.45, velocity: 0), 1)
        XCTAssertEqual(RevealFlow.releaseTarget(progress: 0.35, velocity: 0), 0)
        XCTAssertEqual(RevealFlow.releaseTarget(progress: 0.2, velocity: -0.6), 1, "a fling up opens the form")
        XCTAssertEqual(RevealFlow.releaseTarget(progress: 0.8, velocity: 0.6), 0, "a fling down returns to the scanner")
        XCTAssertEqual(RevealFlow.releaseTarget(progress: 0.8, velocity: 0, cancelled: true), 0)
    }

    func testOneProgressMovesBothViewsAndReduceMotionOnlyFades() {
        let height = 800.0, sheetTop = 708.0
        let start = RevealFlow.layout(progress: 0, height: height, sheetTop: sheetTop, reduced: false)
        XCTAssertEqual(start.scannerOffset, 0)
        XCTAssertEqual(start.scannerOpacity, 1)
        XCTAssertEqual(start.formOpacity, 0)
        XCTAssertEqual(start.formOffset, 240, accuracy: 0.0001)
        let quarter = RevealFlow.layout(progress: 0.25, height: height, sheetTop: sheetTop, reduced: false)
        let half = RevealFlow.layout(progress: 0.5, height: height, sheetTop: sheetTop, reduced: false)
        XCTAssertLessThan(half.scannerOpacity, quarter.scannerOpacity)
        XCTAssertGreaterThan(half.formOpacity, quarter.formOpacity)
        XCTAssertLessThan(half.formOffset, quarter.formOffset)
        XCTAssertLessThan(half.circleOffset, quarter.circleOffset)
        XCTAssertLessThan(half.scannerOffset, quarter.scannerOffset)
        let end = RevealFlow.layout(progress: 1, height: height, sheetTop: sheetTop, reduced: false)
        // The sheet's circle lands exactly on the form's header circle.
        XCTAssertEqual(sheetTop + end.circleOffset, RevealFlow.headerCircleTop, accuracy: 0.0001)
        XCTAssertEqual(end.formOffset, 0)
        XCTAssertEqual(end.formOpacity, 1)
        XCTAssertEqual(end.scannerOpacity, 0)
        XCTAssertEqual(end.sheetTextOpacity, 0)
        XCTAssertTrue(end.formCircleHidden)

        let reduced = RevealFlow.layout(progress: 0.5, height: height, sheetTop: sheetTop, reduced: true)
        XCTAssertEqual(reduced.scannerOffset, 0)
        XCTAssertEqual(reduced.circleOffset, 0)
        XCTAssertEqual(reduced.formOffset, 0)
        XCTAssertEqual(reduced.formOpacity, 0.5)
        XCTAssertEqual(reduced.sheetOpacity, 0.5)
        XCTAssertFalse(reduced.formCircleHidden)
    }
}
