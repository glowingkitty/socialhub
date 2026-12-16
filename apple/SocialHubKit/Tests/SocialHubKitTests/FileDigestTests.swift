#if canImport(CryptoKit) && canImport(Darwin)
import Darwin
import XCTest
@testable import SocialHubKit

final class FileDigestTests: XCTestCase {
    private func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? UInt64(info.phys_footprint) : 0
    }

    private func file(bytes: UInt64) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("digest-\(UUID().uuidString)")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: bytes)
        try handle.close()
        return url
    }

    func testKnownDigest() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("digest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("abc".utf8).write(to: url)
        XCTAssertEqual(try FileDigest.sha256(url, chunk: 2),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    /// A model-sized file is hashed without its size showing up in memory.
    func testHashingALargeFileKeepsMemoryFlat() throws {
        let url = try file(bytes: 1 << 30)
        defer { try? FileManager.default.removeItem(at: url) }
        let before = footprint()
        _ = try FileDigest.sha256(url)
        // Signed: the footprint may also shrink.
        XCTAssertLessThan(Int64(footprint()) - Int64(before), 200_000_000)
    }
}
#endif
