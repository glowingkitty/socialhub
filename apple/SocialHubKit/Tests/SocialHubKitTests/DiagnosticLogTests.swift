import Foundation
@testable import SocialHubKit
import XCTest

final class DiagnosticLogTests: XCTestCase {
    func testRedactionOnlyAllowsFixedNumericMeasurements() {
        for value: JSONValue in [
            "message text", "private.png", "file contents", "data:image/png;base64,abc",
            "contact-id", "contact name", "private key", "Bearer token", "cookie=secret",
            ["headers": ["authorization": "token"]], true,
        ] {
            XCTAssertNil(DiagnosticLog.redact([1_000, 4, 3, 200, value]))
        }
        XCTAssertEqual(DiagnosticLog.redact([1_000, 4, 3, 200, 47]), [1_000, 4, 3, 200, 47])
    }

    func testLocalLogSurvivesReopeningAndExpiresAndCanBeDisabled() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "diagnostic-log-test-" + folder.lastPathComponent
        let file = folder.appendingPathComponent("diagnostics.json")
        defer {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let start = Date()
        let log = DiagnosticLog(file: file, preferencesSuite: suite)
        await log.record(.request, [3, 200, 47], now: start)
        try await log.flush(now: start)
        let reopened = DiagnosticLog(file: file, preferencesSuite: suite)
        let before = await reopened.snapshot(now: start)
        XCTAssertEqual(before.count, 1)
        let later = start.addingTimeInterval(31 * 60)
        let expired = await reopened.snapshot(now: later)
        XCTAssertTrue(expired.isEmpty)
        try await reopened.setRetention(.off, now: later)
        await reopened.record(.request, [3, 500, 48], now: later)
        let disabled = await reopened.snapshot(now: later)
        XCTAssertTrue(disabled.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testWipingDeviceClearsStoredAndPendingDiagnostics() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "diagnostic-wipe-test-" + folder.lastPathComponent
        let file = folder.appendingPathComponent("diagnostics.json")
        defer {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let log = DiagnosticLog(file: file, preferencesSuite: suite)
        try await log.setRetention(.sixty)
        await log.record(.request, [3, 200, 47])
        try await log.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        await log.record(.request, [3, 500, 48])

        try await log.reset()
        let retention = await log.retention()
        let afterWipe = await log.snapshot()
        XCTAssertEqual(retention, .thirty)
        XCTAssertTrue(afterWipe.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
