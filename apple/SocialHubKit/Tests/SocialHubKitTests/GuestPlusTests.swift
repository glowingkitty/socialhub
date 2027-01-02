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

    /// The same numbers as frontend/tests/unit/file-limit.spec.ts.
    func testASmallerVideoFitsAndIsOnlyOfferedWhileItLooksGood() throws {
        let limit = FileLimit.target(10 * 1024 * 1024)
        XCTAssertEqual(FileLimit.size(limit), "9 MB")
        for seconds in [5.0, 20, 60, 110] {
            let version = try XCTUnwrap(PostVideoPolicy.smaller(limit, seconds: seconds))
            XCTAssertLessThanOrEqual(Double(version.bitrate + 96_000) * seconds / 8, Double(limit))
        }
        XCTAssertEqual(PostVideoPolicy.smaller(limit, seconds: 20)?.shortEdge, 1080)
        XCTAssertEqual(PostVideoPolicy.smaller(limit, seconds: 45)?.shortEdge, 720)
        XCTAssertEqual(PostVideoPolicy.smaller(limit, seconds: 100)?.shortEdge, 480)
        XCTAssertNil(PostVideoPolicy.smaller(limit, seconds: 600))
        XCTAssertNil(PostVideoPolicy.smaller(limit, seconds: nil))
        XCTAssertEqual(PostVideoPolicy.targetSize(width: 1080, height: 1920, shortEdge: 480).size, PixelSize(width: 480, height: 852))
    }
}
