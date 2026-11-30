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

    nonisolated static let photo = PreparedProfilePhoto(thumb: Data("thumb".utf8), large: Data("large".utf8), width: 1280, height: 960)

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
            ("422: image_ai_generated", .aiGenerated),
            ("422: image_explicit", .explicit),
            ("422: image_guidelines", .guidelines),
            ("422: image_variants_mismatch", .invalid),
            ("422: image_not_allowed", .notAllowed),
            ("503: image_check_unavailable", .unavailable),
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
        XCTAssertEqual(ProfileImageRejection.aiGenerated.text, "AI-generated pictures can’t be your private photo. Please use a real photo of yourself.")
        XCTAssertEqual(ProfileImageRejection.explicit.text, "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.")
        XCTAssertEqual(ProfileImageRejection.guidelines.text, "This picture breaks the community guidelines.")
        XCTAssertEqual(ProfileImageRejection.invalid.text, "This picture couldn’t be prepared. Try another one.")
        XCTAssertEqual(ProfileImageRejection.notAllowed.text, "This picture can’t be used.")
        XCTAssertEqual(ProfileImageRejection.unavailable.text, "Pictures can’t be checked right now. Try again in a few minutes.")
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
        let chosen = ProfileImagePickerState.chosen(preview: "p")
        XCTAssertTrue(chosen.showsUse)
        XCTAssertEqual(chosen.chooseLabel, "Choose another")
        XCTAssertEqual(chosen.statusText, "")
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
        XCTAssertEqual(ai.statusText, "Saved. It’s labelled “AI generated” for everyone.")
        XCTAssertTrue(ai.showsAiLabel)
        XCTAssertEqual(ai.step, "done")
    }

    func testCopyIsTheWebWording() {
        XCTAssertEqual(ProfileImageCopy.title(.private), "Private photo")
        XCTAssertEqual(ProfileImageCopy.title(.public), "Public photo")
        XCTAssertEqual(ProfileImageCopy.removeAccessibility(.private), "Remove private photo")
        XCTAssertEqual(ProfileImageCopy.chooseAccessibility(.public), "Choose a public photo")
        XCTAssertEqual(ProfileImageCopy.note(.private), "Checked once when you upload it, then end-to-end encrypted. Only people you’ve met can see it.")
        XCTAssertEqual(ProfileImageCopy.note(.public), "Checked once when you upload it. Anyone can see it.")
        // Step 1 asks for the private name with the private photo (web ProfilePhotosStep.tsx).
        XCTAssertEqual(ProfileImageCopy.stepTitle(.private), "Introduce yourself")
        XCTAssertEqual(ProfileImageCopy.stepTitle(.public), "Add a public photo")
        XCTAssertEqual(ProfileImageCopy.stepLead(.private), "Your private name and photo are for people you meet, so they know it’s really you.")
        XCTAssertEqual(ProfileImageCopy.stepProgress(.private), "Step 1 of 4 · photo optional")
        XCTAssertEqual(ProfileImageCopy.stepProgress(.public), "Step 2 of 4 · optional")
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

    // MARK: Live flows

    func testOwnImagesLoadAfterSignInAndShowPrivateFirst() async throws {
        bridge.imageStatus["me"] = ["public": ["version": 2, "ai": true], "private": true]
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.ownProfileImages.count == 2 }
        XCTAssertEqual(store.data(live.ownProfileImages[.private]?.path), Data("me-private-thumb".utf8))
        XCTAssertEqual(live.ownProfileImages[.public]?.ai, true)
        XCTAssertEqual(live.ownAvatar, .picture(path: live.ownProfileImages[.private]!.path, ai: false))
        try await live.removeProfileImage(.private)
        XCTAssertEqual(bridge.args(of: "profile_image_remove")?["kind"], "private")
        XCTAssertEqual(live.ownAvatar.ai, true, "the public AI picture shows with its label")
        try await live.signOut()
        XCTAssertEqual(live.ownAvatar, .personIcon)
        XCTAssertEqual(store.count, 0, "no picture stays after sign out")
    }

    func testSetSendsTheThumbAsBase64AndTheLargeAsBytes() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await waitUntil { live.posts != nil }
        bridge.imageSetResult = ["kind": "public", "ai": true, "version": 4]
        let ai = try await live.setProfileImage(.public, Self.photo)
        XCTAssertTrue(ai)
        let call = try XCTUnwrap(bridge.calls.last { $0.op == "profile_image_set" })
        XCTAssertEqual(call.args["kind"], "public")
        XCTAssertEqual(call.args["thumb"].string, Self.photo.thumb.base64EncodedString())
        XCTAssertEqual(call.bytes, Self.photo.large)
        XCTAssertEqual(store.data(live.ownProfileImages[.public]?.path), Self.photo.thumb)
        bridge.imageSetResult = ["kind": "private", "ai": true]
        let privateAi = try await live.setProfileImage(.private, Self.photo)
        XCTAssertFalse(privateAi, "only a public picture carries the AI label")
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
        XCTAssertEqual(store.data(mika.picture), Data("p2-private-thumb".utf8))
        XCTAssertFalse(mika.pictureAi)
        let noa = try XCTUnwrap(live.person("acct:p3"))
        XCTAssertEqual(store.data(noa.picture), Data("p3-public-thumb".utf8))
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

    func testANewSignupOpensThePhotoStepsPrivateThenPublic() async throws {
        let live = session()
        try await live.signUp(email: "ari@example.org", username: "ari", password: "a long password!", verificationId: "ver1", code: "123456")
        XCTAssertEqual(live.signupPhotoStep, .private)
        live.nextSignupPhotoStep()
        XCTAssertEqual(live.signupPhotoStep, .public)
        live.nextSignupPhotoStep()
        XCTAssertNil(live.signupPhotoStep)
        XCTAssertTrue(live.signupBackgroundStep, "the backgrounds step follows the photos")
        XCTAssertFalse(live.signupInterestsStep)
        live.nextSignupPhotoStep()
        XCTAssertFalse(live.signupBackgroundStep)
        XCTAssertTrue(live.signupInterestsStep, "the interests step follows the backgrounds")
    }

    func testLoggingInDoesNotOpenThePhotoSteps() async throws {
        let live = session()
        try await live.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        XCTAssertNil(live.signupPhotoStep)
    }

    // MARK: Picker model

    final class FakeImages: ProfileImageBackend {
        var saved: [ProfileImageKind: OwnProfileImage] = [:]
        var error: CoreError?
        var ai = false
        let profileImageStore: ProfileImageStore
        init(store: ProfileImageStore) { profileImageStore = store }
        func currentProfileImage(_ kind: ProfileImageKind) -> OwnProfileImage? { saved[kind] }
        func setProfileImage(_ kind: ProfileImageKind, _ photo: PreparedProfilePhoto) async throws -> Bool {
            if let error { throw error }
            saved[kind] = OwnProfileImage(path: profileImageStore.add(photo.thumb, name: "saved"), ai: ai)
            return ai
        }
        func removeProfileImage(_ kind: ProfileImageKind) async throws {
            if let error { throw error }
            saved[kind] = nil
        }
    }

    func testPickerChooseSaveRejectRetryAndRemove() async {
        let images = FakeImages(store: store)
        let picker = ProfileImagePickerModel(kind: .private, backend: images) { _ in Self.photo }
        XCTAssertEqual(picker.state, .empty)
        await picker.choose { Data("source".utf8) }
        guard case .chosen(let preview) = picker.state else { return XCTFail("chosen") }
        XCTAssertEqual(store.data(preview), Self.photo.thumb)
        images.error = CoreError("422: image_no_face")
        await picker.save()
        XCTAssertEqual(picker.state, .rejected(preview: preview, reason: .noFace))
        XCTAssertFalse(picker.state.showsRetry)
        images.error = CoreError("503: image_check_unavailable")
        await picker.save()
        XCTAssertTrue(picker.state.showsRetry)
        images.error = nil
        await picker.save()
        XCTAssertEqual(picker.state, .done(preview: images.saved[.private]!.path, ai: false))
        await picker.remove()
        XCTAssertEqual(picker.state, .empty)
        XCTAssertNil(images.saved[.private])
    }

    func testPickerStartsFromTheSavedImageAndShowsInvalidWhenPreparingFails() async {
        let images = FakeImages(store: store)
        images.saved[.public] = OwnProfileImage(path: "profile-image:saved", ai: true)
        let picker = ProfileImagePickerModel(kind: .public, backend: images) { _ in throw ProfilePhotoError.unsupported }
        XCTAssertEqual(picker.state, .done(preview: "profile-image:saved", ai: true))
        await picker.choose { Data() }
        XCTAssertEqual(picker.state, .rejected(preview: nil, reason: .invalid))
        picker.reset()
        XCTAssertEqual(picker.state, .done(preview: "profile-image:saved", ai: true))
    }

    func testRemoveFailureKeepsTheSavedImage() async {
        let images = FakeImages(store: store)
        images.saved[.private] = OwnProfileImage(path: "profile-image:saved", ai: false)
        let picker = ProfileImagePickerModel(kind: .private, backend: images) { _ in Self.photo }
        images.error = CoreError("transport_failed")
        await picker.remove()
        XCTAssertEqual(picker.state, .done(preview: "profile-image:saved", ai: false))
    }
}
