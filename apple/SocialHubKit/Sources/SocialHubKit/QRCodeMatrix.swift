// QR codes without CoreImage (watchOS has no CIFilter): byte mode, versions 1–40, the four
// error-correction levels, the eight masks and the standard mask penalty (ISO/IEC 18004).
// Written for SocialHub following the public specification; the result matches the reference
// encoder module for module (SocialHubKitTests/QRCodeMatrixTests, checked against the
// frontend's `qrcode` package). The Apple Watch draws the rotating connection code with it.
import Foundation

public struct QRCodeMatrix: Equatable, Sendable {
    public enum Correction: Int, Sendable, CaseIterable {
        case low, medium, quartile, high
        /// The two format bits (L 01, M 00, Q 11, H 10).
        var formatBits: Int {
            switch self {
            case .low: 1
            case .medium: 0
            case .quartile: 3
            case .high: 2
            }
        }
    }

    public enum EncodeError: Error, Equatable { case tooLong }

    public let version: Int
    public let size: Int
    public let mask: Int
    public let correction: Correction
    /// Row-major, true = dark.
    public let modules: [[Bool]]

    public func isDark(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < size, y < size else { return false }
        return modules[y][x]
    }

    /// The smallest version that holds `text` (UTF-8, byte mode) at `correction`; `mask` nil picks
    /// the mask with the lowest penalty.
    public static func encode(_ text: String, correction: Correction = .medium, minVersion: Int = 1,
                              mask: Int? = nil) throws -> QRCodeMatrix {
        let bytes = Array(text.utf8)
        var version = max(1, minVersion)
        while true {
            guard version <= 40 else { throw EncodeError.tooLong }
            let countBits = version <= 9 ? 8 : 16
            let capacity = dataCodewords(version, correction) * 8
            if bytes.count < (1 << countBits), 4 + countBits + bytes.count * 8 <= capacity { break }
            version += 1
        }
        var bits = BitBuffer()
        bits.append(0b0100, count: 4)
        bits.append(bytes.count, count: version <= 9 ? 8 : 16)
        for byte in bytes { bits.append(Int(byte), count: 8) }
        let capacity = dataCodewords(version, correction) * 8
        bits.append(0, count: min(4, capacity - bits.count))
        bits.append(0, count: (8 - bits.count % 8) % 8)
        var pad = 0xEC
        while bits.count < capacity {
            bits.append(pad, count: 8)
            pad ^= 0xEC ^ 0x11
        }
        var data = [UInt8](repeating: 0, count: bits.count / 8)
        for (index, bit) in bits.bits.enumerated() where bit { data[index >> 3] |= UInt8(1 << (7 - (index & 7))) }
        var grid = Grid(version: version)
        grid.drawFunctionPatterns(correction: correction)
        grid.drawCodewords(interleave(data, version: version, correction: correction))
        let chosen: Int
        if let mask {
            chosen = max(0, min(7, mask))
        } else {
            var best = 0, lowest = Int.max
            for candidate in 0..<8 {
                var trial = grid
                trial.applyMask(candidate)
                trial.drawFormatBits(correction: correction, mask: candidate)
                let penalty = trial.penalty()
                if penalty < lowest { lowest = penalty; best = candidate }
            }
            chosen = best
        }
        grid.applyMask(chosen)
        grid.drawFormatBits(correction: correction, mask: chosen)
        return QRCodeMatrix(version: version, size: grid.size, mask: chosen, correction: correction, modules: grid.modules)
    }

    /// The side of one module in points when the code (plus `quietZone` modules on each side)
    /// fills `side` points; whole points or pixels keep the edges sharp on the watch.
    public func moduleSide(fitting side: Double, quietZone: Int = 2) -> Double {
        side / Double(size + 2 * quietZone)
    }

    /// How far away a phone camera can read the code: a common rule of thumb is ten times the
    /// code's printed width (without the quiet zone), in the same unit.
    public static func readingDistance(codeWidth: Double) -> Double { codeWidth * 10 }

    // MARK: Tables (ISO/IEC 18004 table 9)

