// Profile images: the processing sizes and avatar crop, the core error → sentence table (exact
// web strings), the picker states and copy, which picture a person shows (status → image), and
// the live flows against the fake core (own images after sign-in, set/remove, people's pictures,
// the signup photo steps, sign out).
//
// Web counterparts: frontend/src/lib/profile-images.ts, ProfileImagePicker.tsx, ProfilePhotosStep.tsx,
// frontend/src/lib/backend/real.ts, frontend/tests/components/profile-image-picker.spec.ts
import XCTest
@testable import SocialHubKit

@MainActor
final class ProfileImagesTests: XCTestCase {
    var bridge: FakeBridge!
    var store: ProfileImageStore!

    override func setUp() async throws {
        bridge = FakeBridge()
        store = ProfileImageStore()
    }

    func session(profile: String? = "ari") -> LiveSession {
        let defaults = UserDefaults(suiteName: "ProfileImagesTests-\(UUID().uuidString)")!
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

    nonisolated static let photo = PreparedProfilePicture(small: Data("small".utf8), medium: Data("medium".utf8),
                                                          large: Data("large".utf8), width: 2048, height: 1536)

    // MARK: Processing math

    func testVariantSizesKeepTheAspectRatioAndNeverUpscale() {
        let landscape = ProfileImageLimits.sizes(width: 4032, height: 3024)
        XCTAssertEqual(landscape.thumb, PixelSize(width: 480, height: 360))
        XCTAssertEqual(landscape.large, PixelSize(width: 1280, height: 960))
        let portrait = ProfileImageLimits.sizes(width: 3024, height: 4032)
        XCTAssertEqual(portrait.thumb, PixelSize(width: 360, height: 480))
        XCTAssertEqual(portrait.large, PixelSize(width: 960, height: 1280))
        let small = ProfileImageLimits.sizes(width: 300, height: 200)
        XCTAssertEqual(small.thumb, PixelSize(width: 300, height: 200), "never upscaled")
        XCTAssertEqual(small.large, PixelSize(width: 300, height: 200))
        let tall = ProfileImageLimits.sizes(width: 1000, height: 1500)
        XCTAssertEqual(tall.thumb, PixelSize(width: 320, height: 480))
        XCTAssertEqual(tall.large, PixelSize(width: 853, height: 1280))
        XCTAssertEqual(ProfileImageLimits.thumbEdge, 480)
        XCTAssertEqual(ProfileImageLimits.largeEdge, 1280)
        XCTAssertEqual(ProfileImageLimits.thumbMaxBytes, 1024 * 1024)
        XCTAssertEqual(ProfileImageLimits.largeMaxBytes, 2 * 1024 * 1024)
        XCTAssertEqual(ProfileImageLimits.maxFileBytes, 40 * 1024 * 1024)
    }

    func testAvatarCropIsTheCentredSquare() {
        XCTAssertEqual(ProfileImageLimits.avatarCrop(width: 480, height: 360), PixelRect(x: 60, y: 0, width: 360, height: 360))
        XCTAssertEqual(ProfileImageLimits.avatarCrop(width: 360, height: 480), PixelRect(x: 0, y: 60, width: 360, height: 360))
        XCTAssertEqual(ProfileImageLimits.avatarCrop(width: 300, height: 300), PixelRect(x: 0, y: 0, width: 300, height: 300))
        XCTAssertEqual(ProfileImageLimits.avatarCrop(width: 481, height: 360), PixelRect(x: 60, y: 0, width: 360, height: 360))
    }

    func testAcceptedTypesMatchTheWebAcceptList() {
        for type in ["public.jpeg", "public.png", "org.webmproject.webp", "public.heic", "public.heif"] {
            XCTAssertTrue(ProfileImageLimits.accepts(type: type), type)
        }
        XCTAssertFalse(ProfileImageLimits.accepts(type: "com.compuserve.gif"), "no GIF profile photos")
        XCTAssertFalse(ProfileImageLimits.accepts(type: "public.svg-image"))
        XCTAssertEqual(ProfilePhotoError.unsupported.errorDescription, "Choose a JPEG, PNG, WebP or HEIC photo.")
        XCTAssertEqual(ProfilePhotoError.tooLarge.errorDescription, "A photo can be up to 40 MB.")
    }

    // MARK: Error codes → text

    func testCoreErrorsMapToTheWebRejections() {
        let cases: [(String, ProfileImageRejection)] = [
            ("422: image_no_face", .noFace),
            ("422: image_explicit", .explicit),
            ("422: image_guidelines", .guidelines),
            ("422: image_variants_mismatch", .invalid),
            ("422: image_not_allowed", .notAllowed),
            ("503: image_check_unavailable", .unavailable),
            ("503: image_check_paused", .paused),
            ("503: upstream", .unavailable),
            ("403: account_required", .accountRequired),
            ("403: account_suspended", .suspended),
            ("invalid_image", .invalid),
            ("500: boom", .failed),
            ("transport_failed", .failed),
        ]
        for (raw, reason) in cases {
            XCTAssertEqual(ProfileImageRejection.from(CoreError(raw)), reason, raw)
        }
    }

    func testRejectionTextsAreTheWebSentences() {
        XCTAssertEqual(ProfileImageRejection.noFace.text, "We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.")
        XCTAssertEqual(ProfileImageRejection.explicit.text, "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.")
        XCTAssertEqual(ProfileImageRejection.guidelines.text, "This picture breaks the community guidelines.")
        XCTAssertEqual(ProfileImageRejection.invalid.text, "This picture couldn’t be prepared. Try another one.")
        XCTAssertEqual(ProfileImageRejection.notAllowed.text, "This picture can’t be used.")
        XCTAssertEqual(ProfileImageRejection.unavailable.text, "Pictures can’t be checked right now. Try again in a few minutes.")
        XCTAssertEqual(ProfileImageRejection.paused.text,
                       "Photo checks are paused on our side, so this picture wasn’t saved. We’ve been alerted and are fixing it; you don’t need to keep trying.")
        XCTAssertFalse(ProfileImageRejection.paused.retryable, "no endless try again")
        XCTAssertEqual(ProfileImageRejection.suspended.text, "Your account is suspended and will be reviewed.")
        XCTAssertEqual(ProfileImageRejection.accountRequired.text, "Create an account to add profile photos.")
        XCTAssertEqual(ProfileImageRejection.failed.text, "This picture couldn’t be saved. Try again.")
        XCTAssertEqual(ProfileImageRejection.allCases.filter(\.linksGuidelines), [.guidelines])
        XCTAssertEqual(Set(ProfileImageRejection.allCases.filter(\.retryable)), [.unavailable, .failed])
    }

    // MARK: Picker states and copy

    func testPickerStateLabels() {
        XCTAssertEqual(ProfileImagePickerState.empty.chooseLabel, "Choose a photo")
        XCTAssertTrue(ProfileImagePickerState.empty.choosePrimary)
        XCTAssertEqual(ProfileImagePickerState.preparing.statusText, "Preparing your photo…")
        XCTAssertTrue(ProfileImagePickerState.preparing.busy)
        let cropping = ProfileImagePickerState.cropping(preview: "p", point: .center, fresh: true)
        XCTAssertTrue(cropping.showsUse)
        XCTAssertTrue(cropping.cropping)
        XCTAssertFalse(cropping.showsChoose, "nothing else to choose while cropping")
        XCTAssertEqual(cropping.useLabel, "Use this photo")
        XCTAssertEqual(ProfileImagePickerState.cropping(preview: "p", point: .center, fresh: false).useLabel, "Save position")
        XCTAssertEqual(cropping.statusText, "Drag and zoom. Only the square is uploaded; the circle is what your picture shows.")
        let checking = ProfileImagePickerState.checking(preview: "p")
        XCTAssertEqual(checking.statusText, "Checking your photo…")
        XCTAssertTrue(checking.busy)
        XCTAssertFalse(checking.showsUse)
        XCTAssertTrue(ProfileImagePickerState.rejected(preview: "p", reason: .unavailable).showsRetry)
        XCTAssertTrue(ProfileImagePickerState.rejected(preview: "p", reason: .failed).showsRetry)
        XCTAssertFalse(ProfileImagePickerState.rejected(preview: nil, reason: .failed).showsRetry, "no photo to try again with")
        XCTAssertFalse(ProfileImagePickerState.rejected(preview: "p", reason: .noFace).showsRetry)
        let done = ProfileImagePickerState.done(preview: "p", ai: false)
        XCTAssertEqual(done.statusText, "Saved.")
        XCTAssertEqual(done.chooseLabel, "Change photo")
        XCTAssertTrue(done.showsRemove)
        XCTAssertFalse(done.showsAiLabel)
        let ai = ProfileImagePickerState.done(preview: "p", ai: true)
        XCTAssertEqual(ai.statusText, "Saved.")
        XCTAssertFalse(ai.showsAiLabel)
        XCTAssertEqual(ai.step, "done")
    }

    /// Owner, 19 Dec 2026: no outside service looks at a profile picture, so no picture is refused
    /// as AI-generated (an old server's `image_ai_generated` reads as a plain failure) and none
    /// carries the AI label, whatever an older state says.
    func testProfilePicturesAreNeverRefusedOrLabelledAsAi() {
        XCTAssertEqual(ProfileImageRejection.from(raw: "422: image_ai_generated"), .failed)
        XCTAssertFalse(ProfileImageRejection.allCases.map(\.rawValue).contains("ai_generated"))
        let ai = ProfileImagePickerState.done(preview: "p", ai: true)
        XCTAssertFalse(ai.showsAiLabel(for: .private))
        XCTAssertFalse(ai.showsAiLabel(for: .public))
        XCTAssertEqual(ai.statusText, "Saved.")
    }

    func testCopyIsTheWebWording() {
        XCTAssertEqual(ProfileImageCopy.title(.private), "Private photo")
        XCTAssertEqual(ProfileImageCopy.title(.public), "Public photo")
        XCTAssertEqual(ProfileImageCopy.removeAccessibility(.private), "Remove private photo")
        XCTAssertEqual(ProfileImageCopy.chooseAccessibility(.public), "Choose a public photo")
        XCTAssertEqual(ProfileImageCopy.note(.private), "Checked on this device, then end-to-end encrypted. Only people you’ve met can see it.")
        XCTAssertEqual(ProfileImageCopy.note(.public), "Checked once when you upload it. Anyone can see it.")
        // Step 1 is the public picture, step 2 the private name with the face photo (web ProfilePhotosStep.tsx).
        XCTAssertEqual(ProfileImageCopy.stepTitle(.private), "Add a photo of your face")
        XCTAssertEqual(ProfileImageCopy.stepTitle(.public), "Add a public photo")
        XCTAssertEqual(ProfileImageCopy.stepLead(.private), "Add your private name and a clear photo of yourself to continue. People you’ve met will see both.")
        XCTAssertEqual(ProfileImageCopy.stepProgress(.public), "Step 1 of 5 · optional")
        XCTAssertEqual(ProfileImageCopy.stepProgress(.private), "Step 2 of 5 · photo required")
        XCTAssertEqual(ProfileImageCopy.shortLine(.private), "Only people you've met see it, encrypted.")
        XCTAssertEqual(ProfileImageCopy.shortLine(.public), "Everyone sees this. Any picture that feels like you.")
        XCTAssertEqual(ProfileImageCopy.protectLink, "How we protect it")
        XCTAssertTrue(ProfileImageCopy.protectBody(phone: true).hasPrefix("Your phone checks"))
        XCTAssertTrue(ProfileImageCopy.protectBody(phone: false).hasPrefix("Your device checks"))
        XCTAssertFalse(ProfileImageCopy.protectBody(phone: true).localizedCaseInsensitiveContains("never goes to the cloud"))
        XCTAssertEqual(ProfileImageCopy.ratherNot, "I'd rather not")
        XCTAssertEqual(ProfileImageCopy.photoButton(.empty), "Choose a photo")
        XCTAssertEqual(ProfileImageCopy.photoButton(.done(preview: "p", ai: false)), "Change photo")
        XCTAssertEqual(ProfileImageCopy.skip, "Skip for now")
        XCTAssertEqual(ProfileImageCopy.next(.private), "Continue")
        XCTAssertEqual(ProfileImageCopy.next(.public), "Continue")
        XCTAssertEqual(ProfileImageCopy.stepLater(.private), "You can change both any time in Edit profile.")
        XCTAssertEqual(ProfileImageCopy.stepLater(.public), "You can change or remove it any time in Edit profile.")
        XCTAssertEqual(ProfileImageCopy.editLead, "Your private name and photo are for people you meet; your username and public photo are what everyone sees.")
    }

    // MARK: Which picture shows

    func testStatusDecidesTheShownPicture() {
        let none = ProfileImageStatus(["public": .null, "private": false])
        XCTAssertNil(none.shownKind)
        XCTAssertFalse(none.shownAi)
        let publicAi = ProfileImageStatus(["public": ["version": 3, "ai": true, "ai_generated": .number(0.93)], "private": false])
        XCTAssertEqual(publicAi.shownKind, ProfileImageKind.public)
        XCTAssertTrue(publicAi.shownAi)
        XCTAssertEqual(publicAi.publicImage?.aiGenerated, 0.93)
        XCTAssertEqual(publicAi.shownKey, "public:3")
        let both = ProfileImageStatus(["public": ["version": 3, "ai": true], "private": true])
        XCTAssertEqual(both.shownKind, .private, "a connection sees the private photo")
        XCTAssertFalse(both.shownAi, "the AI label belongs to the public picture only")
        XCTAssertNotEqual(both.shownKey, publicAi.shownKey)
    }

    func testOwnAvatarPrivateElsePublicElseGeneratedPersonIconWithoutIdentity() {
        XCTAssertEqual(ProfileAvatar.own(signedIn: false, hasIdentity: false, privatePath: nil, publicPath: nil, publicAi: false), .personIcon)
        XCTAssertEqual(ProfileAvatar.own(signedIn: false, hasIdentity: true, privatePath: "a", publicPath: "b", publicAi: true), .generated,
                       "a guest with an identity shows its generated avatar")
        XCTAssertEqual(ProfileAvatar.own(signedIn: true, hasIdentity: true, privatePath: "a", publicPath: "b", publicAi: true), .picture(path: "a", ai: false))
        XCTAssertEqual(ProfileAvatar.own(signedIn: true, hasIdentity: true, privatePath: nil, publicPath: "b", publicAi: true), .picture(path: "b", ai: true))
        XCTAssertEqual(ProfileAvatar.own(signedIn: true, hasIdentity: true, privatePath: nil, publicPath: nil, publicAi: false), .generated)
        XCTAssertEqual(ProfileAvatar.person(path: nil, ai: true), .generated)
        XCTAssertTrue(ProfileAvatar.person(path: "x", ai: true).ai)
    }

    // MARK: Own devices (docs/specs/profile-images.md "Own devices", Marco 7 Dec 2026)

    func testAPendingPrivatePictureShowsNothingYetNeverThePublicOne() {
        let pending = ProfileImageStatus(["public": ["version": 3, "ai": false], "private": false, "pending": true])
        XCTAssertTrue(pending.pending)
        XCTAssertNil(pending.shownKind, "not the public picture")
        XCTAssertEqual(pending.shownKey, "pending")
        let shown = ProfileImageStatus(["public": ["version": 3, "ai": false], "private": true, "private_key": "abc", "pending": false])
        XCTAssertEqual(shown.privateKey, "abc")
        XCTAssertEqual(shown.shownKind, .private)
        XCTAssertFalse(ProfileImageStatus(["public": .null, "private": true, "pending": true]).pending,
                       "a picture this device shows is not pending")
        let background = ProfileBackgroundStatus(["public": ["version": 1, "ai": false, "crop": BackgroundCrop.default.wire],
                                                  "private": .null, "pending": true])
        XCTAssertNil(background.shownKind)
        XCTAssertEqual(background.shownKey, "pending")
        XCTAssertTrue(ProfileBackground.loading.isLoading)
    }

    func testThePendingOwnAvatarIsLoading() {
        let avatar = ProfileAvatar.own(signedIn: true, hasIdentity: true, privatePath: nil, publicPath: "b", publicAi: true, privatePending: true)
        XCTAssertEqual(avatar, .loading)
        XCTAssertEqual(avatar.path, ProfileImageStore.loadingPath)
        XCTAssertFalse(avatar.ai)
        XCTAssertTrue(ProfileImageStore.isLoading(avatar.path))
        XCTAssertFalse(ProfileImageStore.isPath(avatar.path), "no stored picture behind it")
    }

    func testPendingRetriesBackOffFromFiveSecondsToAMinute() {
        XCTAssertEqual((0...6).map { PrivateMediaLoading.retryDelay(attempt: $0) },
                       [.seconds(5), .seconds(10), .seconds(20), .seconds(40), .seconds(60), .seconds(60), .seconds(60)])
    }

    func testAPictureReplacedOnAnotherOwnDeviceShowsLoadingThenTheNewOneNeverThePublicOne() async throws {
        bridge.imageStatus["me"] = ["public": ["version": 2, "ai": false], "private": true, "private_key": "k1"]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.ownProfileImages.count == 2 }
        let first = live.ownProfileImages[.private]!.path
        XCTAssertEqual(live.ownAvatar, .picture(path: first, ai: false))
        // Nothing changed: no new download.
        let fetches = bridge.ops().filter { $0 == "profile_image" }.count
        await live.refreshOwnProfileImages()
        XCTAssertEqual(bridge.ops().filter { $0 == "profile_image" }.count, fetches)
        // Replaced on the iPhone, keys not on this iPad yet: loading, not the public picture.
        bridge.imageStatus["me"] = ["public": ["version": 2, "ai": false], "private": false, "pending": true]
        await live.refreshOwnProfileImages()
        XCTAssertEqual(live.ownAvatar, .loading)
        XCTAssertTrue(live.ownPrivateImagePending)
        XCTAssertNotNil(live.ownProfileImages[.public], "the public picture stays for the public view")
        // The keys arrived but the download fails for now: still loading.
        bridge.imageStatus["me"] = ["public": ["version": 2, "ai": false], "private": true, "private_key": "k2"]
        bridge.failing["profile_image"] = "503: unavailable"
        await live.refreshOwnProfileImages()
        XCTAssertEqual(live.ownAvatar, .loading)
        // Then it downloads: the new private picture.
        bridge.failing["profile_image"] = nil
        await live.refreshOwnProfileImages()
        XCTAssertFalse(live.ownPrivateImagePending)
        let second = try XCTUnwrap(live.ownProfileImages[.private]?.path)
        XCTAssertNotEqual(second, first)
        XCTAssertEqual(live.ownAvatar, .picture(path: second, ai: false))
        // Removed on the other device: the public picture (nothing private exists any more).
        bridge.imageStatus["me"] = ["public": ["version": 2, "ai": false], "private": false]
        await live.refreshOwnProfileImages()
        XCTAssertEqual(live.ownAvatar, .picture(path: live.ownProfileImages[.public]!.path, ai: false))
    }

