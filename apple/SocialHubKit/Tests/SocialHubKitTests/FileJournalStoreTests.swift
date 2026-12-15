#if canImport(Darwin) && canImport(SQLite3)
import Foundation
import XCTest
@testable import SocialHubKit

final class FileJournalStoreTests: XCTestCase {
    private func testStore() throws -> FileJournalStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("chat-journal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return FileJournalStore(directory: directory)
    }

    private func record(_ key: String, _ pages: [JSONValue]) -> JSONValue {
        ["v": 3, "api_url": "https://example.invalid", "ciphertext": .string(key), "pages": .array(pages)]
    }

    func testLegacyJSONMigratesInPlaceAndPageReadsRoundTrip() throws {
        let store = try testStore()
        let legacy: JSONValue = ["v": 2, "ciphertext": "old"]
        try store.save(legacy)
        XCTAssertEqual(try store.loadChatHeader(), legacy)
        XCTAssertEqual(try store.load(), legacy)
        let pages: [JSONValue] = ["first", "second", "third"]
        let v3 = record("new", pages)
        try store.save(v3)
        let header = try XCTUnwrap(store.loadChatHeader())
        XCTAssertEqual(header["detached_pages"], true)
        XCTAssertTrue(header["pages"].isNull)
        XCTAssertEqual(try store.loadChatPage(slot: 2), "third")
        XCTAssertEqual(try store.loadChatPage(slot: 0), "first")
        XCTAssertNil(try store.loadChatPage(slot: 3))
        XCTAssertThrowsError(try store.loadChatPage(slot: -1))
        XCTAssertEqual(try store.load(), v3)
    }

    func testReplacementDropsOldSlotsAndClearRemovesTheDatabase() throws {
        let store = try testStore()
        try store.save(record("generation-a", ["a0", "a1"]))
        let replacement = record("generation-b", ["b0"])
        try store.save(replacement)
        XCTAssertEqual(try store.loadChatHeader()?["ciphertext"], "generation-b")
        XCTAssertNil(try store.loadChatPage(slot: 1))
        XCTAssertEqual(try store.loadChatPage(slot: 0), "b0")
        XCTAssertEqual(try store.load(), replacement)
        try store.clear()
        XCTAssertNil(try store.load())
        XCTAssertNil(try store.loadChatHeader())
        XCTAssertNoThrow(try store.clear())
    }

    func testEmptyPageDirectoryAndFallbackToLegacyRecord() throws {
        let store = try testStore()
        let empty = record("empty", [])
        try store.save(empty)
        XCTAssertEqual(try store.load(), empty)
        XCTAssertNil(try store.loadChatPage(slot: 0))
        let legacy: JSONValue = ["v": 2, "ciphertext": "small-account"]
        try store.save(legacy)
        XCTAssertEqual(try store.loadChatHeader(), legacy)
        XCTAssertEqual(try store.load(), legacy)
    }
}
#endif