    static let eccPerBlock: [[Int]] = [
        [-1, 7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
        [-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28],
        [-1, 13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 28, 26, 24, 20, 30, 24, 28, 28, 26, 30, 28, 30, 30, 30, 30, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
        [-1, 17, 28, 22, 16, 22, 28, 26, 26, 24, 28, 24, 28, 22, 24, 24, 30, 28, 28, 26, 28, 30, 24, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
    ]
    static let blockCount: [[Int]] = [
        [-1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25],
        [-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49],
        [-1, 1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 8, 10, 12, 16, 12, 17, 16, 18, 21, 20, 23, 23, 25, 27, 29, 34, 34, 35, 38, 40, 43, 45, 48, 51, 53, 56, 59, 62, 65, 68],
        [-1, 1, 1, 2, 4, 4, 4, 5, 6, 8, 8, 11, 11, 16, 16, 18, 16, 19, 21, 25, 25, 25, 34, 30, 32, 35, 37, 40, 42, 45, 48, 51, 54, 57, 60, 63, 66, 70, 74, 77, 81],
    ]

    static func rawDataModules(_ version: Int) -> Int {
        var result = (16 * version + 128) * version + 64
        if version >= 2 {
            let align = version / 7 + 2
            result -= (25 * align - 10) * align - 55
            if version >= 7 { result -= 36 }
        }
        return result
    }

    static func dataCodewords(_ version: Int, _ correction: Correction) -> Int {
        rawDataModules(version) / 8 - eccPerBlock[correction.rawValue][version] * blockCount[correction.rawValue][version]
    }

    static func alignmentPositions(_ version: Int) -> [Int] {
        guard version > 1 else { return [] }
        let count = version / 7 + 2
        let size = version * 4 + 17
        let step = (version * 8 + count * 3 + 5) / (count * 4 - 4) * 2
        var result: [Int] = []
        var position = size - 7
        while result.count < count - 1 {
            result.insert(position, at: 0)
            position -= step
        }
        return [6] + result
    }

    // MARK: Reed–Solomon

    static func multiply(_ x: Int, _ y: Int) -> Int {
        var z = 0
        for i in stride(from: 7, through: 0, by: -1) {
            z = (z << 1) ^ ((z >> 7) * 0x11D)
            z ^= ((y >> i) & 1) * x
        }
        return z & 0xFF
    }

    static func divisor(degree: Int) -> [Int] {
        var result = [Int](repeating: 0, count: degree)
        result[degree - 1] = 1
        var root = 1
        for _ in 0..<degree {
            for j in 0..<degree {
                result[j] = multiply(result[j], root)
                if j + 1 < degree { result[j] ^= result[j + 1] }
            }
            root = multiply(root, 0x02)
        }
        return result
    }

    static func remainder(_ data: ArraySlice<UInt8>, divisor: [Int]) -> [UInt8] {
        var result = [Int](repeating: 0, count: divisor.count)
        for byte in data {
            let factor = Int(byte) ^ result.removeFirst()
            result.append(0)
            for i in result.indices { result[i] ^= multiply(divisor[i], factor) }
        }
        return result.map { UInt8($0) }
    }

    static func interleave(_ data: [UInt8], version: Int, correction: Correction) -> [UInt8] {
        let blocks = blockCount[correction.rawValue][version]
        let eccLength = eccPerBlock[correction.rawValue][version]
        let raw = rawDataModules(version) / 8
        let shortBlocks = blocks - raw % blocks
        let shortLength = raw / blocks
        let rs = divisor(degree: eccLength)
        var parts: [[UInt8]] = []
        var offset = 0
        for i in 0..<blocks {
            let length = shortLength - eccLength + (i < shortBlocks ? 0 : 1)
            var block = Array(data[offset..<offset + length])
            offset += length
            let ecc = remainder(data[(offset - length)..<offset], divisor: rs)
            if i < shortBlocks { block.append(0) }
            parts.append(block + ecc)
        }
        var result: [UInt8] = []
        result.reserveCapacity(raw)
        for i in 0..<parts[0].count {
            for (j, part) in parts.enumerated() where i != shortLength - eccLength || j >= shortBlocks {
                result.append(part[i])
            }
        }
        return result
    }

    // MARK: Grid

    struct BitBuffer {
        var bits: [Bool] = []
        var count: Int { bits.count }
        mutating func append(_ value: Int, count: Int) {
            guard count > 0 else { return }
            for i in stride(from: count - 1, through: 0, by: -1) { bits.append((value >> i) & 1 == 1) }
        }
    }

    struct Grid {
        let version: Int
        let size: Int
        var modules: [[Bool]]
        var function: [[Bool]]

        init(version: Int) {
            self.version = version
            size = version * 4 + 17
            modules = Array(repeating: Array(repeating: false, count: size), count: size)
            function = modules
        }

        mutating func set(_ x: Int, _ y: Int, _ dark: Bool) {
            modules[y][x] = dark
            function[y][x] = true
        }

        mutating func drawFunctionPatterns(correction: Correction) {
            for i in 0..<size {
                set(6, i, i % 2 == 0)
                set(i, 6, i % 2 == 0)
            }
            finder(3, 3)
            finder(size - 4, 3)
            finder(3, size - 4)
            let positions = QRCodeMatrix.alignmentPositions(version)
            let last = positions.count - 1
            for (i, a) in positions.enumerated() {
                for (j, b) in positions.enumerated() where !((i == 0 && j == 0) || (i == 0 && j == last) || (i == last && j == 0)) {
                    for dy in -2...2 { for dx in -2...2 { set(a + dx, b + dy, max(abs(dx), abs(dy)) != 1) } }
                }
            }
            drawFormatBits(correction: correction, mask: 0)
            drawVersion()
        }

        mutating func finder(_ x: Int, _ y: Int) {
            for dy in -4...4 {
                for dx in -4...4 {
                    let distance = max(abs(dx), abs(dy))
                    let (cx, cy) = (x + dx, y + dy)
                    if cx >= 0, cy >= 0, cx < size, cy < size { set(cx, cy, distance != 2 && distance != 4) }
                }
            }
        }

        mutating func drawFormatBits(correction: Correction, mask: Int) {
            let data = correction.formatBits << 3 | mask
            var rem = data
            for _ in 0..<10 { rem = (rem << 1) ^ ((rem >> 9) * 0x537) }
            let bits = (data << 10 | rem) ^ 0x5412
            func bit(_ i: Int) -> Bool { (bits >> i) & 1 == 1 }
            for i in 0...5 { set(8, i, bit(i)) }
            set(8, 7, bit(6))
            set(8, 8, bit(7))
            set(7, 8, bit(8))
            for i in 9..<15 { set(14 - i, 8, bit(i)) }
            for i in 0..<8 { set(size - 1 - i, 8, bit(i)) }
            for i in 8..<15 { set(8, size - 15 + i, bit(i)) }
            set(8, size - 8, true)
        }

        mutating func drawVersion() {
            guard version >= 7 else { return }
            var rem = version
            for _ in 0..<12 { rem = (rem << 1) ^ ((rem >> 11) * 0x1F25) }
            let bits = version << 12 | rem
            for i in 0..<18 {
                let dark = (bits >> i) & 1 == 1
                let a = size - 11 + i % 3, b = i / 3
                set(a, b, dark)
                set(b, a, dark)
            }
        }

        mutating func drawCodewords(_ data: [UInt8]) {
            var i = 0
            var right = size - 1
            while right >= 1 {
                if right == 6 { right = 5 }
                for vertical in 0..<size {
                    for j in 0..<2 {
                        let x = right - j
                        let upward = (right + 1) & 2 == 0
                        let y = upward ? size - 1 - vertical : vertical
                        if !function[y][x] && i < data.count * 8 {
                            modules[y][x] = (data[i >> 3] >> (7 - (i & 7))) & 1 == 1
                            i += 1
                        }
                    }
                }
                right -= 2
            }
        }

        mutating func applyMask(_ mask: Int) {
            for y in 0..<size {
                for x in 0..<size where !function[y][x] {
                    let invert: Bool
                    switch mask {
                    case 0: invert = (x + y) % 2 == 0
                    case 1: invert = y % 2 == 0
                    case 2: invert = x % 3 == 0
                    case 3: invert = (x + y) % 3 == 0
                    case 4: invert = (x / 3 + y / 2) % 2 == 0
                    case 5: invert = x * y % 2 + x * y % 3 == 0
                    case 6: invert = (x * y % 2 + x * y % 3) % 2 == 0
                    default: invert = ((x + y) % 2 + x * y % 3) % 2 == 0
                    }
                    if invert { modules[y][x].toggle() }
                }
            }
        }

        func penalty() -> Int {
            var result = 0
            for horizontal in [true, false] {
                for a in 0..<size {
                    var color = false
                    var run = 0
                    var history = [Int](repeating: 0, count: 7)
                    for b in 0..<size {
                        let dark = horizontal ? modules[a][b] : modules[b][a]
                        if dark == color {
                            run += 1
                            if run == 5 { result += 3 } else if run > 5 { result += 1 }
                        } else {
                            addHistory(run, &history)
                            if !color { result += countPatterns(history) * 40 }
                            color = dark
                            run = 1
                        }
                    }
                    if color { addHistory(run, &history); run = 0 }
                    run += size
                    addHistory(run, &history)
                    result += countPatterns(history) * 40
                }
            }
            for y in 0..<(size - 1) {
                for x in 0..<(size - 1) {
                    let c = modules[y][x]
                    if c == modules[y][x + 1] && c == modules[y + 1][x] && c == modules[y + 1][x + 1] { result += 3 }
                }
            }
            let dark = modules.reduce(0) { $0 + $1.filter { $0 }.count }
            let total = size * size
            let k = (abs(dark * 20 - total * 10) + total - 1) / total - 1
            return result + k * 10
        }

        func addHistory(_ length: Int, _ history: inout [Int]) {
            var length = length
            if history[0] == 0 { length += size }
            history.removeLast()
            history.insert(length, at: 0)
        }

        func countPatterns(_ h: [Int]) -> Int {
            let n = h[1]
            let core = n > 0 && h[2] == n && h[3] == n * 3 && h[4] == n && h[5] == n
            return (core && h[0] >= n * 4 && h[6] >= n ? 1 : 0) + (core && h[6] >= n * 4 && h[0] >= n ? 1 : 0)
        }
    }
}
