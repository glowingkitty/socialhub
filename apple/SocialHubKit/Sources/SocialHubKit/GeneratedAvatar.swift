// Generated default avatars (docs/specs/generated-avatars.md): every identity without a photo
// shows a deterministic identicon drawn from its public identity key (the account's Ed25519
// signing public key, kept from guest to account). Nothing is stored or transferred; any device
// that knows the key draws the same picture. People whose key this device doesn't know (demo
// fixtures, public previews without a key) use `socialhub-person/<app person id>`.
//
// A byte-for-byte port of the shared Rust core (`socialhub_client_core::avatar`), like the web's
// `generated-avatar.ts`; all three are checked against docs/specs/generated-avatars.vectors.json
// (GeneratedAvatarTests.swift). Foundation only, so the views draw it synchronously.
//
// Web counterparts: frontend/src/lib/generated-avatar.ts, frontend/src/lib/media.ts (avatarSrc)
import Foundation

public struct GeneratedAvatar: Equatable, Sendable {
    public static let version = 1
    public static let palette = ["#AE5136", "#167B80", "#8858A8", "#3F7D4E", "#B4476E", "#8A6A3B", "#3B72A6", "#197B68"]
    /// The same palette as RGB numbers for `Color.hex`.
    public static let paletteRGB: [UInt32] = [0xAE5136, 0x167B80, 0x8858A8, 0x3F7D4E, 0xB4476E, 0x8A6A3B, 0x3B72A6, 0x197B68]
    public static let foreground = "#FFFFFF"
    static let domain = Array("socialhub/generated-avatar/v1\u{0}".utf8)
    static let fallbackCells: UInt16 = 0b010_101_010_101_010
    /// Geometry on the 160 × 160 tile: the grid starts at 30 and each cell is 20.
    public static let tile: Double = 160, origin: Double = 30, cell: Double = 20

    public var v: Int
    public var palette: Int
    public var background: String
    public var foreground: String
    /// 25 characters, row by row, "1" for a drawn cell.
    public var cells: String

    /// The stand-in key for a person whose public key this device does not know.
    public static func fallbackKey(_ personId: String) -> [UInt8] { Array("socialhub-person/\(personId)".utf8) }

    public static func generate(_ key: [UInt8]) -> GeneratedAvatar {
        let digest = SHA256Digest.hash(domain + key)
        let palette = Int(digest[0]) % self.palette.count
        var free = fallbackCells
        for t in 0..<15 {
            let bits = (UInt16(digest[1 + 2 * t]) | UInt16(digest[2 + 2 * t]) << 8) & 0x7fff
            if (4...11).contains(bits.nonzeroBitCount) { free = bits; break }
        }
        var cells = ""
        for row in 0..<5 {
            for column in 0..<5 {
                cells += (free >> UInt16(row * 3 + min(column, 4 - column))) & 1 == 1 ? "1" : "0"
            }
        }
        return GeneratedAvatar(v: version, palette: palette, background: self.palette[palette], foreground: foreground, cells: cells)
    }

    /// The avatar of an app person on this device: their public key when known, else the stand-in.
    public static func forPerson(_ personId: String) -> GeneratedAvatar {
        generate(IdentityKeys.shared.keyBytes(personId) ?? fallbackKey(personId))
    }

    /// Drawn cells as (row, column), row by row.
    public var drawnCells: [(row: Int, column: Int)] {
        cells.enumerated().compactMap { index, cell in cell == "1" ? (index / 5, index % 5) : nil }
    }

    public var backgroundRGB: UInt32 { Self.paletteRGB[palette] }

    /// The web's SVG, byte for byte (tests compare it with the shared vectors).
    public var svg: String {
        let path = drawnCells.map { "M\(30 + 20 * $0.column) \(30 + 20 * $0.row)h20v20h-20z" }.joined()
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"160\" height=\"160\" viewBox=\"0 0 160 160\" data-avatar=\"generated-v\(v)\"><rect width=\"160\" height=\"160\" fill=\"\(background)\"/><path fill=\"\(foreground)\" d=\"\(path)\"/></svg>"
    }
}

/// Public identity keys known on this device (live mode): app person id → base64 signing key,
/// from every person view the core returned (web `rememberIdentityKey`).
public final class IdentityKeys: @unchecked Sendable {
    public static let shared = IdentityKeys()
    private let lock = NSLock()
    private var keys: [String: String] = [:]

    public init() {}

    public func remember(_ personId: String, _ key: String?) {
        guard let key, !key.isEmpty else { return }
        lock.withLock { keys[personId] = key }
    }
    public func forget(_ personId: String) { _ = lock.withLock { keys.removeValue(forKey: personId) } }
    public func has(_ personId: String) -> Bool { lock.withLock { keys[personId] != nil } }
    public func keyBytes(_ personId: String) -> [UInt8]? {
        lock.withLock { keys[personId] }.flatMap { Data(base64Encoded: $0) }.map(Array.init)
    }
}

/// SHA-256 (FIPS 180-4) in plain Swift: Foundation only, so the kit builds on Linux too.
public enum SHA256Digest {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    public static func hash(_ data: [UInt8]) -> [UInt8] {
        var message = data
        let bitLength = UInt64(data.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) { message.append(UInt8(truncatingIfNeeded: bitLength >> UInt64(shift))) }
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var w = [UInt32](repeating: 0, count: 64)
        for block in stride(from: 0, to: message.count, by: 64) {
            for i in 0..<16 {
                let j = block + i * 4
                w[i] = UInt32(message[j]) << 24 | UInt32(message[j + 1]) << 16 | UInt32(message[j + 2]) << 8 | UInt32(message[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
            for i in 0..<64 {
                let t1 = hh &+ (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) &+ ((e & f) ^ (~e & g)) &+ k[i] &+ w[i]
                let t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) &+ ((a & b) ^ (a & c) ^ (b & c))
                hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> UInt32(24 - 8 * $0)) } }
    }
}
