import XCTest
@testable import SocialHubKit

final class RefinedDesignTests: XCTestCase {
    func testOnUnlessTheEarlierDesignIsAskedFor() {
        XCTAssertEqual(RefinedDesign.choose(arguments: [], stored: nil), .refined)
        XCTAssertEqual(RefinedDesign.choose(arguments: [], stored: "nonsense"), .refined)
        XCTAssertEqual(RefinedDesign.choose(arguments: [], stored: "refined"), .refined)
        XCTAssertTrue(RefinedDesign.isOn)
    }

    func testTheLaunchArgumentWins() {
        XCTAssertEqual(RefinedDesign.choose(arguments: ["app", "-SHLook", "refined"], stored: "current"), .refined)
        XCTAssertEqual(RefinedDesign.choose(arguments: ["app", "-SHLook", "current"], stored: "refined"), .current)
        XCTAssertEqual(RefinedDesign.choose(arguments: ["app", "-SHLook"], stored: "refined"), .refined)
        XCTAssertEqual(RefinedDesign.choose(arguments: ["app", "-SHLook", "other"], stored: nil), .refined)
    }

    func testUITestsIgnoreTheStoredChoice() {
        XCTAssertEqual(RefinedDesign.choose(arguments: ["-SHUITest"], stored: "refined"), .current)
        XCTAssertEqual(RefinedDesign.choose(arguments: ["-SHUITest", "-SHLook", "refined"], stored: nil), .refined)
    }

    func testColoursOfTheBoards() {
        let dark = RefinedTokens.colors(palette: "terracotta", dark: true)
        XCTAssertEqual(dark.page, 0x15100dff)
        XCTAssertEqual(dark.accent, 0xf6b18eff)
        XCTAssertEqual(RefinedTokens.colors(palette: "missing", dark: true), dark)
        for palette in DesignTokens.palettes {
            XCTAssertNotEqual(RefinedTokens.colors(palette: palette.id, dark: false), RefinedTokens.colors(palette: palette.id, dark: true))
        }
        XCTAssertEqual(Set([RefinedTokens.settingsYou, RefinedTokens.settingsSafety, RefinedTokens.settingsApp, RefinedTokens.settingsHelp]).count, 4)
    }

    /// The path reader stops silently at anything it doesn't know, so count the parts it understood.
    func testEveryIconIsReadCompletely() {
        for icon in LucideIcon.allCases {
            for path in [icon.path, icon.dots].compactMap({ $0 }) {
                let commands = SVGPath.parse(path)
                let moves = commands.filter { if case .move = $0 { true } else { false } }.count
                let closes = commands.filter { $0 == .close }.count
                XCTAssertEqual(moves, path.filter { $0 == "M" || $0 == "m" }.count, icon.rawValue)
                XCTAssertEqual(closes, path.filter { $0 == "Z" || $0 == "z" }.count, icon.rawValue)
                for case .line(let point) in commands { assertInside(point, icon) }
                for case .move(let point) in commands { assertInside(point, icon) }
                for case .cubic(_, _, let point) in commands { assertInside(point, icon) }
            }
        }
    }

    private func assertInside(_ point: SVGPoint, _ icon: LucideIcon) {
        XCTAssertTrue((0...24).contains(point.x) && (0...24).contains(point.y), "\(icon.rawValue): \(point)")
    }

    func testTheWebsIconMapping() {
        XCTAssertEqual(RefinedIcons.action["delete"], .trash2)
        XCTAssertEqual(RefinedIcons.glyph["met"], .mapPinned)
        XCTAssertEqual(RefinedIcons.settings["shield"], .shieldCheck)
        XCTAssertEqual(RefinedIcons.section["people"], .users)
        XCTAssertEqual(RefinedIcons.interestIcon(key: "climbing", category: "sports"), .mountain)
        XCTAssertEqual(RefinedIcons.interestIcon(key: "chess", category: "games"), .dices)
        XCTAssertEqual(RefinedIcons.interestIcon(key: "custom:kites", category: nil), .tag)
    }
}
