// The lockdown sheets' steps (docs/specs/lockdown.md LD-1, LD-3; LockdownSheetFlow.swift): on →
// places → a separate confirmation for delete, the limits one tap away, off asks once more, and
// nothing is confirmed before the last button. LD-18 to LD-21: each refusal says why.
//
// Web counterparts: frontend/src/lib/components/LockdownSheet.tsx, LockdownNotice.tsx,
// frontend/tests/flows/refined-lockdown.spec.ts
@testable import SocialHubKit
import XCTest

final class LockdownSheetFlowTests: XCTestCase {
    func testSignupTurnsOnWithoutAskingAboutPlaces() {
        var flow = LockdownSheetFlow(mode: .on, askPlaces: false)
        XCTAssertEqual(flow.title, "Lockdown mode")
        XCTAssertEqual(flow.primaryTitle, L10n.Privacy.lockdownTurnOn)
        XCTAssertEqual(flow.primary(), .confirm(.keep))
    }

    func testSettingsAsksAboutPlacesAndConfirmsDeleteSeparately() {
        var flow = LockdownSheetFlow(mode: .on, askPlaces: true)
        XCTAssertEqual(flow.primary(), .step(.places))
        XCTAssertEqual(flow.places, .keep, "keep is selected first")
        flow.places = .blur
        var blurred = flow
        XCTAssertEqual(blurred.primary(), .confirm(.blur))
        flow.places = .delete
        XCTAssertEqual(flow.primary(), .step(.confirmDelete), "delete never confirms from the choices")
        flow.back()
        XCTAssertEqual(flow.step, .places)
        XCTAssertEqual(flow.places, .delete, "going back keeps the choice")
        XCTAssertEqual(flow.primary(), .step(.confirmDelete))
        XCTAssertEqual(flow.primary(), .confirm(.delete))
    }

    func testTheLimitsAreOneTapAwayAndGoBack() {
        for mode in [LockdownSheetMode.on, .off] {
            var flow = LockdownSheetFlow(mode: mode, askPlaces: true)
            flow.showLimits()
            XCTAssertEqual(flow.title, L10n.Privacy.lockdownLimitsTitle)
            XCTAssertEqual(flow.primary(), .step(.intro), "never a confirmation")
        }
    }

    func testOffSaysWhatChangesAndAsksOnceMore() {
        var flow = LockdownSheetFlow(mode: .off, askPlaces: true)
        XCTAssertEqual(flow.title, L10n.Privacy.lockdownOnTitle)
        XCTAssertEqual(flow.primary(), .step(.confirmOff))
        XCTAssertEqual(flow.title, "Turn off lockdown?")
        XCTAssertEqual(flow.note, "People can find you again")
        var stays = flow
        stays.back()
        XCTAssertEqual(stays.step, .intro)
        XCTAssertEqual(flow.primary(), .confirm(.keep), "switching off never touches places")
    }

    func testEveryRefusalSaysWhyInOneLine() {
        XCTAssertEqual(LockdownRefusal.allCases.map(\.why), [
            "Public comments show your username", "Likes on public posts aren’t anonymous",
            "The person would see who liked it", "Public posts show your username", L10n.Privacy.lockdownNoProject,
            "Message requests show your username",
        ])
        // The core's own refusals read the same.
        for (code, reason) in [("lockdown_public_comment", LockdownRefusal.comment), ("lockdown_public_like", .like),
                               ("lockdown_picture_like", .picture), ("lockdown_public_post", .post),
                               ("lockdown_message_request", .request)] {
            XCTAssertEqual(CoreErrors.message(CoreError(code)), reason.why)
        }
    }

    func testCopyIsTheWebWording() {
        XCTAssertEqual(L10n.Privacy.lockdownTileEvents, "Hidden from other guests")
        XCTAssertEqual(L10n.Privacy.lockdownLimitIp, "Hide your IP address and settings from our server")
        XCTAssertEqual(L10n.Privacy.lockdownUpdateApps, "Update the app on all your devices")
        XCTAssertFalse((L10n.Privacy.lockdownLead).localizedCaseInsensitiveContains("in lockdown"))
    }
}
