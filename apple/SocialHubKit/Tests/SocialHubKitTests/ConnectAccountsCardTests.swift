import XCTest
@testable import SocialHubKit

/// Who sees the Posts connect card (web tests/unit/connect-accounts-card.spec.ts).
final class ConnectAccountsCardTests: XCTestCase {
    private let direct = BufferConnection(connected: true, accounts: [BufferAccount(id: "d", keyHint: "1234", provider: .discord)])

    func testShowsOnlyWithoutBufferAndNotClosed() {
        XCTAssertTrue(ConnectAccountsCard.shows(account: true, connection: .disconnected, dismissed: false))
        XCTAssertTrue(ConnectAccountsCard.shows(account: true, connection: direct, dismissed: false))
        XCTAssertFalse(ConnectAccountsCard.shows(account: true, connection: BufferConnection(connected: true), dismissed: false))
        XCTAssertFalse(ConnectAccountsCard.shows(account: true, connection: .disconnected, dismissed: true))
        XCTAssertFalse(ConnectAccountsCard.shows(account: false, connection: .disconnected, dismissed: false))
    }

    func testStaysHiddenWhileUnknown() {
        XCTAssertFalse(ConnectAccountsCard.shows(account: true, connection: nil, dismissed: false))
        XCTAssertFalse(ConnectAccountsCard.shows(account: true, connection: .disconnected, dismissed: nil))
    }

    func testListsBufferNetworksOnly() {
        XCTAssertEqual(ConnectAccountsCard.services.count, 7)
        XCTAssertFalse(ConnectAccountsCard.services.contains("discord"))
        XCTAssertFalse(ConnectAccountsCard.services.contains("telegram"))
    }
}
