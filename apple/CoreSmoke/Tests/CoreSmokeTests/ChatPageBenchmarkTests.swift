// i18n-ignore-file: hosted native encrypted-journal benchmark, synthetic data and metric names.
#if os(macOS)
import Darwin
import Foundation
@testable import SocialHubKit
import XCTest

private final class MeasuredJournal: JournalStore, @unchecked Sendable {
    let store: FileJournalStore
    private let lock = NSLock()
    private var loads = 0
    private var headers = 0
    private var slots = 0
    init(_ directory: URL) { store = FileJournalStore(directory: directory) }
    var reads: (full: Int, header: Int, slots: Int) { lock.withLock { (loads, headers, slots) } }
    func load() throws -> JSONValue? {
        lock.withLock { loads += 1 }
        return try store.load()
    }
    func loadChatHeader() throws -> JSONValue? {
        lock.withLock { headers += 1 }
        return try store.loadChatHeader()
    }
    func loadChatPage(slot: Int) throws -> JSONValue? {
        lock.withLock { slots += 1 }
        return try store.loadChatPage(slot: slot)
    }
    func save(_ value: JSONValue) throws { try store.save(value) }
    func clear() throws { try store.clear() }
}

final class ChatPageBenchmarkTests: XCTestCase {
    private func footprint() throws -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw CoreError("benchmark_task_info") }
        return info.phys_footprint
    }

    private func runPage(indexed: Bool) async throws {
        guard let path = ProcessInfo.processInfo.environment["SOCIALHUB_CHAT_BENCH_JOURNAL"] else {
            throw XCTSkip("Set SOCIALHUB_CHAT_BENCH_JOURNAL to a sealed long_chat_journal fixture")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = MeasuredJournal(dir)
        let (api, account, chat, master) = try autoreleasepool {
            let fixture = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            try journal.save(fixture["record"])
            return (try XCTUnwrap(fixture["record"]["api_url"].string), try XCTUnwrap(fixture["account"].string),
                    try XCTUnwrap(fixture["chat"].string), try XCTUnwrap(fixture["master"].string))
        }
        let writer = try FFICore(apiURL: api)
        let client = CoreClient(apiURL: api, bridge: writer, journal: journal,
                                masterStore: MemoryMasterKeyStore(master: master),
                                makeLocalReader: { try FFICore(apiURL: api) })
        let status = try await client.restoreIfPossible()
        XCTAssertNotNil(status)
        let initialReads = journal.reads
        let initialFootprint = try footprint()
        let start = DispatchTime.now().uptimeNanoseconds
        let rows: [JSONValue]
        if indexed {
            rows = try await client.cachedChatMessages(chat, account: account)
        } else {
            rows = try await writer.call("chat_messages", ["id": .string(chat), "local": true], bytes: nil).array ?? []
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        let finalFootprint = try footprint()
        let reads = journal.reads
        print("SH_NATIVE_ENCRYPTED_CHAT indexed=\(indexed) rows=\(rows.count) elapsed_ms=\(elapsed) footprint_before=\(initialFootprint) footprint_after=\(finalFootprint) ciphertext_slots=\(reads.slots)")
        XCTAssertEqual(rows.last?["id"].string, "long-9999")
        XCTAssertEqual(rows.count, indexed ? 40 : 10_000)
        if indexed {
            XCTAssertEqual(reads.full, initialReads.full)
            XCTAssertEqual(reads.header - initialReads.header, 1)
            XCTAssertTrue((1...3).contains(reads.slots - initialReads.slots))
            XCTAssertLessThan(elapsed, 200)
        }
    }

    // Hosted CI launches each case in a fresh process for independent footprint readings.
    func testIndexedPage() async throws { try await runPage(indexed: true) }
    func testFullProjection() async throws { try await runPage(indexed: false) }
}
#endif
