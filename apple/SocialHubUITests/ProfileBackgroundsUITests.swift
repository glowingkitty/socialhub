// Profile backgrounds and the own-profile tap-to-edit sheets: the background picker in every
// state of the web's bare preview (ProfileBackgroundPicker.preview.ts; `-SHProfileBackgroundPreview
// <variant>`): empty, preparing, positioning with the two-frame crop editor (header shape and
// People card, zoom sliders), "Save position" for a reposition, checking, the rejections with the
// exact web sentences, "Try again", saved, the public AI label and the compact sheet slots; the
// signup step "Add a background" (`-SHSignupBackgroundPreview empty|any`, step 3 of 4); the
// Profile pictures and Backgrounds sheets (`-SHProfileMediaSheetPreview <variant>`); and a demo
// person's header and People card with their background (cover, centred).
// Named screenshots match the web states listed in apple/README.md (profile-background-picker-*,
// profile-background-step-*, profile-media-sheet-*, person-header-background, people-card-background).
//
// Web counterparts: frontend/src/lib/components/ProfileBackgroundPicker.tsx, BackgroundCropEditor.tsx,
// ProfileMediaSheet.tsx, ProfileHeader.tsx, ProfileCard.tsx, frontend/src/lib/backend/AccountGate.tsx,
// frontend/tests/components/profile-background-picker.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ProfileBackgroundsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    private func shots(_ flag: String, _ variant: String, root: String, name: String, check: (XCUIApplication) -> Void = { _ in }) {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, extra: [flag, variant])
            waitFor(element(app, root))
            if appearance == "light" { check(app) }
            snapshot(app, "\(device)-\(appearance)-\(name)-\(variant)")
            app.terminate()
        }
    }

    private func picker(_ variant: String, check: (XCUIApplication) -> Void = { _ in }) {
        shots("-SHProfileBackgroundPreview", variant, root: "profile-background-preview", name: "profile-background-picker", check: check)
    }

    // MARK: Picker

    func testEmptyPickersOfferChoosingAPicture() {
        picker("default") { app in
            XCTAssertEqual(element(app, "background-picker-private").value as? String, "empty")
            XCTAssertTrue(text(app, containing: "Private background").exists)
            XCTAssertTrue(text(app, containing: "No background").exists)
            let choose = app.buttons["Choose a private background"]
            XCTAssertTrue(choose.isEnabled)
            XCTAssertTrue(text(app, containing: "Checked once when you upload it, then end-to-end encrypted. Only people you’ve met can see it.").exists)
        }
        picker("publicEmpty") { app in
            XCTAssertTrue(text(app, containing: "Public background").exists)
            XCTAssertTrue(text(app, containing: "Checked once when you upload it. Anyone can see it.").exists)
        }
        picker("preparing") { app in
            XCTAssertTrue(text(app, containing: "Preparing your picture…").exists)
            XCTAssertFalse(app.buttons["Choose a private background"].isEnabled)
        }
    }

    func testPositioningShowsBothFramesAndSavesTheCrops() {
        picker("positioning") { app in
            XCTAssertTrue(element(app, "background-crop-editor").exists)
            XCTAssertTrue(element(app, "background-frame-header").exists)
            XCTAssertTrue(element(app, "background-frame-card").exists)
            XCTAssertEqual(element(app, "background-zoom-header").label, "Profile header zoom")
            XCTAssertEqual(element(app, "background-zoom-card").value as? String, "100 %")
            XCTAssertTrue(text(app, containing: "Drag to choose what shows in your profile header and on your People card.").exists)
            // The header frame is the phone header's 390:247 shape.
            let frame = element(app, "background-frame-header").frame
            XCTAssertEqual(frame.width / frame.height, 390.0 / 247.0, accuracy: 0.03)
            // Dragging the card frame moves its focus point.
            element(app, "background-frame-card").swipeLeft()
            let save = app.buttons["background-save-private"]
            XCTAssertEqual(save.label, "Use this picture")
            save.tap()
            XCTAssertTrue(element(app, "preview-action").label.hasPrefix("save:{\"card\":{"))
            XCTAssertTrue(app.buttons["background-cancel-private"].exists)
            XCTAssertFalse(app.buttons["Choose a private background"].exists, "no choosing while positioning")
        }
        picker("repositioning") { app in
            XCTAssertEqual(app.buttons["background-save-public"].label, "Save position")
            XCTAssertEqual(element(app, "background-zoom-header").value as? String, "200 %")
            app.buttons["background-save-public"].tap()
            XCTAssertEqual(element(app, "preview-action").label,
                           #"save:{"card":{"x":900,"y":100,"zoom":150},"header":{"x":200,"y":800,"zoom":200}}"#)
        }
        picker("checking") { app in
            XCTAssertTrue(text(app, containing: "Checking your picture…").exists)
            XCTAssertFalse(app.buttons["Choose a private background"].isEnabled)
        }
    }

    func testRejectionsUseTheWebSentences() {
        picker("explicit") { app in
            XCTAssertTrue(element(app, "background-error-private").label
                .contains("This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine."))
            XCTAssertFalse(app.buttons["background-retry-private"].exists)
            XCTAssertTrue(app.buttons["background-cancel-private"].exists)
        }
        picker("guidelines") { app in
            XCTAssertTrue(element(app, "background-error-public").label.contains("This picture breaks the community guidelines."))
            XCTAssertTrue(element(app, "background-error-public").label.contains("Read the community guidelines"))
        }
        picker("unavailable") { app in
            XCTAssertTrue(element(app, "background-error-private").label.contains("Pictures can’t be checked right now. Try again in a few minutes."))
            app.buttons["background-retry-private"].tap()
            XCTAssertTrue(element(app, "preview-action").label.hasPrefix("save:"))
        }
    }

    func testSavedPickersRepositionChangeAndRemove() {
        picker("done") { app in
            XCTAssertTrue(element(app, "background-preview-private").exists)
            XCTAssertTrue(text(app, containing: "Saved.").exists)
            app.buttons["Reposition private background"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "reposition")
            app.buttons["Remove private background"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "remove")
        }
        picker("publicDoneAi") { app in
            XCTAssertTrue(text(app, containing: "Saved. It’s labelled “AI generated”.").exists)
            XCTAssertEqual(element(app, "media-ai-label").label, "AI generated")
        }
        picker("compactEmpty") { app in
            XCTAssertTrue(text(app, containing: "Private · seen by people you’ve met").exists)
            XCTAssertFalse(text(app, containing: "Checked once").exists, "the compact slot has no note")
        }
        picker("compactDone") { app in
            XCTAssertTrue(text(app, containing: "Public · seen by everyone").exists)
            XCTAssertTrue(app.buttons["Reposition public background"].exists)
        }
    }

    // MARK: Signup step

    func testSignupBackgroundStepIsStepThreeOfFour() {
        shots("-SHSignupBackgroundPreview", "empty", root: "profile-background-preview", name: "profile-background-step") { app in
            XCTAssertTrue(text(app, containing: "Step 3 of 4 · optional").exists)
            XCTAssertEqual(element(app, "profile-photos-title").label, "Add a background")
            XCTAssertTrue(text(app, containing: "A picture behind your profile header and your card in People. No face needed.").exists)
            XCTAssertTrue(text(app, containing: "You can change, reposition or remove them any time.").exists)
            XCTAssertTrue(element(app, "background-picker-private").exists)
            XCTAssertTrue(element(app, "background-picker-public").exists)
            let skip = app.buttons["profile-photos-skip"]
            XCTAssertEqual(skip.label, "Skip for now")
            skip.tap()
            XCTAssertEqual(element(app, "preview-action").label, "skip")
        }
        shots("-SHSignupBackgroundPreview", "any", root: "profile-background-preview", name: "profile-background-step") { app in
            let next = app.buttons["profile-photos-continue"]
            XCTAssertEqual(next.label, "Continue")
            next.tap()
            XCTAssertEqual(element(app, "preview-action").label, "continue")
        }
    }

    // MARK: Own-profile sheets

    func testProfilePicturesSheetShowsBothSlotsSideBySide() {
        shots("-SHProfileMediaSheetPreview", "picture", root: "profile-media-preview", name: "profile-media-sheet") { app in
            XCTAssertEqual(element(app, "profile-media-title").label, "Profile pictures")
            let priv = element(app, "profile-media-picture-private")
            let pub = element(app, "profile-media-picture-public")
            XCTAssertTrue(text(app, containing: "Private · seen by people you’ve met").exists)
            XCTAssertTrue(text(app, containing: "Public · seen by everyone").exists)
            XCTAssertEqual(priv.frame.minY, pub.frame.minY, accuracy: 1, "side by side")
            XCTAssertLessThan(priv.frame.maxX, pub.frame.minX + 1)
            XCTAssertEqual(app.buttons["profile-media-choose-private"].label, "Choose a private photo")
            XCTAssertTrue(app.buttons["Remove private photo"].exists)
            XCTAssertFalse(app.buttons["Remove public photo"].exists, "an empty slot offers Add only")
            app.buttons["Remove private photo"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "remove")
            app.buttons["profile-media-sheet-close"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "close")
        }
        shots("-SHProfileMediaSheetPreview", "pictureChecking", root: "profile-media-preview", name: "profile-media-sheet") { app in
            XCTAssertTrue(text(app, containing: "Checking your photo…").exists)
            XCTAssertFalse(app.buttons["profile-media-choose-private"].isEnabled)
        }
        shots("-SHProfileMediaSheetPreview", "pictureRejected", root: "profile-media-preview", name: "profile-media-sheet") { app in
            XCTAssertTrue(element(app, "profile-media-error-private").label.contains("We couldn’t clearly see a face."))
            app.buttons["profile-media-cancel-private"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "cancel")
        }
    }

    func testBackgroundsSheetShowsBothSlots() {
        shots("-SHProfileMediaSheetPreview", "background", root: "profile-media-preview", name: "profile-media-sheet") { app in
            XCTAssertEqual(element(app, "profile-media-title").label, "Backgrounds")
            XCTAssertTrue(element(app, "background-picker-private").exists)
            XCTAssertTrue(element(app, "background-picker-public").exists)
            XCTAssertTrue(app.buttons["Reposition private background"].exists)
            XCTAssertTrue(app.buttons["Remove public background"].exists)
            XCTAssertEqual(app.buttons["background-choose-public"].label, "Choose a public background")
            XCTAssertTrue(element(app, "background-preview-public").exists)
        }
        shots("-SHProfileMediaSheetPreview", "backgroundPositioning", root: "profile-media-preview", name: "profile-media-sheet") { app in
            XCTAssertTrue(element(app, "background-crop-editor").exists)
            XCTAssertTrue(app.buttons["background-save-private"].exists)
        }
    }

    // MARK: Header and card

    /// Demo people show their cover centred in the header circle and behind their People card
    /// (the same drawing as real backgrounds; web `backgroundOf`).
    func testDemoPersonHeaderAndCardShowTheirBackground() {
        let app = launch()
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'"))
        waitFor(cards.element(boundBy: 1))
        snapshot(app, "\(device)-light-people-card-background")
        cards.element(boundBy: 1).tap()
        waitFor(app.buttons["profile-message"])
        XCTAssertTrue(element(app, "profile-header-background").exists)
        // Other people's profiles: no edit targets.
        XCTAssertFalse(app.buttons["profile-change-pictures"].exists)
        XCTAssertFalse(app.buttons["profile-change-background"].exists)
        snapshot(app, "\(device)-light-person-header-background")
    }
}
