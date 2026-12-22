// Landscape layout rules (owner request, 5 Dec 2026; web landscape.css and
// tests/flows/landscape.spec.ts): the same screen width gets the same layout as the web.
import XCTest
@testable import SocialHubKit

final class LandscapeLayoutTests: XCTestCase {
    func testWideUsesTheWholeScreenWidthLikeTheWeb() {
        // iPhone Pro Max landscape: 932pt screen, 59pt side insets → 814pt safe width, side by side.
        XCTAssertTrue(LandscapeLayout.isWide(safeWidth: 814, leading: 59, trailing: 59))
        // iPhone 16 Pro Max (956pt, 62pt insets).
        XCTAssertTrue(LandscapeLayout.isWide(safeWidth: 832, leading: 62, trailing: 62))
        // iPhone 15/16 landscape (844pt): one column, like the web at 844px.
        XCTAssertFalse(LandscapeLayout.isWide(safeWidth: 750, leading: 47, trailing: 47))
        // iPhone SE landscape (667pt, no notch).
        XCTAssertFalse(LandscapeLayout.isWide(safeWidth: 667))
        // iPad portrait (820) and landscape (1180), Mac windows: unchanged.
        XCTAssertFalse(LandscapeLayout.isWide(safeWidth: 820))
        XCTAssertTrue(LandscapeLayout.isWide(safeWidth: 1180))
        XCTAssertTrue(LandscapeLayout.isWide(safeWidth: 900))
        XCTAssertFalse(LandscapeLayout.isWide(safeWidth: 899))
        XCTAssertEqual(LandscapeLayout.screenWidth(safeWidth: 814, leading: 59, trailing: 59), 932)
        XCTAssertEqual(LandscapeLayout.screenWidth(safeWidth: 800, leading: -1, trailing: 0), 800)
    }

    func testChatSplitCoversIPadPortraitUpToTheWideLayout() {
        XCTAssertTrue(LandscapeLayout.isChatSplit(width: 820), "iPad Air portrait")
        XCTAssertTrue(LandscapeLayout.isChatSplit(width: 768), "iPad mini portrait")
        XCTAssertTrue(LandscapeLayout.isChatSplit(width: 700))
        XCTAssertTrue(LandscapeLayout.isChatSplit(width: 899))
        XCTAssertFalse(LandscapeLayout.isChatSplit(width: 699))
        XCTAssertFalse(LandscapeLayout.isChatSplit(width: 900), "the wide layout takes over")
        XCTAssertFalse(LandscapeLayout.isChatSplit(width: 1180), "iPad landscape")
        XCTAssertFalse(LandscapeLayout.isChatSplit(width: 402), "phone")
        XCTAssertEqual(LandscapeLayout.chatSplitBreakpoint, 700)
        XCTAssertEqual(LandscapeLayout.chatSplitListColumn, 320)
        XCTAssertLessThan(LandscapeLayout.chatSplitListColumn, LandscapeLayout.chatSplitBreakpoint / 2)
    }

    func testShortLandscapeIsAPhoneOnItsSide() {
        XCTAssertTrue(LandscapeLayout.isShortLandscape(width: 844, height: 390))
        XCTAssertTrue(LandscapeLayout.isShortLandscape(width: 932, height: 430))
        XCTAssertTrue(LandscapeLayout.isShortLandscape(width: 667, height: 375))
        XCTAssertFalse(LandscapeLayout.isShortLandscape(width: 390, height: 844), "portrait phone")
        XCTAssertFalse(LandscapeLayout.isShortLandscape(width: 1180, height: 820), "iPad landscape")
        XCTAssertFalse(LandscapeLayout.isShortLandscape(width: 500, height: 500), "square")
    }

    func testShareUsesTwoColumnsOnlyFullScreen() {
        XCTAssertTrue(LandscapeLayout.shareTwoColumns(width: 844, height: 390))
        XCTAssertTrue(LandscapeLayout.shareTwoColumns(width: 667, height: 375))
        // 932pt: the share screen is the side pane, one column that scrolls.
        XCTAssertFalse(LandscapeLayout.shareTwoColumns(width: 932, height: 430))
        XCTAssertFalse(LandscapeLayout.shareTwoColumns(width: 402, height: 874))
    }

    func testShareSizesFitTheShortHeight() {
        // 844×390, demo: QR 390 − 52 − 28 − 12 − 8 = 290 → 236 max; photo 32% = 124.8 → 120.
        let full = LandscapeLayout.shareSizes(height: 390, wide: false, canInvite: false, pending: false)
        XCTAssertEqual(full, ShareLayout(top: 52, qr: 236, portrait: 120, bottom: 12))
        // Invite row and pending requests: 375 − 52 − 28 − 53 − 86 − 8 = 148.
        let tight = LandscapeLayout.shareSizes(height: 375, wide: false, canInvite: true, pending: true)
        XCTAssertEqual(tight.qr, 148)
        XCTAssertEqual(tight.portrait, 120)
        XCTAssertLessThanOrEqual(tight.top + ShareLayout.caption + tight.qr + ShareLayout.inviteRow + tight.bottom, 375)
        XCTAssertEqual(LandscapeLayout.shareSizes(height: 402, wide: true, canInvite: true, pending: true),
                       ShareLayout(top: 58, qr: 160, portrait: 96, bottom: 100))
    }

    func testCoverHeightCapsAtFortyFivePercent() {
        XCTAssertEqual(LandscapeLayout.coverHeight(regular: 200, screenHeight: 390, short: true), 175)
        XCTAssertEqual(LandscapeLayout.coverHeight(regular: 256, screenHeight: 430, short: true), 193)
        XCTAssertEqual(LandscapeLayout.coverHeight(regular: 200, screenHeight: 874, short: false), 200)
        XCTAssertEqual(LandscapeLayout.coverHeight(regular: 100, screenHeight: 390, short: true), 100)
    }

    func testCompactProfileHeaderMatchesTheWeb() {
        let header = LandscapeLayout.compactProfileHeader(width: 844)
        XCTAssertEqual(header.topPadding, 64)
        XCTAssertEqual(header.portrait, 110)
        XCTAssertEqual(header.circleHeight, 760)
        XCTAssertEqual(header.circleTop, -641)
        // The circle's edge crosses the photo's centre.
        XCTAssertEqual(header.circleBottom, header.topPadding + header.portrait / 2)
        XCTAssertEqual(header.circleWidth, 1400)
        XCTAssertEqual(LandscapeLayout.compactProfileHeader(width: 1000).circleWidth, 1600)
        // Photo, name and a line of text fit a 390pt-tall screen.
        XCTAssertLessThan(header.topPadding + header.portrait + 10 + 31, 390 * 0.6)
    }
}
