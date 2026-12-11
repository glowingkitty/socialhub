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
            ("aiGenerated", "AI-generated images aren’t allowed as your private profile picture, because people you’ve met need to recognise you."),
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

    /// Owner rule (5 Dec 2026): an AI-generated private picture is refused with the "recognise you"
    /// sentence and only "Choose another" and "Cancel"; the private picture never shows the AI label.
    /// Web: profile-image-picker.spec.ts, flows/profile-ai-labels.spec.ts.
    func testAiGeneratedPrivatePictureOffersOnlyChooseAnotherAndCancel() {
        picker("aiGenerated") { app in
            XCTAssertTrue(element(app, "profile-image-error-private").label.contains(
                "AI-generated images aren’t allowed as your private profile picture, because people you’ve met need to recognise you."))
            XCTAssertFalse(app.buttons["profile-image-retry-private"].exists, "the same picture would fail again")
            XCTAssertTrue(app.buttons["profile-image-choose-private"].exists)
            XCTAssertTrue(text(app, containing: "Choose another").exists)
            XCTAssertFalse(app.buttons["profile-image-remove-private"].exists)
            XCTAssertFalse(element(app, "media-ai-label").exists)
            let cancel = app.buttons["profile-image-cancel-private"]
            XCTAssertEqual(cancel.label, "Cancel")
            cancel.tap()
            XCTAssertEqual(element(app, "preview-action").label, "cancel")
        }
        picker("privateDoneAi") { app in
            XCTAssertFalse(element(app, "media-ai-label").exists, "never on the private picture")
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

    func testPickerSavedStatesOfferChangeAndRemoveAndLabelAiPictures() {
        picker("done") { app in
            XCTAssertTrue(text(app, containing: "Saved.").exists)
            XCTAssertTrue(app.buttons["Remove private photo"].exists)
            XCTAssertFalse(element(app, "media-ai-label").exists)
            app.buttons["Remove private photo"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "remove")
        }
        picker("publicDone") { app in
            XCTAssertTrue(app.buttons["Remove public photo"].exists)
            XCTAssertFalse(element(app, "media-ai-label").exists)
        }
        picker("publicDoneAi") { app in
            XCTAssertTrue(text(app, containing: "Saved. It’s labelled “AI generated” for everyone.").exists)
            XCTAssertEqual(element(app, "media-ai-label").label, "AI generated")
        }
    }

    func testSignupPhotoStepsPrivateThenPublic() {
        step("default") { app in
            XCTAssertTrue(text(app, containing: "Step 1 of 5 · photo optional").exists)
            XCTAssertEqual(element(app, "profile-photos-title").label, "Introduce yourself")
            XCTAssertTrue(text(app, containing: "Your private name and photo are for people you meet, so they know it’s really you.").exists)
            XCTAssertTrue(text(app, containing: "You can change both any time in Edit profile.").exists)
            // The private name sits in the same step; no skipping it.
            XCTAssertTrue(element(app, "signup-private-name").exists)
            XCTAssertFalse(app.buttons["profile-photos-skip"].exists)
            let next = app.buttons["profile-photos-continue"]
            XCTAssertEqual(next.label, "Continue")
            next.tap()
            XCTAssertEqual(element(app, "preview-action").label, "continue")
        }
        step("privateCropping") { app in
            XCTAssertTrue(element(app, "profile-crop-editor-picture").exists)
            XCTAssertTrue(app.buttons["profile-image-use-private"].exists)
            XCTAssertTrue(app.buttons["profile-photos-continue"].isEnabled)
        }
        step("privateChecking") { app in
            XCTAssertFalse(app.buttons["profile-photos-continue"].isEnabled, "no continuing while the photo is checked")
        }
        step("privateNoFace") { app in
            XCTAssertTrue(element(app, "profile-image-error-private").label.contains("We couldn’t clearly see a face."))
        }
        step("privateAi") { app in
            XCTAssertTrue(element(app, "profile-image-error-private").label.contains("AI-generated images aren’t allowed as your private profile picture"))
        }
        step("privateDone") { app in
            let next = app.buttons["profile-photos-continue"]
            XCTAssertEqual(next.label, "Continue")
            next.tap()
            XCTAssertEqual(element(app, "preview-action").label, "continue")
        }
        step("public") { app in
            XCTAssertTrue(text(app, containing: "Step 2 of 5 · optional").exists)
            XCTAssertEqual(element(app, "profile-photos-title").label, "Add a public photo")
            XCTAssertTrue(text(app, containing: "Your public photo is what everyone sees. It can be anything that feels like you.").exists)
            let skip = app.buttons["profile-photos-skip"]
            XCTAssertEqual(skip.label, "Skip for now", "the interests step follows")
            skip.tap()
            XCTAssertEqual(element(app, "preview-action").label, "skip")
        }
        step("publicChecking") { app in
            XCTAssertTrue(text(app, containing: "Checking your photo…").exists)
        }
        step("publicDoneAi") { app in
            XCTAssertEqual(app.buttons["profile-photos-continue"].label, "Continue")
            XCTAssertTrue(element(app, "media-ai-label").exists)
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
