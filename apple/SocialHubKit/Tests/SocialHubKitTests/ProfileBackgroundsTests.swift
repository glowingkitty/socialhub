// Profile backgrounds: the crop maths (the web's `cropStyle` as a rect), the wire format, the
// header circle geometry, which background a viewer sees (status → shown kind, demo cover), the
// rejection sentences and copy, the picker state machine, and the live flows against the fake
// core (own backgrounds after sign-in, set/reposition/remove, people's backgrounds and the header
// size, the signup step, sign out).
//
// Web counterparts: frontend/src/lib/profile-backgrounds.ts, ProfileBackgroundPicker.tsx,
// frontend/src/lib/backend/real-backgrounds.ts, frontend/tests/components/profile-background-picker.spec.ts,
// frontend/tests/real/profile-backgrounds.spec.ts
import XCTest
@testable import SocialHubKit
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@MainActor
final class ProfileBackgroundsTests: XCTestCase {
    var bridge: FakeBridge!
    var store: ProfileImageStore!

    override func setUp() async throws {
        bridge = FakeBridge()
        store = ProfileImageStore()
    }

    func session(profile: String? = "ari") -> LiveSession {
        let defaults = UserDefaults(suiteName: "ProfileBackgroundsTests-\(UUID().uuidString)")!
        let profileStore = LocalProfileStore(defaults: defaults)
        if let profile { profileStore.accept(name: profile) }
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        return LiveSession(client: client, profileStore: profileStore, autoPoll: false, sleep: { _ in }, profileImageStore: store)
    }

    func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    nonisolated static let picture = PreparedBackground(card: Data("card".utf8), header: Data("header".utf8), width: 1600, height: 1200)
    static let moved = BackgroundCrop(header: CropPoint(x: 0.2, y: 0.8, zoom: 2), card: CropPoint(x: 0.9, y: 0.1, zoom: 1.5))

    func testManualContactCardAndHeaderUseOnlyTheBackgroundPhoto() {
        let withBackground = SavedContact(id: "robin", name: "Robin", photoId: "portrait", backgroundId: "background")
        let person = PeopleDirectory.contactPerson(withBackground)
        XCTAssertEqual(ProfileBackgrounds.display(id: person.id, background: ProfileBackgrounds.shown(for: person)),
                       .contactPhoto("background"))
        XCTAssertEqual(ProfileBackgrounds.display(id: person.id, background: nil, contactPhotoId: withBackground.backgroundId),
                       .contactPhoto("background"))
        let withoutBackground = PeopleDirectory.contactPerson(SavedContact(id: "robin", name: "Robin", photoId: "portrait"))
        XCTAssertEqual(ProfileBackgrounds.display(id: withoutBackground.id, background: ProfileBackgrounds.shown(for: withoutBackground)),
                       .placeholder(person.id))
    }

    // MARK: Crop maths

    func testFrameIsCoverWithTheFocusPointAtTheSameRelativePlace() {
        let image = CGSize(width: 1600, height: 1200)
        let box = CGSize(width: 390, height: 247)
        // Centred, no zoom: cover (scale by width), centred vertically.
        let centred = CropPoint.center.frame(image: image, box: box)
        XCTAssertEqual(centred.width, 390, accuracy: 0.001)
        XCTAssertEqual(centred.height, 292.5, accuracy: 0.001)
        XCTAssertEqual(centred.minX, 0, accuracy: 0.001)
        XCTAssertEqual(centred.minY, (247 - 292.5) / 2, accuracy: 0.001)
        // Focus at the top: object-position 50% 0%.
        let top = CropPoint(x: 0.5, y: 0, zoom: 1).frame(image: image, box: box)
        XCTAssertEqual(top.minY, 0, accuracy: 0.001)
        // Focus at the bottom: the picture's bottom meets the box's.
        let bottom = CropPoint(x: 0.5, y: 1, zoom: 1).frame(image: image, box: box)
        XCTAssertEqual(bottom.maxY, 247, accuracy: 0.001)
        // A tall picture in a square: cover by width.
        let tall = CropPoint(x: 0.3, y: 0.7, zoom: 1).frame(image: CGSize(width: 600, height: 1200), box: CGSize(width: 200, height: 200))
        XCTAssertEqual(tall.width, 200, accuracy: 0.001)
        XCTAssertEqual(tall.height, 400, accuracy: 0.001)
        XCTAssertEqual(tall.minY, (200 - 400) * 0.7, accuracy: 0.001)
    }

