// Generated default avatars (docs/specs/generated-avatars.md): the Swift port against the shared
// vectors that the Rust core and the web port check too, so web and Apple draw the same avatar
// for the same key. Written but unrun (apple/README.md "Written but unrun").
import XCTest
@testable import SocialHubKit

final class GeneratedAvatarTests: XCTestCase {
    struct Vector: Decodable { var key: String; var palette: Int; var background: String; var foreground: String; var cells: String; var svg: String }
    struct File: Decodable { var v: Int; var vectors: [Vector] }

    static func vectors() throws -> File {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/specs/generated-avatars.vectors.json")
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }

    static func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).map { offset in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
        }
    }

    func testTheSwiftPortMatchesTheSharedVectorsByteForByte() throws {
        let file = try Self.vectors()
        XCTAssertEqual(file.v, GeneratedAvatar.version)
        XCTAssertGreaterThan(file.vectors.count, 15)
        for vector in file.vectors {
            let avatar = GeneratedAvatar.generate(Self.bytes(vector.key))
            XCTAssertEqual(avatar.palette, vector.palette, vector.key)
            XCTAssertEqual(avatar.background, vector.background, vector.key)
            XCTAssertEqual(avatar.foreground, vector.foreground, vector.key)
            XCTAssertEqual(avatar.cells, vector.cells, vector.key)
            XCTAssertEqual(avatar.svg, vector.svg, vector.key)
        }
    }

    func testSHA256MatchesKnownDigests() {
        let hex = { (bytes: [UInt8]) in bytes.map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(hex(SHA256Digest.hash([])), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(hex(SHA256Digest.hash(Array("abc".utf8))), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(hex(SHA256Digest.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    func testSameKeySameAvatarDifferentKeysDiffer() {
        let keys = (0..<300).map { SHA256Digest.hash(Array("sample-key-\($0)".utf8)) }
        XCTAssertEqual(GeneratedAvatar.generate(keys[3]), GeneratedAvatar.generate(keys[3]))
        let distinct = Set(keys.map { key -> String in
            let avatar = GeneratedAvatar.generate(key)
            return "\(avatar.palette):\(avatar.cells)"
        })
        XCTAssertGreaterThanOrEqual(distinct.count, 297)
    }

    func testAKnownPublicKeyWinsOverTheStandInKey() throws {
        let keys = IdentityKeys()
        XCTAssertNil(keys.keyBytes("acct:x"))
        keys.remember("acct:x", Data(count: 32).base64EncodedString())
        XCTAssertEqual(keys.keyBytes("acct:x"), [UInt8](repeating: 0, count: 32))
        let zeros = try XCTUnwrap(try Self.vectors().vectors.first { $0.key == String(repeating: "0", count: 64) })
        XCTAssertEqual(GeneratedAvatar.generate(keys.keyBytes("acct:x")!).svg, zeros.svg)
        let marco = try XCTUnwrap(try Self.vectors().vectors.first { $0.key == "736f6369616c6875622d706572736f6e2f6d6172636f" })
        XCTAssertEqual(GeneratedAvatar.generate(GeneratedAvatar.fallbackKey("marco")).svg, marco.svg)
        keys.forget("acct:x")
        XCTAssertFalse(keys.has("acct:x"))
    }

    func testBannersNameThePersonWhoseAvatarTheyShow() {
        let request = PendingRequest(id: "r1", personId: "acct:a1", name: "river_jo")
        XCTAssertEqual(InAppBanner.request(request).personId, "acct:a1")
        XCTAssertEqual(InAppBanner.accepted(id: "1", name: "sam", personId: "acct:a3").personId, "acct:a3")
        XCTAssertNil(InAppBanner.message(id: "1", sender: "Supper club", text: "", conversationId: "g").personId)
    }

    func testLiveStatusAndPeopleRegisterTheirPublicKeys() {
        let status = CoreStatus(["signed_in": true, "account": ["id": "a1", "username": "ari", "signing_public_key": "AAAA"]])
        XCTAssertEqual(status.signingPublicKey, "AAAA")
    }
}
