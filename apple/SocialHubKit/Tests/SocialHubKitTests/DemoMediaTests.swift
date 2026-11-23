import XCTest
@testable import SocialHubKit

final class DemoMediaTests: XCTestCase {
    func testPlaceholderKeysUseWebFNV1aValues() {
        XCTAssertEqual(DemoMedia.hash("marco"), 0xf589ebf5)
        XCTAssertEqual(DemoMedia.hash("Élodie 示例"), 0x46cfff88)
        XCTAssertEqual(DemoMedia.hash("post/studio-motion"), 0x58bd3d73)
        XCTAssertEqual(DemoMedia.hash("event/crafting"), 0xd451700e)
        let (from, to) = DemoMedia.avatarColors("marco")
        XCTAssertEqual(from, 0x2F5D8A)
        XCTAssertEqual(to, 0x6B5CA5)
    }

    func testInitialsUseTheFirstLetterOrNumberFromTwoWords() {
        XCTAssertEqual(DemoMedia.initials("  !Élodie 示例  "), "É示")
        XCTAssertEqual(DemoMedia.initials("✨ +42 extra"), "4")
        XCTAssertEqual(DemoMedia.initials("✨ !"), "?")
    }
}
