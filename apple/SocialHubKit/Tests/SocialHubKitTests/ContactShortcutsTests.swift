import XCTest
@testable import SocialHubKit

final class ContactShortcutsTests: XCTestCase {
    private func contact(_ id: String, _ name: String, nickname: String? = nil, handle: String = "") -> SpotlightEntry {
        SpotlightEntry.contact(id: id, name: name, privateName: nickname, handle: handle, thumbnail: nil)!
    }

    func testContactCarriesNicknameAndHandleAsAlternateNames() throws {
        let entry = contact("acct:1", " Ana Müller ", nickname: "Anni", handle: "@ana")
        XCTAssertEqual(entry.kind, .contact)
        XCTAssertTrue(entry.canCallInSocialHub)
        XCTAssertEqual(entry.title, "Ana Müller")
        XCTAssertEqual(entry.nickname, "Anni")
        XCTAssertEqual(entry.alternateNames, ["Anni", "ana"])
        XCTAssertEqual(SpotlightEntry.route(for: entry.identifier)?.kind, .contact)
    }

    func testNicknameEqualToTheNameIsDropped() {
        let entry = contact("acct:1", "Ana", nickname: " ana ", handle: "")
        XCTAssertNil(entry.nickname)
        XCTAssertEqual(entry.alternateNames, [])
    }

    func testThumbnailKeyIsPartOfEquality() {
        let a = SpotlightEntry.contact(id: "acct:1", name: "Ana", privateName: nil, handle: "", thumbnail: "img:1")
        let b = SpotlightEntry.contact(id: "acct:1", name: "Ana", privateName: nil, handle: "", thumbnail: "img:2")
        XCTAssertNotEqual(a, b)
        XCTAssertNil(SpotlightEntry.contact(id: "acct:1", name: "Ana", privateName: nil, handle: "", thumbnail: "")?.thumbnail)
    }

    func testMatchingRanksWholeThenPrefixThenWordThenAnywhere() {
        let entries = [
            contact("4", "Marianne Kohl"),
            contact("3", "Leo Mar"),
            contact("2", "Mareike Stein"),
            contact("1", "Mar"),
            contact("5", "Tomás", nickname: "Ramar"),
        ]
        XCTAssertEqual(ContactShortcuts.matches(entries, query: "mar").map(\.id), ["1", "2", "4", "3", "5"])
    }

    func testMatchingIgnoresCaseAccentsAndAt() {
        let entries = [contact("1", "José Ñúñez", handle: "@jose"), contact("2", "Kim")]
        XCTAssertEqual(ContactShortcuts.matches(entries, query: "NUNEZ").map(\.id), ["1"])
        XCTAssertEqual(ContactShortcuts.matches(entries, query: "@jose").map(\.id), ["1"])
        XCTAssertEqual(ContactShortcuts.matches(entries, query: "zzz"), [])
    }

    func testOnlyContactsAreOfferedAndEmptyQuerySuggestsInNameOrder() {
        let entries = [
            contact("2", "Zoe"),
            SpotlightEntry(kind: .profile, id: "9", title: "Adam")!,
            contact("1", "anna"),
        ]
        XCTAssertEqual(ContactShortcuts.matches(entries, query: "a").map(\.id), ["1"])
        XCTAssertEqual(ContactShortcuts.matches(entries, query: " ").map(\.id), ["1", "2"])
        XCTAssertEqual(ContactShortcuts.suggested(entries, limit: 1).map(\.id), ["1"])
    }

    func testDeepLinksRoundTripWithEncodedIds() throws {
        for id in ["acct:abc-123", "person/with slash?#%", "Zoë"] {
            let open = try XCTUnwrap(ContactShortcuts.url(.open(id)))
            XCTAssertEqual(ContactShortcuts.action(from: open), .open(id))
            let message = try XCTUnwrap(ContactShortcuts.url(.message(id)))
            XCTAssertEqual(ContactShortcuts.action(from: message), .message(id))
        }
    }

    func testDeepLinksNeverStartCalls() throws {
        XCTAssertNil(ContactShortcuts.url(.call("acct:1", video: false)))
        XCTAssertNil(ContactShortcuts.action(from: try XCTUnwrap(URL(string: "socialhub://contact/acct:1/call"))))
        XCTAssertNil(ContactShortcuts.action(from: try XCTUnwrap(URL(string: "socialhub://contact/acct:1/video"))))
    }

    func testOtherLinksAreNotContactLinks() throws {
        for link in ["socialhub://design", "socialhub://contact/", "https://contact/acct:1", "socialhub://contact/a/b/c"] {
            XCTAssertNil(ContactShortcuts.action(from: try XCTUnwrap(URL(string: link))), link)
        }
    }
}
