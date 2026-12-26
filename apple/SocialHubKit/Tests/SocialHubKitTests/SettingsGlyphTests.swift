// i18n-ignore-file: SVG path data in assertions
import XCTest
@testable import SocialHubKit

/// Settings icons (docs/specs/settings-design.md): every glyph is a stroke path the shared SVG
/// parser can draw inside the 24×24 box. The web holds the same strings (settings-check.mjs).
final class SettingsGlyphTests: XCTestCase {
    func testEveryGlyphStartsWithAMoveAndUsesOnlySupportedCommands() {
        for glyph in SettingsGlyph.allCases {
            XCTAssertTrue(glyph.path.hasPrefix("M"), "\(glyph)")
            let commands = Set(glyph.path.filter { $0.isLetter })
            XCTAssertTrue(commands.isSubset(of: Set("MmLlHhVvCcSsQqTtAaZz")), "\(glyph): \(commands)")
        }
    }

    func testNamesAreUnique() {
        XCTAssertEqual(Set(SettingsGlyph.allCases.map(\.path)).count, SettingsGlyph.allCases.count)
    }
}