    func testZoomScalesAroundTheFocusPointInTheBox() {
        let image = CGSize(width: 1000, height: 1000)
        let box = CGSize(width: 100, height: 100)
        let point = CropPoint(x: 0.25, y: 0.75, zoom: 2)
        let rect = point.frame(image: image, box: box)
        XCTAssertEqual(rect.width, 200, accuracy: 0.001)
        XCTAssertEqual(rect.height, 200, accuracy: 0.001)
        // transform-origin 25% 75% of the box stays put: (25, 75).
        XCTAssertEqual(rect.minX, 25 - 25 * 2, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 75 - 75 * 2, accuracy: 0.001)
        // The box is always covered.
        XCTAssertLessThanOrEqual(rect.minX, 0)
        XCTAssertGreaterThanOrEqual(rect.maxX, 100)
        XCTAssertLessThanOrEqual(rect.minY, 0)
        XCTAssertGreaterThanOrEqual(rect.maxY, 100)
        XCTAssertEqual(BackgroundCrop.frame(point, image: image, box: box), rect)
    }

    func testDraggingFollowsTheFingerAndStaysInRange() {
        let image = CGSize(width: 2000, height: 1000)
        let box = CGSize(width: 100, height: 100)
        // Cover: 200×100, so 100 pt to travel horizontally and none vertically.
        XCTAssertEqual(CropPoint.center.travel(image: image, box: box), CGSize(width: 100, height: 0))
        let moved = CropPoint.center.moved(dx: 20, dy: 40, image: image, box: box)
        XCTAssertEqual(moved.x, 0.3, accuracy: 0.0001, "dragging right shows more of the left")
        XCTAssertEqual(moved.y, 0.5, "no vertical travel: unchanged")
        XCTAssertEqual(CropPoint.center.moved(dx: -500, dy: 0, image: image, box: box).x, 1)
        XCTAssertEqual(CropPoint(x: 0.99, y: 0.5, zoom: 3.95).nudged(dx: 0.02, zoom: 0.1), CropPoint(x: 1, y: 0.5, zoom: 4))
        XCTAssertEqual(CropPoint(x: 0.1234, y: -1, zoom: 0.5).cleaned, CropPoint(x: 0.123, y: 0, zoom: 1))
        XCTAssertEqual(CropPoint(x: 0.5, y: 0.5, zoom: 1.234).zoomPercent, 123)
    }

