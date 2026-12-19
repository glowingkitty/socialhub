// Shared files sealed under the share key (ShareInbox.swift "Files"; docs/legal/data-inventory.md
// section 1): no plaintext in the App Group, streamed records, tamper and cut detection, and an
// older build's plain file read once.
import Foundation
import XCTest
@testable import SocialHubKit

#if canImport(CryptoKit)
final class ShareInboxFilesTests: XCTestCase {
    private var root: URL!
    private var inbox: ShareInbox!
    private var folder: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        inbox = ShareInbox(directory: root, shareKey: Data(repeating: 7, count: 32))
        folder = try inbox.prepare(UUID())
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func source(_ data: Data) throws -> URL {
        let url = root.appendingPathComponent("source-\(UUID().uuidString)")
        try data.write(to: url)
        return url
    }

    func testSealedFileHasNoPlaintextAndOpens() throws {
        let plain = Data("secret holiday plans".utf8)
        try inbox.sealFile(from: try source(plain), path: "0-notes.txt", in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("0-notes.txt").path))
        let sealed = try Data(contentsOf: folder.appendingPathComponent("0-notes.txt.sealed"))
        XCTAssertNil(sealed.range(of: Data("secret".utf8)), "sealed at rest")
        XCTAssertEqual(inbox.fileData("0-notes.txt", in: folder), plain)
        XCTAssertTrue(inbox.hasFile("0-notes.txt", in: folder))
        XCTAssertNil(ShareInbox(directory: root, shareKey: Data(repeating: 9, count: 32)).fileData("0-notes.txt", in: folder), "other key")
    }

    func testLargeFileStreamsInRecordsAndDecryptsToAFile() throws {
        let plain = Data((0..<(ShareInbox.fileRecord * 2 + 17)).map { UInt8($0 % 251) })
        try inbox.sealFile(from: try source(plain), path: "1-clip.mov", in: folder)
        XCTAssertEqual(inbox.fileData("1-clip.mov", in: folder), plain)
        let out = root.appendingPathComponent("out.mov")
        try inbox.openFile("1-clip.mov", in: folder, to: out)
        XCTAssertEqual(try Data(contentsOf: out), plain)
        let read = try ShareInbox.withReadableFile(inbox, path: "1-clip.mov", in: folder) { url -> (Data, URL) in
            (try Data(contentsOf: url), url)
        }
        XCTAssertEqual(read.0, plain)
        XCTAssertFalse(FileManager.default.fileExists(atPath: read.1.path), "the temporary copy is removed")
    }

    func testExactRecordMultipleAndEmptyFile() throws {
        let exact = Data(repeating: 1, count: ShareInbox.fileRecord)
        try inbox.sealFile(from: try source(exact), path: "2-a", in: folder)
        XCTAssertEqual(inbox.fileData("2-a", in: folder), exact)
        try inbox.sealFile(Data(), path: "3-b", in: folder)
        XCTAssertEqual(inbox.fileData("3-b", in: folder), Data())
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertFalse(names.contains { $0.hasSuffix(".plain") }, "the in-memory staging copy is gone")
    }

    func testCutOrTamperedFileDoesNotOpen() throws {
        let plain = Data((0..<(ShareInbox.fileRecord + 10)).map { UInt8($0 % 7) })
        try inbox.sealFile(from: try source(plain), path: "4-c", in: folder)
        let url = folder.appendingPathComponent("4-c.sealed")
        var sealed = try Data(contentsOf: url)
        let firstLength = Int(sealed.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) })
        try sealed.prefix(4 + firstLength).write(to: url)
        XCTAssertNil(inbox.fileData("4-c", in: folder), "a cut file never opens as complete")
        try inbox.sealFile(from: try source(plain), path: "4-c", in: folder)
        sealed = try Data(contentsOf: url)
        sealed[sealed.count - 1] ^= 0xFF
        try sealed.write(to: url)
        XCTAssertNil(inbox.fileData("4-c", in: folder))
    }

    func testOlderBuildsPlainFileIsReadAndPathsAreChecked() throws {
        let plain = Data("old".utf8)
        try plain.write(to: folder.appendingPathComponent("5-old.txt"))
        XCTAssertEqual(inbox.fileData("5-old.txt", in: folder), plain)
        XCTAssertEqual(ShareInbox.fileData(nil, path: "5-old.txt", in: folder), plain)
        XCTAssertNil(inbox.fileData("../x", in: folder))
        XCTAssertThrowsError(try inbox.sealFile(plain, path: "/abs", in: folder))
    }
}
#endif