    func testAConnectionsNewerPrivatePictureOnItsWayShowsLoading() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.posts != nil && live.peerImageRefresh == nil }
        bridge.connections = [["peer": ["id": "p2", "username": "mika_42"], "close": false]]
        bridge.imageStatus["p2"] = ["public": ["version": 1, "ai": true], "private": false, "pending": true]
        try await live.refreshConnections()
        await waitUntil { live.peerImageRefresh == nil }
        await live.refreshPeerImages()
        let mika = try XCTUnwrap(live.person("acct:p2"))
        XCTAssertEqual(mika.picture, ProfileImageStore.loadingPath, "loading, not their public picture")
        XCTAssertNotEqual(mika.pictureAi, true)
        bridge.imageStatus["p2"] = ["public": ["version": 1, "ai": true], "private": true]
        await live.refreshPeerImages()
        let shown = try XCTUnwrap(live.person("acct:p2")?.picture)
        XCTAssertTrue(ProfileImageStore.isPath(shown))
        XCTAssertEqual(store.data(shown), Data("p2-private-small".utf8))
    }

    // MARK: Live flows

    func testOwnImagesLoadAfterSignInAndShowPrivateFirst() async throws {
        bridge.imageStatus["me"] = ["public": ["version": 2, "ai": true], "private": true]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.ownProfileImages.count == 2 }
        XCTAssertEqual(store.data(live.ownProfileImages[.private]?.path), Data("me-private-small".utf8))
        XCTAssertEqual(live.ownProfileImages[.public]?.ai, true)
        XCTAssertEqual(live.ownAvatar, .picture(path: live.ownProfileImages[.private]!.path, ai: false))
        try await live.removeProfileImage(.private)
        XCTAssertEqual(bridge.args(of: "profile_image_remove")?["kind"], "private")
        XCTAssertEqual(live.ownAvatar.ai, true, "the public AI picture shows with its label")
        try await live.signOut()
        XCTAssertEqual(live.ownAvatar, .personIcon)
        XCTAssertEqual(store.count, 0, "no picture stays after sign out")
    }

    func testSetSendsSmallAndMediumAsBase64AndTheLargeAsBytes() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.posts != nil }
        bridge.imageSetResult = ["kind": "public", "ai": true, "version": 4]
        let ai = try await live.setProfileImage(.public, Self.photo)
        XCTAssertTrue(ai)
        let call = try XCTUnwrap(bridge.calls.last { $0.op == "profile_image_set" })
        XCTAssertEqual(call.args["kind"], "public")
        XCTAssertEqual(call.args["small"].string, Self.photo.small.base64EncodedString())
        XCTAssertEqual(call.args["medium"].string, Self.photo.medium.base64EncodedString())
        XCTAssertEqual(call.args["thumb"], .null, "no legacy thumb")
        XCTAssertEqual(call.bytes, Self.photo.large)
        let shown = try XCTUnwrap(live.ownProfileImages[.public]?.path)
        XCTAssertEqual(store.data(shown), Self.photo.small, "the avatar keeps the small size")
        XCTAssertFalse(live.ownPictureLegacy)
        // The bigger sizes are on this device already: no download.
        let fetches = bridge.ops().filter { $0 == "profile_image" }.count
        let medium = await live.profileImagePath(person: "me", shown: shown, size: .medium)
        let large = await live.profileImagePath(person: "me", shown: shown, size: .large)
        XCTAssertEqual(store.data(medium), Self.photo.medium)
        XCTAssertEqual(store.data(large), Self.photo.large)
        XCTAssertEqual(bridge.ops().filter { $0 == "profile_image" }.count, fetches)
        bridge.imageSetResult = ["kind": "private", "ai": true]
        live.privatePhotoEvidence = { _ in nil }
        let privateAi = try await live.setProfileImage(.private, Self.photo)
        XCTAssertFalse(privateAi, "only a public picture carries the AI label")
        XCTAssertTrue(bridge.ops().contains("private_profile_image_set_checked"))
    }

    func testGuestsCannotSetProfileImages() async throws {
        let live = session()
        try await live.connectDevice(.connect)
        XCTAssertFalse(live.profileImagesAvailable)
        do {
            _ = try await live.setProfileImage(.private, Self.photo)
            XCTFail("guests have no profile images")
        } catch {
            XCTAssertEqual(ProfileImageRejection.from(error), .accountRequired)
        }
        XCTAssertFalse(bridge.ops().contains("profile_image_set"))
    }

    func testPeoplesPicturesPrivateElsePublicWithTheAiLabel() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        // Signing in loads images, connections and the feed in the background: let that finish.
        await waitUntil { live.posts != nil && live.peerImageRefresh == nil }
        bridge.connections = [
            ["peer": ["id": "p2", "username": "mika_42"], "close": false],
            ["peer": ["id": "p3", "username": "noa"], "close": false],
            ["peer": ["id": "p4", "username": "sam"], "close": false],
        ]
        bridge.imageStatus["p2"] = ["public": ["version": 1, "ai": true], "private": true]
        bridge.imageStatus["p3"] = ["public": ["version": 5, "ai": true], "private": false]
        try await live.refreshConnections()
        await waitUntil { live.peerImageRefresh == nil }
        await live.refreshPeerImages()
        let mika = try XCTUnwrap(live.person("acct:p2"))
        XCTAssertEqual(store.data(mika.picture), Data("p2-private-small".utf8))
        XCTAssertFalse(mika.pictureAi)
        // The profile circle of a connection: their private picture's medium size.
        let mikaMedium = await live.profileImagePath(person: "acct:p2", shown: try XCTUnwrap(mika.picture), size: .medium)
        XCTAssertEqual(store.data(mikaMedium), Data("p2-private-medium".utf8))
        let noa = try XCTUnwrap(live.person("acct:p3"))
        XCTAssertEqual(store.data(noa.picture), Data("p3-public-small".utf8))
        XCTAssertTrue(noa.pictureAi)
        XCTAssertEqual(noa.asPerson.avatarAi, true)
        XCTAssertNil(live.person("acct:p4")?.picture, "no picture: initials")
        XCTAssertEqual(live.person("acct:p4")?.asPerson.avatar, "")
        // Unchanged status: no second thumb fetch.
        let fetches = bridge.ops().filter { $0 == "profile_image" }.count
        await live.refreshPeerImages()
        XCTAssertEqual(bridge.ops().filter { $0 == "profile_image" }.count, fetches)
        // A new public version is fetched again.
        bridge.imageStatus["p3"] = ["public": ["version": 6, "ai": false], "private": false]
        await live.refreshPeerImages()
        XCTAssertFalse(try XCTUnwrap(live.person("acct:p3")).pictureAi)
    }

    func testANewSignupOpensThePhotoStepsPublicThenPrivate() async throws {
        let live = session()
        try await live.signUp(email: "ari@example.org", username: "ari", password: "a long password!", verificationId: "ver1", code: "123456")
        // Owner design (23 Dec 2026): the public picture first, then the private name and face.
        XCTAssertEqual(live.signupPhotoStep, .public)
        live.nextSignupPhotoStep()
        XCTAssertEqual(live.signupPhotoStep, .private)
        live.nextSignupPhotoStep()
        XCTAssertNil(live.signupPhotoStep)
        XCTAssertTrue(live.signupBackgroundStep, "the backgrounds step follows the photos")
        XCTAssertFalse(live.signupInterestsStep)
        live.nextSignupPhotoStep()
        XCTAssertFalse(live.signupBackgroundStep)
        XCTAssertTrue(live.signupInterestsStep, "the interests step follows the backgrounds")
    }

    func testTheFacePhotoIsRequired() {
        XCTAssertTrue(SignupSteps.facePhotoRequired)
        XCTAssertFalse(SignupSteps.canLeaveFaceStep(photoSaved: false, lockdown: false, required: true))
        XCTAssertTrue(SignupSteps.canLeaveFaceStep(photoSaved: true, lockdown: false, required: true))
        XCTAssertTrue(SignupSteps.canLeaveFaceStep(photoSaved: false, lockdown: true, required: true))
        XCTAssertTrue(SignupSteps.asksAgainForFacePhoto(lockdown: false, required: true))
        XCTAssertFalse(SignupSteps.asksAgainForFacePhoto(lockdown: true, required: true))
        XCTAssertEqual(PrivateName.stepProgress(photoRequired: true), "Step 2 of 5 · photo required")
    }

    func testAnOptionalFacePhotoIsNeverAskedForAgain() {
        XCTAssertTrue(SignupSteps.canLeaveFaceStep(photoSaved: false, lockdown: false, required: false))
        XCTAssertFalse(SignupSteps.asksAgainForFacePhoto(lockdown: false, required: false))
        XCTAssertFalse(PrivateName.stepProgress(photoRequired: false).contains("required"))
    }

    func testLoggingInWithAPrivatePhotoDoesNotOpenThePhotoSteps() async throws {
        bridge.imageStatus["me"] = ["private": true, "private_key": "existing"]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await live.refreshOwnProfileImages()
        XCTAssertNil(live.signupPhotoStep)
    }

    func testLoggingInWithoutAPrivatePhotoOpensTheRequiredStep() async throws {
        bridge.imageStatus["me"] = ["private": false]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.signupPhotoStep == .private }
        XCTAssertEqual(live.signupPhotoStep, .private)
    }

    func testLoggingInWithoutAPrivatePhotoInLockdownDoesNotAskForIt() async throws {
        // docs/specs/lockdown.md LD-2: existing users without a face photo are not locked out.
        bridge.imageStatus["me"] = ["private": false]
        let live = session()
        live.lockdownOn = true
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await live.refreshOwnProfileImages()
        XCTAssertNil(live.signupPhotoStep)
    }

    func testLoggingInWithAPendingPrivatePhotoWaitsForIt() async throws {
        bridge.imageStatus["me"] = ["private": false, "pending": true]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.ownPrivateImagePending }
        XCTAssertTrue(live.ownPrivateImagePending)
        XCTAssertNil(live.signupPhotoStep)
    }

    // MARK: Sizes (docs/specs/profile-images.md "Sizes"; web tests/unit/profile-picture-sizes.spec.ts)

    func testThreeSizesByShortEdgeAndLargeByLongEdgeNeverUpscaled() {
        XCTAssertEqual(ProfileImageSize.allCases.map(\.edge), [160, 1024, 2048])
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 3024, height: 4032, size: .small), PixelSize(width: 160, height: 213))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 3024, height: 4032, size: .medium), PixelSize(width: 1024, height: 1365))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 3024, height: 4032, size: .large), PixelSize(width: 1536, height: 2048))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 4000, height: 2250, size: .small), PixelSize(width: 284, height: 160))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 4000, height: 2250, size: .large), PixelSize(width: 2048, height: 1152))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 500, height: 400, size: .medium), PixelSize(width: 500, height: 400))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 500, height: 400, size: .large), PixelSize(width: 500, height: 400))
        XCTAssertEqual(ProfileImageLimits.pictureSize(width: 10_000, height: 1000, size: .small), PixelSize(width: 640, height: 64))
        XCTAssertLessThanOrEqual(ProfileImageSize.large.maxBytes, 4 * 1024 * 1024, "the server takes at most 4 MiB")
    }

    func testRetinaAwareSizeSelection() {
        for scale in [1.0, 2.0, 3.0] { XCTAssertEqual(ProfileImageSize.forAvatar(points: 40, scale: scale), .small) }
        XCTAssertEqual(ProfileImageSize.forAvatar(points: 53, scale: 3), .small)
        XCTAssertEqual(ProfileImageSize.forAvatar(points: 96, scale: 2), .medium)
        XCTAssertEqual(ProfileImageSize.forAvatar(points: 170, scale: 3), .medium, "the profile circle")
        XCTAssertEqual(ProfileImageSize.forAvatar(points: 420, scale: 2), .medium, "an iPad or Mac People grid tile")
        XCTAssertEqual(ProfileImageSize.forAvatar(points: 390, scale: 3), .large, "full screen")
    }

    func testStatusReportsSizesAndLegacy() {
        let current = ProfileImageStatus(["public": ["version": 1, "ai": false, "sizes": 3], "private": true,
                                          "sizes": ["public": 3, "private": 3], "legacy": false])
        XCTAssertEqual(current.publicSizes, 3)
        XCTAssertEqual(current.privateSizes, 3)
        XCTAssertFalse(current.legacy)
        let old = ProfileImageStatus(["public": .null, "private": true, "sizes": ["public": .null, "private": 2], "legacy": true])
        XCTAssertNil(old.publicSizes)
        XCTAssertEqual(old.privateSizes, 2)
        XCTAssertTrue(old.legacy)
        // An older core without sizes: its pictures have two.
        let older = ProfileImageStatus(["public": ["version": 1, "ai": false], "private": false])
        XCTAssertEqual(older.publicSizes, 2)
        XCTAssertTrue(older.legacy)
    }

    func testLegacyOwnPictureAndSizesLoadedOnceFromTheCore() async throws {
        bridge.imageStatus["me"] = ["public": .null, "private": true, "sizes": ["public": .null, "private": 2], "legacy": true]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.ownProfileImages[.private] != nil }
        XCTAssertTrue(live.ownPictureLegacy, "a two-size picture asks for a new upload")
        let shown = try XCTUnwrap(live.ownProfileImages[.private]?.path)
        let large = await live.profileImagePath(person: "me", shown: shown, size: .large)
        XCTAssertEqual(store.data(large), Data("me-private-large".utf8))
        let again = await live.profileImagePath(person: "me", shown: shown, size: .large)
        XCTAssertEqual(again, large)
        XCTAssertEqual(bridge.calls.filter { $0.op == "profile_image" && $0.args["size"] == "large" }.count, 1, "cached")
        let medium = await live.profileImagePath(person: "me", shown: shown, size: .medium)
        XCTAssertEqual(store.data(medium), Data("me-private-medium".utf8))
        let small = await live.profileImagePath(person: "me", shown: shown, size: .small)
        XCTAssertEqual(small, shown)
        let stale = await live.profileImagePath(person: "me", shown: "profile-image:old", size: .large)
        XCTAssertNil(stale, "a replaced picture loads nothing")
    }

    // MARK: Picker model

    final class FakeImages: ProfileImageBackend {
        var saved: [ProfileImageKind: OwnProfileImage] = [:]
        var error: CoreError?
        var ai = false
        var large: Data?
        let profileImageStore: ProfileImageStore
        init(store: ProfileImageStore) { profileImageStore = store }
        func largeProfileImage(_ kind: ProfileImageKind) async -> Data? { large }
        func currentProfileImage(_ kind: ProfileImageKind) -> OwnProfileImage? { saved[kind] }
        func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePicture) async throws -> Bool {
            if let error { throw error }
            saved[kind] = OwnProfileImage(path: profileImageStore.add(photo.small, name: "saved"), ai: ai)
            return ai
        }
        func removeProfileImage(_ kind: ProfileImageKind) async throws {
            if let error { throw error }
            saved[kind] = nil
        }
    }

    func testPickerChooseSaveRejectRetryAndRemove() async {
        let images = FakeImages(store: store)
        let crops = Crops()
        let picker = ProfileImagePickerModel(kind: .private, backend: images) { data, point in
            await crops.add(data, point)
            return Self.photo
        }
        XCTAssertEqual(picker.state, .empty)
        await picker.choose { Data("source".utf8) }
        guard case .cropping(let source, .center, true) = picker.state else { return XCTFail("cropping a new photo") }
        XCTAssertEqual(store.data(source), Data("source".utf8), "the editor shows the chosen picture (in memory only)")
        images.error = CoreError("422: image_no_face")
        let point = CropPoint(x: 1, y: 0.5, zoom: 2)
        await picker.save(point)
        // Only the crop was prepared and sent; the preview is now its large size.
        let prepared = await crops.all
        XCTAssertEqual(prepared.map(\.1), [point])
        XCTAssertEqual(prepared.first?.0, Data("source".utf8))
        XCTAssertNil(store.data(source), "the original is dropped once the crop is prepared")
        guard case .rejected(let preview?, .noFace) = picker.state else { return XCTFail("rejected") }
        XCTAssertEqual(store.data(preview), Self.photo.large)
        XCTAssertFalse(picker.state.showsRetry)
        images.error = CoreError("503: image_check_unavailable")
        await picker.save()
        XCTAssertTrue(picker.state.showsRetry)
        images.error = nil
        await picker.save()
        XCTAssertEqual(picker.state, .done(preview: images.saved[.private]!.path, ai: false))
        let afterRetry = await crops.all
        XCTAssertEqual(afterRetry.count, 1, "Try again sends the prepared crop, it is not cut again")
        await picker.remove()
        XCTAssertEqual(picker.state, .empty)
        XCTAssertNil(images.saved[.private])
    }

    actor Crops {
        var all: [(Data, CropPoint)] = []
        func add(_ data: Data, _ point: CropPoint) { all.append((data, point)) }
    }

    func testRepositionCropsTheSavedLargeSizeAgainAndCancelKeepsIt() async {
        let images = FakeImages(store: store)
        images.large = Data("large".utf8)
        images.saved[.private] = OwnProfileImage(path: store.add(Data("small".utf8), name: "saved"), ai: false)
        let crops = Crops()
        let picker = ProfileImagePickerModel(kind: .private, backend: images) { data, point in
            await crops.add(data, point)
            return Self.photo
        }
        XCTAssertTrue(picker.state.showsReposition)
        await picker.reposition()
        guard case .cropping(let preview, .center, false) = picker.state else { return XCTFail("repositioning") }
        XCTAssertEqual(store.data(preview), Data("large".utf8))
        XCTAssertEqual(picker.state.useLabel, "Save position")
        picker.reset()
        XCTAssertTrue(picker.state.isDone)
        await picker.reposition()
        await picker.save(CropPoint(x: 0.2, y: 0.3, zoom: 1.5))
        let prepared = await crops.all
        XCTAssertEqual(prepared.map(\.0), [Data("large".utf8)])
        XCTAssertTrue(picker.state.isDone)
    }

    func testAChosenFileThatFailsTheCheckNeverOpensTheEditor() async {
        let images = FakeImages(store: store)
        let picker = ProfileImagePickerModel(kind: .public, backend: images, validate: { _ in throw ProfilePhotoError.unsupported }) { _, _ in Self.photo }
        await picker.choose { Data("x".utf8) }
        XCTAssertEqual(picker.state, .rejected(preview: nil, reason: .invalid))
    }

    func testPickerStartsFromTheSavedImageAndShowsInvalidWhenPreparingFails() async {
        let images = FakeImages(store: store)
        images.saved[.public] = OwnProfileImage(path: "profile-image:saved", ai: true)
        let picker = ProfileImagePickerModel(kind: .public, backend: images) { _, _ in throw ProfilePhotoError.unsupported }
        XCTAssertEqual(picker.state, .done(preview: "profile-image:saved", ai: true))
        await picker.choose { throw ProfilePhotoError.unreadable }
        XCTAssertEqual(picker.state, .rejected(preview: nil, reason: .invalid))
        picker.reset()
        XCTAssertEqual(picker.state, .done(preview: "profile-image:saved", ai: true))
    }

    func testRemoveFailureKeepsTheSavedImage() async {
        let images = FakeImages(store: store)
        images.saved[.private] = OwnProfileImage(path: "profile-image:saved", ai: false)
        let picker = ProfileImagePickerModel(kind: .private, backend: images) { _, _ in Self.photo }
        images.error = CoreError("transport_failed")
        await picker.remove()
        XCTAssertEqual(picker.state, .done(preview: "profile-image:saved", ai: false))
    }
}