    func testWireFormatIsPermilleAndPercentIntegers() {
        let wire = Self.moved.wire
        XCTAssertEqual(wire, ["header": ["x": 200, "y": 800, "zoom": 200], "card": ["x": 900, "y": 100, "zoom": 150]])
        XCTAssertEqual(wire.jsonText, #"{"card":{"x":900,"y":100,"zoom":150},"header":{"x":200,"y":800,"zoom":200}}"#)
        XCTAssertEqual(BackgroundCrop(wire: wire), Self.moved)
        XCTAssertEqual(BackgroundCrop(wire: .null), .default)
        XCTAssertEqual(BackgroundCrop(wire: ["header": ["x": 1, "y": 2, "zoom": 100]]), .default, "incomplete: the default")
        // Out of range on the wire is clamped.
        XCTAssertEqual(BackgroundCrop(wire: ["header": ["x": 2000, "y": -5, "zoom": 900], "card": ["x": 500, "y": 500, "zoom": 50]]),
                       BackgroundCrop(header: CropPoint(x: 1, y: 0, zoom: 4), card: .center))
        var crop = BackgroundCrop.default
        crop[.card] = CropPoint(x: 1.5, y: 0.25, zoom: 2)
        XCTAssertEqual(crop.card, CropPoint(x: 1, y: 0.25, zoom: 2))
    }

    func testHeaderCircleGeometryMatchesTheWebAndTheEditorFrame() {
        XCTAssertEqual(ProfileHeaderCircle.phone.visibleHeight(topOffset: 0), 167, "web --visible-h default")
        XCTAssertEqual(ProfileHeaderCircle.phone.visibleHeight(topOffset: 80), 247, "the editor's 390:247 frame")
        XCTAssertEqual(ProfileHeaderCircle.phone.rect(boxWidth: 390, topOffset: 0).midY, -126.5, "web --circle-cy default")
        XCTAssertEqual(ProfileHeaderCircle.wide.visibleHeight(topOffset: 0), 343)
        let ellipse = ProfileHeaderCircle.editorEllipse(in: CGSize(width: 390, height: 247))
        XCTAssertEqual(ellipse.width / 2, 293.67, accuracy: 0.01, "rx 75.3%")
        XCTAssertEqual(ellipse.height / 2, 293.44, accuracy: 0.01, "ry 118.8%")
        XCTAssertEqual(ellipse.maxY, 247, accuracy: 0.1, "the circle's bottom is the frame's bottom")
        let portrait = ProfileHeaderCircle.editorPortrait(in: CGSize(width: 390, height: 247))
        XCTAssertEqual(portrait.width, 170.04, accuracy: 0.01, "the 170 pt portrait")
    }

    func testProcessingSizesKeepTheWholePicture() {
        let sizes = ProfileBackgrounds.sizes(width: 4032, height: 3024)
        XCTAssertEqual(sizes.card, PixelSize(width: 1024, height: 768))
        XCTAssertEqual(sizes.header, PixelSize(width: 2048, height: 1536))
        XCTAssertEqual(ProfileBackgrounds.sizes(width: 500, height: 300).header, PixelSize(width: 500, height: 300), "never upscaled")
        XCTAssertEqual(ProfileBackgrounds.headerMaxBytes, 3_500_000)
    }

    // MARK: Who sees what

    func testStatusShowsPrivateElsePublicElseNone() {
        let both = ProfileBackgroundStatus([
            "public": ["version": 3, "ai": true, "crop": Self.moved.wire],
            "private": ["key": "k1", "ai": false, "crop": BackgroundCrop.default.wire],
        ])
        XCTAssertEqual(both.shownKind, .private)
        XCTAssertEqual(both.shownKey, "private:k1")
        XCTAssertEqual(both.shownCrop, .default)
        XCTAssertFalse(both.shownAi)
        let pub = ProfileBackgroundStatus(["public": ["version": 3, "ai": true, "crop": Self.moved.wire], "private": .null])
        XCTAssertEqual(pub.shownKind, .public)
        XCTAssertEqual(pub.shownKey, "public:3")
        XCTAssertEqual(pub.shownCrop, Self.moved)
        XCTAssertTrue(pub.shownAi)
        let none = ProfileBackgroundStatus(["public": .null, "private": .null])
        XCTAssertNil(none.shownKind)
        XCTAssertEqual(none.shownKey, "none")
        // A public picture without a crop (older uploads): centred.
        XCTAssertEqual(ProfileBackgroundStatus(["public": ["version": 1, "ai": false, "crop": .null]]).shownCrop, .default)
    }

    func testDemoPeopleShowTheirCoverCentredAndRealOnesTheirBackground() {
        var demo = Person.live(id: "marco", name: "Marco", handle: "marco")
        XCTAssertNil(ProfileBackgrounds.shown(for: demo), "no cover: the default style")
        demo.cover = "/images/cover.jpg"
        XCTAssertEqual(ProfileBackgrounds.shown(for: demo), ProfileBackground(card: "/images/cover.jpg", header: "/images/cover.jpg"))
        var real = Person.live(id: "acct:p2", name: "Mika", handle: "mika")
        XCTAssertNil(ProfileBackgrounds.shown(for: real))
        real.background = ProfileBackground(card: "c", header: "h", crop: Self.moved, ai: true)
        XCTAssertEqual(ProfileBackgrounds.shown(for: real)?.crop, Self.moved)
        XCTAssertNil(ProfileBackgrounds.shown(for: nil))
    }

    // MARK: Copy

    func testRejectionTextsAndCopyMatchTheWeb() {
        XCTAssertEqual(ProfileImageRejection.noFace.backgroundText, "This picture can’t be used.")
        XCTAssertEqual(ProfileImageRejection.aiGenerated.backgroundText, "This picture can’t be used.")
        XCTAssertEqual(ProfileImageRejection.explicit.backgroundText, "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.")
        XCTAssertEqual(ProfileImageRejection.guidelines.backgroundText, "This picture breaks the community guidelines.")
        XCTAssertEqual(ProfileImageRejection.unavailable.backgroundText, "Pictures can’t be checked right now. Try again in a few minutes.")
        XCTAssertEqual(ProfileImageRejection.accountRequired.backgroundText, "Create an account to add a background.")
        XCTAssertEqual(ProfileImageRejection.from(raw: "422: image_variants_mismatch"), .invalid)
        XCTAssertEqual(ProfileImageRejection.from(raw: "422: image_not_allowed"), .notAllowed)
        XCTAssertEqual(ProfileBackgroundCopy.audience(.private), "Private · seen by people you’ve met")
        XCTAssertEqual(ProfileBackgroundCopy.audience(.public), "Public · seen by everyone")
        XCTAssertEqual(ProfileBackgroundCopy.chooseAccessibility(.public), "Choose a public background")
        XCTAssertEqual(ProfileBackgroundCopy.repositionAccessibility(.private), "Reposition private background")
        XCTAssertEqual(ProfileBackgroundCopy.removeAccessibility(.public), "Remove public background")
        XCTAssertEqual(ProfileBackgroundCopy.stepProgress, "Step 3 of 4 · optional")
        XCTAssertEqual(ProfileBackgroundCopy.stepNext(any: false), "Skip for now")
        XCTAssertEqual(ProfileBackgroundCopy.stepNext(any: true), "Continue")
        XCTAssertEqual(ProfileMediaKind.picture.title, "Profile pictures")
        XCTAssertEqual(ProfileMediaKind.background.closeLabel, "Close backgrounds")
        XCTAssertEqual(ProfileMediaKind.picture.editLabel, "Change profile pictures")
        XCTAssertEqual(ProfileMediaKind.background.editLabel, "Change background")
        XCTAssertEqual(ProfileMediaKind.pictureChooseLabel(.empty), "Add")
        XCTAssertEqual(ProfileMediaKind.pictureChooseLabel(.done(preview: "p", ai: false)), "Replace")
        XCTAssertEqual(ProfileMediaKind.pictureChooseLabel(.rejected(preview: nil, reason: .invalid)), "Choose another")
        XCTAssertEqual(ProfileMediaKind.pictureStatus(.done(preview: "p", ai: true)), "Saved. Labelled “AI generated”.")
    }

    func testPickerStateLabels() {
        let empty = BackgroundPickerState.empty
        XCTAssertEqual(empty.chooseLabel(compact: false), "Choose a picture")
        XCTAssertEqual(empty.chooseLabel(compact: true), "Add")
        let done = BackgroundPickerState.done(preview: "h", card: "c", crop: .default, ai: true)
        XCTAssertEqual(done.chooseLabel(compact: false), "Change picture")
        XCTAssertEqual(done.chooseLabel(compact: true), "Replace")
        XCTAssertEqual(done.statusText, "Saved. It’s labelled “AI generated”.")
        let cropping = BackgroundPickerState.cropping(preview: "h", point: .center, fresh: true)
        XCTAssertTrue(cropping.editing)
        XCTAssertFalse(cropping.showsChoose)
        XCTAssertEqual(cropping.statusText, "Drag and zoom to choose your profile header. Only the part in the frame is uploaded; People cards show its middle.")
        XCTAssertTrue(BackgroundPickerState.rejected(preview: "h", point: .center, reason: .unavailable).showsRetry)
        XCTAssertFalse(BackgroundPickerState.rejected(preview: "h", point: .center, reason: .explicit).showsRetry)
        XCTAssertFalse(BackgroundPickerState.rejected(preview: nil, point: nil, reason: .invalid).editing)
        XCTAssertEqual(BackgroundPickerState.checking(preview: "h", point: .center).statusText, "Checking your picture…")
        XCTAssertTrue(BackgroundPickerState.preparing.busy)
    }

    // MARK: Picker model

    final class FakeBackgrounds: ProfileBackgroundBackend {
        var saved: [BackgroundKind: ProfileBackground] = [:]
        var error: CoreError?
        var ai = false
        var sets = 0
        var repositions: [BackgroundCrop] = []
        let profileImageStore: ProfileImageStore
        init(store: ProfileImageStore) { profileImageStore = store }
        func currentBackground(_ kind: BackgroundKind) -> ProfileBackground? { saved[kind] }
        func setBackground(_ kind: BackgroundKind, _ picture: PreparedBackground, crop: BackgroundCrop) async throws -> Bool {
            if let error { throw error }
            sets += 1
            saved[kind] = ProfileBackground(card: profileImageStore.add(picture.card, name: "card"),
                                            header: profileImageStore.add(picture.header, name: "header"), crop: crop, ai: ai)
            return ai
        }
        func repositionBackground(_ kind: BackgroundKind, crop: BackgroundCrop) async throws {
            if let error { throw error }
            repositions.append(crop)
            saved[kind]?.crop = crop
        }
        func removeBackground(_ kind: BackgroundKind) async throws {
            if let error { throw error }
            saved[kind] = nil
        }
    }

    actor Crops {
        var all: [(Data, CropPoint)] = []
        func add(_ data: Data, _ point: CropPoint) { all.append((data, point)) }
    }

    func testPickerChooseCropSaveRejectRetryRepositionAndRemove() async {
        let backgrounds = FakeBackgrounds(store: store)
        let crops = Crops()
        let picker = ProfileBackgroundPickerModel(kind: .public, backend: backgrounds) { data, point in
            await crops.add(data, point)
            return Self.picture
        }
        XCTAssertEqual(picker.state, .empty)
        await picker.choose { Data("source".utf8) }
        guard case .cropping(let preview, .center, true) = picker.state else { return XCTFail("cropping a new picture") }
        XCTAssertEqual(store.data(preview), Data("source".utf8), "the editor shows the chosen picture (in memory only)")
        backgrounds.error = CoreError("422: image_explicit")
        await picker.save(Self.moved.header)
        XCTAssertEqual(picker.state, .rejected(preview: preview, point: Self.moved.header, reason: .explicit))
        XCTAssertFalse(picker.canRetry)
        backgrounds.error = CoreError("503: image_check_unavailable")
        await picker.save()
        XCTAssertTrue(picker.state.showsRetry)
        XCTAssertTrue(picker.canRetry)
        backgrounds.error = nil
        backgrounds.ai = true
        await picker.save()
        // Only the crop was prepared (once) and saved with both stored crops centred.
        let prepared = await crops.all
        XCTAssertEqual(prepared.map(\.1), [Self.moved.header])
        let saved = backgrounds.saved[.public]!
        XCTAssertEqual(saved.crop, .default)
        XCTAssertEqual(picker.state, .done(preview: saved.header, card: saved.card, crop: .default, ai: true))
        XCTAssertEqual(backgrounds.sets, 1)
        // Reposition: the same editor on the saved header size; saving uploads a new crop of it.
        picker.reposition()
        guard case .cropping(let again, .center, false) = picker.state else { return XCTFail("repositioning") }
        XCTAssertEqual(store.data(again), Self.picture.header)
        await picker.save(CropPoint(x: 0.5, y: 0, zoom: 2))
        XCTAssertEqual(backgrounds.sets, 2)
        XCTAssertEqual(backgrounds.repositions, [], "no crop-only reposition any more")
        let afterReposition = await crops.all
        XCTAssertEqual(afterReposition.last?.0, Self.picture.header)
        // Cancel a crop: back to the saved one.
        picker.reposition()
        picker.reset()
        XCTAssertTrue(picker.state.isDone)
        await picker.remove()
        XCTAssertEqual(picker.state, .empty)
    }

    func testRepositioningAnOlderBackgroundStartsFromItsHeaderCrop() {
        let backgrounds = FakeBackgrounds(store: store)
        backgrounds.saved[.private] = ProfileBackground(card: store.add(Data("c".utf8), name: "c"),
                                                        header: store.add(Data("whole".utf8), name: "h"), crop: Self.moved)
        let picker = ProfileBackgroundPickerModel(kind: .private, backend: backgrounds) { _, _ in Self.picture }
        picker.reposition()
        guard case .cropping(let preview, let point, false) = picker.state else { return XCTFail("repositioning") }
        XCTAssertEqual(point, Self.moved.header)
        XCTAssertEqual(store.data(preview), Data("whole".utf8))
    }

    func testPickerRejectsAnUnreadablePictureAndKeepsTheSavedOneWhenRemoveFails() async {
        struct Unreadable: Error {}
        let backgrounds = FakeBackgrounds(store: store)
        backgrounds.saved[.private] = ProfileBackground(card: "c", header: "h", crop: Self.moved)
        let picker = ProfileBackgroundPickerModel(kind: .private, backend: backgrounds, validate: { _ in throw Unreadable() }) { _, _ in throw Unreadable() }
        XCTAssertEqual(picker.state, .done(preview: "h", card: "c", crop: Self.moved, ai: false))
        backgrounds.error = CoreError("500: server_error")
        await picker.remove()
        XCTAssertTrue(picker.state.isDone, "a failed remove keeps the saved one")
        backgrounds.error = nil
        await picker.choose { Data("x".utf8) }
        XCTAssertEqual(picker.state, .rejected(preview: nil, point: nil, reason: .invalid))
        picker.reset()
        // Another place changed it: the picker follows while idle.
        backgrounds.saved[.private] = nil
        picker.follow()
        XCTAssertEqual(picker.state, .empty)
    }

    // MARK: Live flows

    func testOwnBackgroundsLoadAfterSignInAndShowPrivateFirst() async throws {
        bridge.backgroundStatus["me"] = [
            "public": ["version": 2, "ai": true, "crop": Self.moved.wire],
            "private": ["key": "k", "ai": false, "crop": BackgroundCrop.default.wire],
        ]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.ownBackgrounds.count == 2 }
        XCTAssertEqual(store.data(live.ownBackgrounds[.private]?.card), Data("bg-me-private-card".utf8))
        XCTAssertEqual(store.data(live.ownBackgrounds[.private]?.header), Data("bg-me-private-header".utf8))
        XCTAssertEqual(live.ownBackgrounds[.public]?.crop, Self.moved)
        XCTAssertEqual(live.ownBackgrounds[.public]?.ai, true)
        XCTAssertEqual(live.ownBackground, live.ownBackgrounds[.private])
        XCTAssertEqual(live.ownPublicBackground, live.ownBackgrounds[.public])
        try await live.removeBackground(.private)
        XCTAssertEqual(bridge.args(of: "profile_background_remove")?["kind"], "private")
        XCTAssertEqual(live.ownBackground, live.ownBackgrounds[.public], "the public one shows next")
        try await live.signOut()
        XCTAssertNil(live.ownBackground)
        XCTAssertTrue(live.ownBackgrounds.isEmpty)
        XCTAssertEqual(store.count, 0, "no picture stays after sign out")
    }

