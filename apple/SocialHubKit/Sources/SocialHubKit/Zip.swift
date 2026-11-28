// A small ZIP writer for the data export: stored entries (no compression; media is already
// compressed), UTF-8 names, CRC-32 computed by streaming each file in 1 MiB chunks, so large
// media is never held in memory. Classic ZIP (no ZIP64): each file and the archive stay below
// 4 GiB. `ZipArchive.read` reads a stored archive back (tests and the export self-check).
//
// Web counterpart: frontend/src/lib/privacy/zip.ts
import Foundation

public enum ZipError: Error, Equatable {
    case duplicatePath(String)
    case tooLarge
    case notAZip
    case crcMismatch(String)
}

public enum ZipArchive {
    public enum Source: Sendable {
        case data(Data)
        case file(URL)
    }
    public struct Entry: Sendable {
        public var path: String
        public var source: Source
        public init(path: String, source: Source) { self.path = path; self.source = source }
        public init(path: String, text: String) { self.init(path: path, source: .data(Data(text.utf8))) }
    }

    static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
    public static func crc32(_ data: Data, previous: UInt32 = 0) -> UInt32 {
        var c = ~previous
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return ~c
    }

    private static let chunk = 1 << 20
    private static func forEachChunk(_ source: Source, _ body: (Data) throws -> Void) throws {
        switch source {
        case .data(let data):
            try body(data)
        case .file(let url):
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            while let piece = try handle.read(upToCount: chunk), !piece.isEmpty { try body(piece) }
        }
    }
    private static func size(_ source: Source) throws -> UInt64 {
        switch source {
        case .data(let data): UInt64(data.count)
        case .file(let url): (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
        }
    }

    private static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    private static func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8(v >> 24)] }

    static func dos(_ date: Date) -> (time: UInt16, day: UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let hour: Int = c.hour ?? 0, minute: Int = c.minute ?? 0, second: Int = c.second ?? 0
        let year: Int = max(0, (c.year ?? 1980) - 1980), month: Int = c.month ?? 1, dayOfMonth: Int = c.day ?? 1
        let time = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let day = UInt16((year << 9) | (month << 5) | dayOfMonth)
        return (time, day)
    }

    /// Writes the archive to `url` (replacing it). `progress(done, total)` counts bytes read.
    public static func write(_ entries: [Entry], to url: URL, date: Date = Date(),
                             progress: ((UInt64, UInt64) -> Void)? = nil) throws {
        var seen = Set<String>()
        for entry in entries where !seen.insert(entry.path).inserted { throw ZipError.duplicatePath(entry.path) }
        let sizes = try entries.map { try size($0.source) }
        let total = sizes.reduce(0, +)
        let stamp = dos(date)
        _ = FileManager.default.createFile(atPath: url.path, contents: nil)
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        var central = Data()
        var offset: UInt64 = 0
        var done: UInt64 = 0
        for (entry, size) in zip(entries, sizes) {
            guard size < 0xFFFF_FFFF, offset < 0xFFFF_FFFF else { throw ZipError.tooLarge }
            var crc: UInt32 = 0
            try forEachChunk(entry.source) { piece in
                crc = crc32(piece, previous: crc)
                done += UInt64(piece.count)
                progress?(done, total * 2)
            }
            let name = Data(entry.path.utf8)
            let length = UInt32(size)
            let nameLength = UInt16(name.count)
            var local = Data()
            for part: [UInt8] in [le32(0x0403_4B50), le16(20), le16(0x0800), le16(0), le16(stamp.time), le16(stamp.day),
                                  le32(crc), le32(length), le32(length), le16(nameLength), le16(0)] {
                local.append(contentsOf: part)
            }
            local.append(name)
            try out.write(contentsOf: local)
            try forEachChunk(entry.source) { piece in
                try out.write(contentsOf: piece)
                done += UInt64(piece.count)
                progress?(done, total * 2)
            }
            for part: [UInt8] in [le32(0x0201_4B50), le16(20), le16(20), le16(0x0800), le16(0), le16(stamp.time), le16(stamp.day),
                                  le32(crc), le32(length), le32(length), le16(nameLength), le16(0), le16(0), le16(0), le16(0),
                                  le32(0), le32(UInt32(offset))] {
                central.append(contentsOf: part)
            }
            central.append(name)
            offset += UInt64(local.count) + size
        }
        guard offset + UInt64(central.count) < 0xFFFF_FFFF else { throw ZipError.tooLarge }
        try out.write(contentsOf: central)
        var end = Data()
        let count = UInt16(entries.count)
        for part: [UInt8] in [le32(0x0605_4B50), le16(0), le16(0), le16(count), le16(count),
                              le32(UInt32(central.count)), le32(UInt32(offset)), le16(0)] {
            end.append(contentsOf: part)
        }
        try out.write(contentsOf: end)
        progress?(total * 2, total * 2)
    }

    /// Reads a stored archive: path → bytes (CRC checked).
    public static func read(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
        var end = bytes.count - 22
        while end >= 0 && u32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= 0 else { throw ZipError.notAZip }
        var at = u32(end + 16)
        var out: [String: Data] = [:]
        for _ in 0..<u16(end + 10) {
            let size = u32(at + 20), nameLength = u16(at + 28), extra = u16(at + 30), comment = u16(at + 32)
            let local = u32(at + 42), crc = UInt32(u32(at + 16))
            let name = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            let body = Data(bytes[start..<(start + size)])
            guard crc32(body) == crc else { throw ZipError.crcMismatch(name) }
            out[name] = body
            at += 46 + nameLength + extra + comment
        }
        return out
    }
}
