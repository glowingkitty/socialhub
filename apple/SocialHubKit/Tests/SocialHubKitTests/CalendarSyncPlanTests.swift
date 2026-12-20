import XCTest
@testable import SocialHubKit

final class CalendarSyncPlanTests: XCTestCase {
    func testOnlyAddAsksForWriteOnlyAccess() {
        XCTAssertEqual(CalendarSyncPlan.request(mode: .add, access: .notDetermined), .writeOnly)
        XCTAssertNil(CalendarSyncPlan.request(mode: .add, access: .writeOnly))
        XCTAssertNil(CalendarSyncPlan.request(mode: .add, access: .full))
        XCTAssertNil(CalendarSyncPlan.request(mode: .add, access: .denied))
    }

    func testKeepUpToDateAsksForFullAccessAlsoToUpgradeWriteOnly() {
        XCTAssertEqual(CalendarSyncPlan.request(mode: .keep, access: .notDetermined), .full)
        XCTAssertEqual(CalendarSyncPlan.request(mode: .keep, access: .writeOnly), .full)
        XCTAssertNil(CalendarSyncPlan.request(mode: .keep, access: .full))
        XCTAssertNil(CalendarSyncPlan.request(mode: .keep, access: .denied))
        XCTAssertNil(CalendarSyncPlan.request(mode: .off, access: .notDetermined))
    }

    func testOnlyAddNeverChangesOrRemovesEntries() {
        for access in [CalendarAccess.writeOnly, .full] {
            XCTAssertEqual(CalendarSyncPlan.action(mode: .add, access: access, hasEntry: false, answer: .going), .add(free: false))
            XCTAssertEqual(CalendarSyncPlan.action(mode: .add, access: access, hasEntry: false, answer: .interested), .add(free: true))
            // Switching, leaving and joining again leave the entry alone and never double it.
            XCTAssertEqual(CalendarSyncPlan.action(mode: .add, access: access, hasEntry: true, answer: .going), .skip)
            XCTAssertEqual(CalendarSyncPlan.action(mode: .add, access: access, hasEntry: true, answer: nil), .skip)
            XCTAssertEqual(CalendarSyncPlan.action(mode: .add, access: access, hasEntry: false, answer: nil), .skip)
        }
    }

    func testKeepUpToDateAddsUpdatesAndRemovesItsOwnEntries() {
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .full, hasEntry: false, answer: .interested), .add(free: true))
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .full, hasEntry: true, answer: .going), .update(free: false))
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .full, hasEntry: true, answer: .interested), .update(free: true))
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .full, hasEntry: true, answer: nil), .remove)
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .full, hasEntry: false, answer: nil), .skip)
    }

    func testKeepUpToDateFallsBackToAddingWhenOnlyWriteAccessWasGiven() {
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .writeOnly, hasEntry: false, answer: .going), .add(free: false))
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .writeOnly, hasEntry: true, answer: nil), .skip)
    }

    func testOffAndDeniedDoNothing() {
        XCTAssertEqual(CalendarSyncPlan.action(mode: .off, access: .full, hasEntry: true, answer: .going), .skip)
        XCTAssertEqual(CalendarSyncPlan.action(mode: .keep, access: .denied, hasEntry: false, answer: .going), .skip)
        XCTAssertEqual(CalendarSyncPlan.action(mode: .add, access: .notDetermined, hasEntry: false, answer: .going), .skip)
    }

    func testOnlyTheKeepModeWithFullAccessFollowsEventChanges() {
        XCTAssertTrue(CalendarSyncPlan.refreshes(mode: .keep, access: .full))
        XCTAssertFalse(CalendarSyncPlan.refreshes(mode: .keep, access: .writeOnly))
        XCTAssertFalse(CalendarSyncPlan.refreshes(mode: .add, access: .full))
        XCTAssertFalse(CalendarSyncPlan.refreshes(mode: .off, access: .full))
    }
}
