import XCTest
@testable import SocialHubKit

final class TabPaneSelectionTests: XCTestCase {
    func testWideTabBorrowsPaneOnlyWhenItHasNoPaneOfItsOwn() {
        var selection = TabPaneSelection()
        let open: Set<AppSection> = [.chats, .events]
        selection.switchTab(from: .chats, to: .posts, keepVisible: true, hasPane: open.contains)
        XCTAssertEqual(selection.owner(in: .posts), .chats)
        selection.switchTab(from: .posts, to: .spaces, keepVisible: true, hasPane: open.contains)
        XCTAssertEqual(selection.owner(in: .spaces), .chats)
        selection.switchTab(from: .spaces, to: .events, keepVisible: true, hasPane: open.contains)
        XCTAssertEqual(selection.owner(in: .events), .events)
        selection.switchTab(from: .events, to: .chats, keepVisible: true, hasPane: open.contains)
        XCTAssertEqual(selection.owner(in: .chats), .chats)
    }

    func testNarrowSwitchAndExplicitCloseReleaseBorrowedPane() {
        var selection = TabPaneSelection()
        let open: Set<AppSection> = [.chats]
        selection.switchTab(from: .chats, to: .posts, keepVisible: false, hasPane: open.contains)
        XCTAssertEqual(selection.owner(in: .posts), .posts)
        selection.switchTab(from: .chats, to: .posts, keepVisible: true, hasPane: open.contains)
        XCTAssertEqual(selection.owner(in: .posts), .chats)
        selection.useOwnPane()
        XCTAssertEqual(selection.owner(in: .posts), .posts)
    }
}
