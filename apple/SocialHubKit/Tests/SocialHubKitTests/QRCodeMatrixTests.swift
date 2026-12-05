import XCTest
@testable import SocialHubKit

/// The watch's QR encoder against the reference encoder (the frontend's `qrcode` package, byte
/// mode, the same version, level and mask): FNV-1a over the row-major modules must match.
final class QRCodeMatrixTests: XCTestCase {
    static let reference: [(String, QRCodeMatrix.Correction, Int, Int, Int, String)] = [
    ("HELLO world", .medium, 0, 1, 21, "9d15cac7"),
    ("https://socialhub.com/connect#c=v1.a1b2c3d4e5f6a7b8.1796515200.ffffffffffffffff0123456789abcdef0123456789abcdef0123456789abcdef.AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde&u=glowingkitty&k=Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_abc", .low, 3, 10, 57, "d5d29677"),
    ("https://socialhub.com/connect#c=v1.a1b2c3d4e5f6a7b8.1796515200.ffffffffffffffff0123456789abcdef0123456789abcdef0123456789abcdef.AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde&u=glowingkitty&k=Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_Zx9_abc", .medium, 6, 11, 61, "91f153dd"),
    ("Gr\u{00fc}\u{00df}e aus Berlin \u{2013} xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", .quartile, 5, 7, 45, "2f1b4c31"),
    ("SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub ", .high, 2, 23, 109, "30531b13"),
    ("SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub SocialHub ", .low, 7, 11, 61, "4c164617"),
    ("012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789", .medium, 1, 7, 45, "df9ab884"),
    ("ab", .high, 4, 1, 21, "74510197"),
    ]

    static func fnv(_ matrix: QRCodeMatrix) -> String {
        var hash: UInt32 = 0x811c9dc5
        for row in matrix.modules { for dark in row { hash ^= dark ? 1 : 0; hash = hash &* 0x01000193 } }
        return String(hash, radix: 16)
    }

    func testMatchesReferenceEncoder() throws {
        for (text, correction, mask, version, size, hash) in Self.reference {
            let matrix = try QRCodeMatrix.encode(text, correction: correction, mask: mask)
            XCTAssertEqual(matrix.version, version, text)
            XCTAssertEqual(matrix.size, size, text)
            XCTAssertEqual(Self.fnv(matrix), hash, text)
        }
    }

    func testVersionOneRows() throws {
        let rows = try QRCodeMatrix.encode("HELLO world", correction: .medium, mask: 0).modules
            .map { $0.map { $0 ? "1" : "0" }.joined() }
        XCTAssertEqual(rows.first, "111111100010101111111")
        XCTAssertEqual(rows[8], "101010100011000010010")
        XCTAssertEqual(rows.last, "111111101111100100111")
    }

    func testPicksAMaskAndRejectsTooLong() throws {
        let matrix = try QRCodeMatrix.encode("https://socialhub.com/connect#c=v1.abc", correction: .low)
        XCTAssertTrue((0..<8).contains(matrix.mask))
        XCTAssertThrowsError(try QRCodeMatrix.encode(String(repeating: "x", count: 3_000), correction: .high))
    }

    func testModuleSideAndReadingDistance() throws {
        let matrix = try QRCodeMatrix.encode(String(repeating: "a", count: 232), correction: .low)
        XCTAssertEqual(matrix.size, 57)
        XCTAssertEqual(matrix.moduleSide(fitting: 183, quietZone: 2), 3, accuracy: 0.01)
        XCTAssertEqual(QRCodeMatrix.readingDistance(codeWidth: 3), 30)
    }
}
