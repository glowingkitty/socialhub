import Foundation
import XCTest
@testable import SocialHubKit

final class NotificationResponseCompletionTests: XCTestCase {
    /// iOS delivers a quick action (👍, Reply) to a background launch on any thread. The work
    /// must finish first and the system handler must run on the main thread, or UIKit aborts.
    func testBackgroundActionCompletesOnTheMainThreadAfterTheWork() {
        for _ in 0..<20 {
            let done = expectation(description: "completion")
            let order = Recorder()
            DispatchQueue.global(qos: .background).async {
                NotificationResponseCompletion.run({
                    await Task.yield()
                    order.add("work")
                }, completion: {
                    XCTAssertTrue(Thread.isMainThread, "the system completion handler must run on the main thread")
                    order.add("completion")
                    done.fulfill()
                })
            }
            wait(for: [done], timeout: 5)
            XCTAssertEqual(order.items, ["work", "completion"])
        }
    }

    /// A slow send (offline, locked device waiting on the network) still completes exactly once.
    func testCompletionRunsOnceEvenWhenTheWorkSuspends() {
        let done = expectation(description: "completion")
        done.expectedFulfillmentCount = 1
        done.assertForOverFulfill = true
        NotificationResponseCompletion.run({
            try? await Task.sleep(nanoseconds: 50_000_000)
        }, completion: { done.fulfill() })
        wait(for: [done], timeout: 5)
    }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    func add(_ item: String) { lock.lock(); list.append(item); lock.unlock() }
    var items: [String] { lock.lock(); defer { lock.unlock() }; return list }
}
