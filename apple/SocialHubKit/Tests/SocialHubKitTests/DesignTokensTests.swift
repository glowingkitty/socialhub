import XCTest
@testable import SocialHubKit

final class DesignTokensTests: XCTestCase {
    func testPaletteModesAndFallback() {
        for palette in DesignTokens.palettes {
            let light = DesignTokens.colors(palette: palette.id, dark: false)
            let dark = DesignTokens.colors(palette: palette.id, dark: true)
            XCTAssertNotEqual(light.page, dark.page)
            XCTAssertNotEqual(light.accent, dark.accent)
            XCTAssertEqual(DesignTokens.colorSamples(palette: palette.id, dark: true).first { $0.0 == "accent" }?.1, dark.accent)
        }
        let fallback = DesignTokens.colors(palette: "missing", dark: true)
        XCTAssertEqual(fallback.page, DesignTokens.colors(palette: DesignTokens.defaultPalette, dark: true).page)
    }

    func testAliasesAndMotionUnits() {
        XCTAssertEqual(DesignTokens.navInset, DesignTokens.space4)
        XCTAssertEqual(DesignTokens.panelPadding, DesignTokens.space24)
        XCTAssertGreaterThan(DesignTokens.durationPage, DesignTokens.durationFade)
    }
}
