// Shared placeholder values for the SwiftUI demo. Web: frontend/src/lib/media.ts.
import Foundation

public enum DemoMedia {
    public static let palette: [UInt32] = [
        0xAE5136, 0x167B80, 0xD27B32, 0x6B5CA5, 0x3F7D4E, 0x2F5D8A, 0xB4476E, 0x8A6A3B,
    ]

    /// FNV-1a over the UTF-8 bytes, with unsigned 32-bit overflow.
    public static func hash(_ key: String) -> UInt32 {
        key.utf8.reduce(0x811c9dc5) { ($0 ^ UInt32($1)) &* 0x01000193 }
    }

    public static func avatarColors(_ id: String) -> (UInt32, UInt32) {
        let value = hash(id)
        let first = Int(value % 8)
        let second = Int((value >> 8) % 8)
        return (palette[first], palette[second == first ? (second + 1) % 8 : second])
    }

    public static func initials(_ name: String) -> String {
        let letters = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap { word in
            word.unicodeScalars.first { CharacterSet.letters.contains($0) || $0.properties.numericType != nil }
        }
        return letters.isEmpty ? "?" : letters.map(String.init).joined().uppercased()
    }
}
