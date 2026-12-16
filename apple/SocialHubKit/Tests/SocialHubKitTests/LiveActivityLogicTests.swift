import XCTest
@testable import SocialHubKit

final class LiveActivityLogicTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testInterruptedDownloadResumes() {
        XCTAssertEqual(ModelDownloadRecovery.decide(pending: true, installed: false, running: false, completeFile: false), .restart)
        XCTAssertEqual(ModelDownloadRecovery.decide(pending: true, installed: false, running: true, completeFile: false), .attach)
        XCTAssertEqual(ModelDownloadRecovery.decide(pending: true, installed: false, running: false, completeFile: true), .verify)
    }

    func testNothingStartsUnasked() {
        XCTAssertEqual(ModelDownloadRecovery.decide(pending: false, installed: false, running: false, completeFile: false), .nothing)
        XCTAssertEqual(ModelDownloadRecovery.decide(pending: true, installed: true, running: false, completeFile: false), .nothing)
    }

    func testStatusStaysInRange() {
        XCTAssertEqual(ModelDownloadStatus(phase: .downloading, received: 150, total: 100).fraction, 1)
        XCTAssertEqual(ModelDownloadStatus(phase: .waiting, received: -1, total: 0).fraction, 0)
    }

    func testProgressUpdatesAreThrottledAndPhaseChangesAreNot() {
        var throttle = ActivityThrottle(interval: 2)
        func status(_ received: Int64, _ phase: ModelDownloadPhase = .downloading) -> ModelDownloadStatus {
            ModelDownloadStatus(phase: phase, received: received, total: 1_000)
        }
        XCTAssertTrue(throttle.shouldSend(status(0), at: start))
        XCTAssertFalse(throttle.shouldSend(status(100), at: start + 1))
        XCTAssertTrue(throttle.shouldSend(status(100), at: start + 2))
        XCTAssertFalse(throttle.shouldSend(status(105), at: start + 10))
        XCTAssertTrue(throttle.shouldSend(status(105, .waiting), at: start + 10.1))
        XCTAssertTrue(throttle.shouldSend(status(1_000, .verifying), at: start + 10.2))
    }

    func testRecordingUpdatesOnlyWhenPausedOrContinued() throws {
        let first = try XCTUnwrap(VoiceActivityState.next(after: nil, paused: false, elapsed: 0, now: start))
        XCTAssertNil(VoiceActivityState.next(after: first, paused: false, elapsed: 5, now: start + 5))
        let paused = try XCTUnwrap(VoiceActivityState.next(after: first, paused: true, elapsed: 5, now: start + 5))
        XCTAssertNil(VoiceActivityState.next(after: paused, paused: true, elapsed: 5.4, now: start + 6))
        let again = try XCTUnwrap(VoiceActivityState.next(after: paused, paused: false, elapsed: 5, now: start + 20))
        XCTAssertEqual(again.startedAt, start + 15)
    }
}
