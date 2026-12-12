#if canImport(CryptoKit)
import XCTest
@testable import SocialHubKit

final class NotificationAvatarCacheTests: XCTestCase {
    func testCacheRejectsMissingWrongKeySwappedOversizedAndTamperedEntries() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = Data(repeating: 21, count: 32)
        let cache = NotificationAvatarCache(directory: directory, notificationKey: key)
        let anna = UUID()
        let ben = UUID()
        let annaImage = Data("synthetic image data for Anna".utf8)
        let benImage = Data("synthetic image data for Ben".utf8)
        XCTAssertNil(cache.read(sender: anna))

        try cache.write(annaImage, sender: anna)
        let annaFile = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        let ciphertext = try Data(contentsOf: annaFile)
        XCTAssertNil(ciphertext.range(of: annaImage))
        XCTAssertFalse(annaFile.lastPathComponent.contains(anna.uuidString))
        XCTAssertEqual(cache.read(sender: anna), annaImage)
        let otherDevice = NotificationAvatarCache(directory: directory, notificationKey: Data(repeating: 22, count: 32))
        XCTAssertNil(otherDevice.read(sender: anna))
        XCTAssertNil(cache.read(sender: ben))

        try cache.write(benImage, sender: ben)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let benFile = try XCTUnwrap(files.first { $0 != annaFile })
        try ciphertext.write(to: benFile)
        XCTAssertNil(cache.read(sender: ben))
        var tampered = ciphertext
        tampered[tampered.startIndex] ^= 0x80
        try tampered.write(to: annaFile)
        XCTAssertNil(cache.read(sender: anna))

        try Data(repeating: 1, count: NotificationAvatarCache.maxImageBytes * 2).write(to: annaFile)
        XCTAssertNil(cache.read(sender: anna))
        try cache.write(annaImage, sender: anna)
        XCTAssertEqual(cache.read(sender: anna), annaImage)
        try cache.write(nil, sender: anna)
        XCTAssertNil(cache.read(sender: anna))
    }
}
#endif
