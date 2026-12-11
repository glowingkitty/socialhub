import XCTest
@testable import SocialHubKit

final class ProfileScreenshotTests: XCTestCase {
    func testHeaderSuggestionsAndProfileLinks() {
        let extracted = ScreenshotProfilePlatform.suggestions(["@juniper.vale", "Edit profile", "Juniper Vale"])
        XCTAssertEqual(extracted.name, "Juniper Vale")
        XCTAssertEqual(extracted.handle, "juniper.vale")
        XCTAssertEqual(ScreenshotProfilePlatform.instagram.profileURL(extracted.handle), "https://www.instagram.com/juniper.vale/")
        XCTAssertEqual(ScreenshotProfilePlatform.tiktok.profileURL("@Juniper.Vale"), "https://www.tiktok.com/@juniper.vale")
        XCTAssertNil(ScreenshotProfilePlatform.instagram.profileURL("juniper/vale"))
    }

    func testImportedContactDoesNotCountAsMetUntilMeetingRecorded() {
        var contact = SavedContact(id: "local", name: "Juniper")
        contact.notMet = true
        XCTAssertTrue(ContactBook.importedWithoutMeeting(contact))
        XCTAssertFalse(ContactBook.person(contact).connected)
        contact.meetingPlace = MeetingPlace(name: "Bookshop", source: "typed")
        XCTAssertFalse(ContactBook.importedWithoutMeeting(contact))
        XCTAssertTrue(ContactBook.person(contact).connected)
    }
}
