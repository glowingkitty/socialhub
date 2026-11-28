// Bars come back after 2.5 s without scroll movement; each movement restarts the countdown.
// The sleep is injected, so the test controls when each countdown ends.
//
// Web counterparts: frontend/src/lib/scroll-idle.ts, frontend/tests/flows/bars-idle.spec.ts
import XCTest
@testable import SocialHubKit

/// A sleep that suspends until the test releases it (in order of arming).
final class ManualSleep: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Error>] = []
    private(set) var requested: [Duration] = []

    var count: Int { lock.withLock { waiting.count } }

    func sleep(_ duration: Duration) async throws {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                requested.append(duration)
                waiting.append(continuation)
            }
        }
    }

    /// Ends the oldest pending countdown.
    func fire() {
        let next: CheckedContinuation<Void, Error>? = lock.withLock { waiting.isEmpty ? nil : waiting.removeFirst() }
        next?.resume()
    }
}

@MainActor
final class ScrollIdleTests: XCTestCase {
    // Escaping: Xcode 26.6 rejects a non-escaping closure in this MainActor async helper.
    func settle(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            await Task.yield()
        }
    }

    func testTheIdleDelayIsTwoAndAHalfSecondsAndConfigurableForTests() {
        XCTAssertEqual(ScrollIdleTimer.chromeIdle, .milliseconds(2500))
        XCTAssertEqual(ScrollIdleTimer.delay(arguments: []), .milliseconds(2500))
        XCTAssertNil(ScrollIdleTimer.delay(arguments: ["-SHUITest"]), "UI tests keep hidden bars unless they ask")
        XCTAssertEqual(ScrollIdleTimer.delay(arguments: ["-SHUITest", "-SHChromeIdleMs", "2500"]), .milliseconds(2500))
        XCTAssertEqual(ScrollIdleTimer.delay(arguments: ["-SHChromeIdleMs", "300"]), .milliseconds(300))
    }

    func testIdleRunsOnceAfterTheDelay() async {
        let clock = ManualSleep()
        let timer = ScrollIdleTimer(delay: .milliseconds(2500), sleep: { try await clock.sleep($0) })
        var restored = 0
        timer.arm { restored += 1 }
        XCTAssertTrue(timer.isArmed)
        await settle { clock.count == 1 }
        XCTAssertEqual(clock.requested, [.milliseconds(2500)])
        XCTAssertEqual(restored, 0, "still hidden before the delay ends")
        clock.fire()
        await settle { restored == 1 }
        XCTAssertEqual(restored, 1)
        XCTAssertFalse(timer.isArmed)
    }

    func testMovementRestartsTheCountdown() async {
        let clock = ManualSleep()
        let timer = ScrollIdleTimer(delay: .milliseconds(2500), sleep: { try await clock.sleep($0) })
        var restored = 0
        timer.arm { restored += 1 }
        await settle { clock.count == 1 }
        timer.touch()
        await settle { clock.count == 2 }
        clock.fire() // the first, stale countdown ends: nothing happens
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(restored, 0)
        XCTAssertTrue(timer.isArmed)
        clock.fire()
        await settle { restored == 1 }
        XCTAssertEqual(restored, 1)
    }

    func testCancelAndDisabledTimersNeverRestore() async {
        let clock = ManualSleep()
        let timer = ScrollIdleTimer(delay: .milliseconds(2500), sleep: { try await clock.sleep($0) })
        var restored = 0
        timer.arm { restored += 1 }
        await settle { clock.count == 1 }
        timer.cancel()
        clock.fire()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(restored, 0)
        timer.touch()
        XCTAssertFalse(timer.isArmed, "touch only restarts a running countdown")

        let off = ScrollIdleTimer(delay: nil, sleep: { try await clock.sleep($0) })
        off.arm { restored += 1 }
        XCTAssertFalse(off.isArmed)
    }
}
