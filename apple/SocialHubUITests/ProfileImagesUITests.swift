// Profile images: the picker and the signup photo steps in every state of the web's bare
// previews (ProfileImagePicker.preview.ts, ProfilePhotosStep.preview.ts), launched with
// `-SHProfileImagePreview <variant>` / `-SHProfilePhotosStepPreview <variant>`: empty, preparing,
// cropping (the square crop editor with its circle, "Use this photo"; "Save position" for a
// reposition; docs/specs/profile-images.md "Crop before upload"), "Checking your photo…", each rejection with the exact web sentence
// (the guidelines one with its link), "Try again", saved, and the public AI label. Named
// screenshots match the web reference states in frontend/scripts/apple-reference.mjs
// (profile-image-picker-<variant>, profile-photos-step-<variant>).
//
// Web counterparts: frontend/src/lib/components/ProfileImagePicker.tsx, ProfilePhotosStep.tsx,
// frontend/tests/components/profile-image-picker.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ProfileImagesUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The callback the last tap ran; the preview shows it a moment after the tap.
    private func expectAction(_ app: XCUIApplication, _ value: String, line: UInt = #line) {
        let done = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'preview-action' AND label == %@", value)).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5), "expected \(value)", line: line)
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    private func preview(_ flag: String, _ variant: String, appearance: String) -> XCUIApplication {
        let app = launch(appearance: appearance, extra: [flag, variant])
        waitFor(element(app, "profile-image-preview"))
        return app
    }

    /// Light and dark screenshots of one picker state, after `check` ran on the light one.
    private func picker(_ variant: String, check: (XCUIApplication) -> Void = { _ in }) {
        for appearance in ["light", "dark"] {
            let app = preview("-SHProfileImagePreview", variant, appearance: appearance)
            if appearance == "light" { check(app) }
            snapshot(app, "\(device)-\(appearance)-profile-image-picker-\(variant)")
            app.terminate()
        }
    }

    private func step(_ variant: String, check: (XCUIApplication) -> Void = { _ in }) {
        for appearance in ["light", "dark"] {
            let app = preview("-SHProfilePhotosStepPreview", variant, appearance: appearance)
            if appearance == "light" { check(app) }
            snapshot(app, "\(device)-\(appearance)-profile-photos-step-\(variant)")
            app.terminate()
        }
    }

    func testPickerEmptyStatesOfferChoosingAPhoto() {
        picker("default") { app in
            XCTAssertEqual(element(app, "profile-image-picker-private").value as? String, "empty")
            XCTAssertTrue(text(app, containing: "Private photo").exists)
            XCTAssertTrue(app.buttons["Choose a private photo"].isEnabled)
            XCTAssertTrue(text(app, containing: "Checked on this device, then end-to-end encrypted. Only people you’ve met can see it.").exists)
            XCTAssertFalse(text(app, containing: "A clear photo of you").exists, "the intro is for the signup step only")
        }
        picker("publicEmpty") { app in
            XCTAssertTrue(text(app, containing: "Public photo").exists)
            XCTAssertTrue(app.buttons["Choose a public photo"].exists)
            XCTAssertTrue(text(app, containing: "Checked once when you upload it. Anyone can see it.").exists)
        }
        picker("signup") { app in
            XCTAssertTrue(text(app, containing: "A clear photo of you helps people you’ve met recognise you.").exists)
        }
    }

    func testPickerPreparingCroppingAndChecking() {
        picker("preparing") { app in
            XCTAssertTrue(text(app, containing: "Preparing your photo…").exists)
            XCTAssertFalse(app.buttons["Choose a private photo"].isEnabled)
        }
        picker("cropping") { app in
            XCTAssertTrue(element(app, "profile-crop-editor-picture").exists)
            let stage = element(app, "profile-crop-picture")
            XCTAssertEqual(stage.label, "Crop your private photo")
            XCTAssertEqual(stage.frame.width, stage.frame.height, accuracy: 1, "the picture stage is square")
            XCTAssertTrue(text(app, containing: "Only the square is uploaded; the circle is what your picture shows.").exists)
            XCTAssertFalse(app.buttons["Choose a private photo"].exists, "nothing else to choose while cropping")
            let use = app.buttons["profile-image-use-private"]
            XCTAssertEqual(use.label, "Use this photo")
            use.tap()
            XCTAssertEqual(element(app, "preview-action").label, #"save:{"x":0.5,"y":0.5,"zoom":1}"#)
            app.buttons["profile-image-cancel-private"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "cancel")
        }
        picker("faceCrop") { app in
            XCTAssertEqual(element(app, "profile-crop-zoom-picture").value as? String, "140 %")
            app.buttons["profile-image-use-private"].tap()
            XCTAssertEqual(element(app, "preview-action").label, #"save:{"x":0.5,"y":0.25,"zoom":1.4}"#)
        }
        picker("repositioning") { app in
            XCTAssertEqual(app.buttons["profile-image-use-private"].label, "Save position")
            XCTAssertEqual(element(app, "profile-crop-zoom-picture").value as? String, "100 %")
        }
        picker("done") { app in
            app.buttons["profile-image-reposition-private"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "reposition")
        }
        picker("checking") { app in
            XCTAssertTrue(text(app, containing: "Checking your photo…").exists)
            XCTAssertFalse(app.buttons["profile-image-use-private"].exists)
            XCTAssertFalse(app.buttons["Choose a private photo"].isEnabled)
        }
    }

    func testPickerRejectionsShowTheWebSentences() {
        let sentences: [(String, String)] = [
            ("noFace", "We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you."),
            ("explicit", "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine."),
            ("invalid", "This picture couldn’t be prepared. Try another one."),
            ("notAllowed", "This picture can’t be used."),
            ("suspended", "Your account is suspended and will be reviewed."),
        ]
        for (variant, sentence) in sentences {
            picker(variant) { app in
                let kind = variant == "notAllowed" ? "public" : "private"
                XCTAssertEqual(element(app, "profile-image-picker-\(kind)").value as? String, "rejected")
                XCTAssertTrue(element(app, "profile-image-error-\(kind)").label.contains(sentence), variant)
                XCTAssertFalse(app.buttons["profile-image-retry-\(kind)"].exists, "no retry for \(variant)")
                XCTAssertEqual(app.buttons["Choose a \(kind) photo"].exists, true)
            }
        }
    }

    func testGuidelinesRejectionLinksToTheCommunityGuidelines() {
        picker("guidelines") { app in
            let error = element(app, "profile-image-error-public")
            XCTAssertTrue(error.label.contains("This picture breaks the community guidelines."))
            let link = app.links["Read the community guidelines"].firstMatch
            waitFor(link)
            link.tap()
            waitFor(element(app, "legal-document"))
        }
    }

    func testUnavailableCheckOffersTryAgain() {
        picker("unavailable") { app in
            XCTAssertTrue(element(app, "profile-image-error-private").label.contains("Pictures can’t be checked right now. Try again in a few minutes."))
            let retry = app.buttons["profile-image-retry-private"]
            XCTAssertEqual(retry.label, "Try again")
            retry.tap()
            XCTAssertEqual(element(app, "preview-action").label, "save")
        }
    }

    /// No profile picture carries the AI label (owner, 19 Dec 2026). Web: profile-image-picker.spec.ts.
    func testPickerSavedStatesOfferChangeAndRemoveWithoutAiLabels() {
        picker("done") { app in
            XCTAssertTrue(text(app, containing: "Saved.").exists)
            XCTAssertFalse(app.buttons["Remove private photo"].exists)
            XCTAssertFalse(element(app, "media-ai-label").exists)
        }
        picker("publicDone") { app in
            XCTAssertTrue(app.buttons["Remove public photo"].exists)
            XCTAssertFalse(element(app, "media-ai-label").exists)
        }
    }

    /// Owner design (23 Dec 2026): both steps on the real profile header, the public picture
    /// first ("Step 1 of 5 · optional"), then the private name and face ("Step 2 of 5 · photo
    /// required") with one short line, "How we protect it" behind a tap and a quiet "I'd rather not".
    func testSignupPublicPhotoStepOnTheProfileHeader() {
        step("public") { app in
            XCTAssertTrue(element(app, "profile-photos-header").exists, "the real profile header")
            XCTAssertEqual(element(app, "profile-name").label, "alex.rivers", "the public step shows the username")
            XCTAssertFalse(element(app, "profile-handle").exists)
            XCTAssertTrue(text(app, containing: "Step 1 of 5 · optional").exists)
            XCTAssertEqual(element(app, "profile-photos-title").label, "Add a public photo")
            XCTAssertTrue(text(app, containing: "Everyone sees this. Any picture that feels like you.").exists)
            XCTAssertEqual(app.buttons["pps-choose"].label, "Choose a photo")
            XCTAssertTrue(app.buttons["profile-change-pictures"].exists, "tapping the picture opens the photo picker")
            XCTAssertFalse(app.buttons["face-rather-not"].exists)
            let skip = app.buttons["profile-photos-skip"]
            XCTAssertEqual(skip.label, "Skip for now")
            skip.tap()
            expectAction(app, "skip")
        }
        step("publicChecking") { app in
            XCTAssertEqual(app.buttons["pps-choose"].label, "Checking your photo…")
            XCTAssertFalse(app.buttons["pps-choose"].isEnabled)
        }
        step("publicDone") { app in
            XCTAssertEqual(app.buttons["pps-choose"].label, "Change photo")
            XCTAssertEqual(app.buttons["profile-photos-continue"].label, "Continue")
            XCTAssertFalse(element(app, "media-ai-label").exists)
        }
    }

    /// The second step, on its own: both together start the app too often for the time one test may take.
    func testSignupPrivatePhotoStepOnTheProfileHeader() {
        step("default") { app in
            XCTAssertTrue(text(app, containing: "Step 2 of 5 · photo required").exists)
            XCTAssertEqual(element(app, "profile-photos-title").label, "Add a photo of your face")
            XCTAssertEqual(element(app, "profile-name").label, "alex.rivers", "no private name typed yet")
            // The private name sits in the same step; no skipping it.
            XCTAssertTrue(element(app, "signup-private-name").exists)
            XCTAssertFalse(app.buttons["profile-photos-skip"].exists)
            XCTAssertFalse(text(app, containing: "never goes to the cloud").exists)
            let next = app.buttons["profile-photos-continue"]
            XCTAssertEqual(next.label, "Continue")
            XCTAssertFalse(next.isEnabled, "the face photo is required without lockdown")
            // One short line; the details open on tap.
            let protect = app.buttons["face-protect-link"]
            XCTAssertTrue(protect.label.contains("Only people you've met see it, encrypted."))
            XCTAssertTrue(protect.label.contains("How we protect it"))
            XCTAssertFalse(element(app, "face-protect-body").exists)
            protect.tap()
            waitFor(element(app, "face-protect-body"))
            let word = UIDevice.current.userInterfaceIdiom == .phone ? "Your phone checks" : "Your device checks"
            XCTAssertTrue(element(app, "face-protect-body").label.hasPrefix(word))
            let ratherNot = app.buttons["face-rather-not"]
            XCTAssertEqual(ratherNot.label, "I'd rather not")
            ratherNot.tap()
            expectAction(app, "rather-not")
        }
        step("privateNamed") { app in
            XCTAssertEqual(element(app, "profile-name").label, "Christopher", "the header shows the typed private name")
            XCTAssertEqual(element(app, "profile-handle").label, "@alex.rivers")
        }
        step("privateCropping") { app in
            XCTAssertTrue(element(app, "profile-crop-editor-picture").exists)
            XCTAssertTrue(app.buttons["profile-image-use-private"].exists)
            XCTAssertFalse(app.buttons["profile-photos-continue"].isEnabled)
        }
        step("privateChecking") { app in
            XCTAssertFalse(app.buttons["profile-photos-continue"].isEnabled, "no continuing while the photo is checked")
        }
        step("privateNoFace") { app in
            XCTAssertTrue(element(app, "profile-image-error-private").label.contains("We couldn’t clearly see a face."))
        }
        step("privateDone") { app in
            let next = app.buttons["profile-photos-continue"]
            XCTAssertEqual(next.label, "Continue")
            next.tap()
            expectAction(app, "continue")
        }
    }

    /// The second step in Lockdown mode, on its own for the same reason.
    func testSignupPrivatePhotoStepInLockdownMode() {
        // Lockdown on (docs/specs/lockdown.md LD-2): name and photo optional, no "rather not".
        step("privateLockdown") { app in
            XCTAssertTrue(app.buttons["profile-photos-continue"].isEnabled)
            XCTAssertFalse(app.buttons["face-rather-not"].exists)
            XCTAssertTrue(element(app, "face-lockdown-note").label.hasPrefix("Lockdown is on, so a name and photo are optional."))
        }
        step("privateDraw") { app in
            XCTAssertEqual(app.buttons["pps-choose"].label, "Choose a drawing")
            XCTAssertFalse(element(app, "face-protect-link").exists)
            app.buttons["pps-choose"].tap()
            expectAction(app, "draw")
        }
    }

    /// A private picture and background still on their way (Marco, 7 Dec 2026; docs/specs/
    /// profile-images.md "Own devices"): the loading fill, never the public ones. Screenshots
    /// match the web states profile-header-ownPrivateLoading / profile-header-connectedPrivateLoading.
    func testPrivatePictureAndBackgroundOnTheirWayShowLoading() {
        for variant in ["ownPrivateLoading", "connectedPrivateLoading"] {
            for appearance in ["light", "dark"] {
                let app = launch(appearance: appearance, extra: ["-SHProfileHeaderPreview", variant])
                waitFor(element(app, "profile-image-preview"))
                XCTAssertTrue(element(app, "private-media-loading").waitForExistence(timeout: 5))
                XCTAssertFalse(element(app, "profile-portrait-ai").exists)
                XCTAssertFalse(element(app, "profile-header-ai").exists)
                snapshot(app, "\(device)-\(appearance)-profile-header-\(variant)")
                app.terminate()
            }
        }
    }
}