    func testSetSendsTheCardAsBase64TheHeaderAsBytesAndTheCropOnTheWire() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.posts != nil }
        // Without the app's on-device check nothing is sent.
        do {
            _ = try await live.setBackground(.private, Self.picture, crop: Self.moved)
            XCTFail("a private background needs the on-device check")
        } catch {
            XCTAssertEqual(ProfileImageRejection.from(error), .unavailable)
        }
        XCTAssertFalse(bridge.ops().contains("private_profile_background_set_checked"))
        final class Checked: @unchecked Sendable { var pictures: [PreparedBackground] = [] }
        let checked = Checked()
        live.privateBackgroundEvidence = { picture in
            checked.pictures.append(picture)
            return ["challenge_id": "c", "key_id": "k", "assertion": "a"]
        }
        bridge.backgroundSetResult = ["kind": "private", "ai": false]
        let ai = try await live.setBackground(.private, Self.picture, crop: Self.moved)
        XCTAssertFalse(ai, "nothing on the server sees a private background: no AI label")
        XCTAssertEqual(checked.pictures, [Self.picture])
        // The private one never takes the server-check op that would carry plaintext.
        XCTAssertFalse(bridge.ops().contains("profile_background_set"))
        let call = try XCTUnwrap(bridge.calls.last { $0.op == "private_profile_background_set_checked" })
        XCTAssertNil(call.args["kind"].string)
        XCTAssertEqual(call.args["evidence"]["assertion"], "a")
        XCTAssertEqual(call.args["card"].string, Self.picture.card.base64EncodedString())
        XCTAssertEqual(call.args["crop"], Self.moved.wire)
        XCTAssertEqual(call.bytes, Self.picture.header)
        XCTAssertEqual(store.data(live.ownBackgrounds[.private]?.header), Self.picture.header)
        try await live.repositionBackground(.private, crop: .default)
        XCTAssertEqual(bridge.args(of: "profile_background_crop")?["crop"], BackgroundCrop.default.wire)
        XCTAssertEqual(live.ownBackgrounds[.private]?.crop, .default)
        XCTAssertEqual(bridge.ops().filter { $0 == "private_profile_background_set_checked" }.count, 1, "reposition never uploads again")
    }

    func testGuestsCannotSetBackgrounds() async throws {
        let live = session()
        try await live.connectDevice(.connect)
        XCTAssertFalse(live.profileBackgroundsAvailable)
        do {
            _ = try await live.setBackground(.public, Self.picture, crop: .default)
            XCTFail("guests have no backgrounds")
        } catch {
            XCTAssertEqual(ProfileImageRejection.from(error), .accountRequired)
        }
        XCTAssertFalse(bridge.ops().contains("profile_background_set"))
    }

    func testPeoplesBackgroundsPrivateElsePublicAndTheHeaderOnOpen() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.posts != nil && live.peerBackgroundRefresh == nil }
        bridge.connections = [
            ["peer": ["id": "p2", "username": "mika_42"], "close": false],
            ["peer": ["id": "p3", "username": "noa"], "close": false],
            ["peer": ["id": "p4", "username": "sam"], "close": false],
        ]
        bridge.backgroundStatus["p2"] = ["public": ["version": 1, "ai": true, "crop": .null],
                                         "private": ["key": "k2", "ai": false, "crop": Self.moved.wire]]
        bridge.backgroundStatus["p3"] = ["public": ["version": 5, "ai": true, "crop": Self.moved.wire], "private": .null]
        try await live.refreshConnections()
        await waitUntil { live.peerBackgroundRefresh == nil }
        await live.refreshPeerBackgrounds()
        let mika = try XCTUnwrap(live.person("acct:p2")?.background)
        XCTAssertEqual(store.data(mika.card), Data("bg-p2-private-card".utf8))
        XCTAssertEqual(mika.crop, Self.moved)
        XCTAssertFalse(mika.ai)
        let noa = try XCTUnwrap(live.person("acct:p3")?.background)
        XCTAssertEqual(store.data(noa.card), Data("bg-p3-public-card".utf8))
        XCTAssertTrue(noa.ai)
        XCTAssertEqual(live.person("acct:p3")?.asPerson.background, noa)
        XCTAssertNil(live.person("acct:p4")?.background, "none: the default style")
        // Unchanged status: no second download; a private reposition only moves the crop.
        let fetches = bridge.ops().filter { $0 == "profile_background" }.count
        bridge.backgroundStatus["p2"]?["private"]["crop"] = BackgroundCrop.default.wire
        await live.refreshPeerBackgrounds()
        XCTAssertEqual(bridge.ops().filter { $0 == "profile_background" }.count, fetches)
        XCTAssertEqual(live.person("acct:p2")?.background?.crop, .default)
        // Opening a profile loads the sharp header size once.
        await live.loadBackgroundHeader("acct:p3")
        XCTAssertEqual(store.data(live.person("acct:p3")?.background?.header), Data("bg-p3-public-header".utf8))
        XCTAssertEqual(bridge.args(of: "profile_background")?["size"], "header")
        let headers = bridge.ops().filter { $0 == "profile_background" }.count
        await live.loadBackgroundHeader("acct:p3")
        XCTAssertEqual(bridge.ops().filter { $0 == "profile_background" }.count, headers, "the header is fetched once")
        // Removed: back to the default style.
        bridge.backgroundStatus["p3"] = ["public": .null, "private": .null]
        await live.refreshPeerBackgrounds()
        XCTAssertNil(live.person("acct:p3")?.background)
        await live.loadBackgroundHeader("marco")
        try await live.signOut()
        XCTAssertEqual(store.count, 0)
    }
}
