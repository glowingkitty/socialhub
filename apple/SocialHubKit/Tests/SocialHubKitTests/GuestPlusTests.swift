import XCTest
@testable import SocialHubKit

final class GuestPlusTests: XCTestCase {
    func testOffUntilReleasedAndOnlyTestsCanAskForIt() {
        XCTAssertFalse(GuestPlus.released)
        XCTAssertFalse(GuestPlus.isOn(arguments: []))
        XCTAssertFalse(GuestPlus.isOn(arguments: ["-SHGuestPlus"]))
        XCTAssertTrue(GuestPlus.isOn(arguments: ["-SHUITest", "-SHGuestPlus"]))
    }

    func testTheNumbersAreTheApprovedOnes() {
        XCTAssertEqual(GuestPlus.numbers.map { [$0.id, $0.guest, $0.plus] }, [
            ["devices", "This device only", "All your devices"], ["group", "5", "50"], ["posts", "0", "No limit"], ["photos", "0", "45"],
            ["file-size", "10 MB", "100 MB"], ["file-time", "7 days", "30 days"], ["backup", "No", "Yes"],
        ])
        // The only gigabytes are what someone sends in a month; never a storage number.
        let gigabytes = (GuestPlus.numbers + GuestPlus.moreNumbers).filter { ($0.guest + $0.plus).contains("GB") }
        XCTAssertEqual(gigabytes.map(\.id), ["files"])
        XCTAssertTrue(GuestPlus.numbers.allSatisfy { $0.share != nil })
        XCTAssertTrue(GuestPlus.moreNumbers.allSatisfy { $0.share == nil })
    }

    /// Files aren't deleted on delivery for everyone yet: the app must not say so.
    func testTheFileNotePromisesOnlyTheTimeLimit() {
        XCTAssertEqual(GuestPlus.fileNote(), L10n.Billing.numbersNoteFilesLimit)
        XCTAssertFalse(GuestPlus.fileNote().contains("Once everyone"))
    }
}
