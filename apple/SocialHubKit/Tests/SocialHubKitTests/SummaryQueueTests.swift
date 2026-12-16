import SocialHubKit
import XCTest

@MainActor
final class SummaryQueueTests: XCTestCase {
    /// Jobs that stay running until the test finishes them.
    @MainActor private final class Gate {
        var started: [String] = []
        var active = 0
        var most = 0
        private var finished = Set<String>()

        func work(_ key: String) -> SummaryQueue.Work {
            { [self] in
                started.append(key)
                active += 1
                most = max(most, active)
                while !finished.contains(key), !Task.isCancelled { await Task.yield() }
                finished.remove(key)
                active -= 1
            }
        }

        func finish(_ key: String) { finished.insert(key) }
    }

    private func item(_ key: String, chat: String = "a", at: TimeInterval = 0, manual: Bool = false) -> SummaryQueue.Item {
        SummaryQueue.Item(key: key, chat: chat, sentAt: Date(timeIntervalSince1970: at), manual: manual)
    }

    private func settle() async { for _ in 0..<50 { await Task.yield() } }

    func testOneAtATimeOpenChatNewestFirstAndAChatSwitchReorders() async {
        let queue = SummaryQueue(), gate = Gate()
        queue.openChat = "a"
        for (key, chat, at) in [("old", "a", 1.0), ("b-old", "b", 2), ("new", "a", 9), ("b-new", "b", 100), ("mid", "a", 5)] {
            queue.submit(item(key, chat: chat, at: at), id: key, work: gate.work(key))
        }
        await settle()
        XCTAssertEqual(gate.started, ["new"])
        gate.finish("new")
        await settle()
        XCTAssertEqual(gate.started, ["new", "mid"])
        queue.openChat = "b"
        for key in ["mid", "b-new", "b-old", "old"] {
            gate.finish(key)
            await settle()
        }
        XCTAssertEqual(gate.started, ["new", "mid", "b-new", "b-old", "old"])
        XCTAssertEqual(gate.most, 1)
    }

    func testACancelSticksUntilStartedByHand() async {
        var saved: [String] = []
        let queue = SummaryQueue(remember: { saved = $0 }), gate = Gate()
        queue.submit(item("m"), id: "id-m", work: gate.work("m"))
        await settle()
        queue.cancel("m", id: "id-m")
        await settle()
        XCTAssertFalse(queue.submit(item("m"), id: "id-m", work: gate.work("m")))
        XCTAssertEqual(saved, ["id-m"])
        let relaunched = SummaryQueue(cancelled: saved)
        XCTAssertFalse(relaunched.submit(item("m"), id: "id-m", work: gate.work("m")))
        XCTAssertTrue(queue.submit(item("m", manual: true), id: "id-m", work: gate.work("m")))
        await settle()
        XCTAssertEqual(gate.started, ["m", "m"])
        XCTAssertEqual(saved, [])
        gate.finish("m")
    }

    func testAManualRequestGoesFirstAndTheStoppedJobRunsAgain() async {
        let queue = SummaryQueue(), gate = Gate()
        queue.submit(item("auto"), id: "auto", work: gate.work("auto"))
        await settle()
        queue.submit(item("asked", manual: true), id: "asked", work: gate.work("asked"))
        await settle()
        XCTAssertEqual(gate.started, ["auto", "asked"])
        gate.finish("asked")
        await settle()
        XCTAssertEqual(gate.started, ["auto", "asked", "auto"])
        XCTAssertEqual(gate.most, 1)
        gate.finish("auto")
    }

    func testBackgroundPausesAndResumes() async {
        let queue = SummaryQueue(), gate = Gate()
        queue.submit(item("auto"), id: "auto", work: gate.work("auto"))
        await settle()
        XCTAssertNil(queue.pause())
        await settle()
        XCTAssertEqual(gate.active, 0)
        queue.resume()
        await settle()
        XCTAssertEqual(gate.started, ["auto", "auto"])
        gate.finish("auto")
    }

    /// A message's model input holds that message only; the app also opens a new llama context for
    /// every generation (LocalSummaryEngine), so nothing carries over from the message before.
    func testEachMessageIsGivenOnlyItsOwnText() throws {
        var inputs: [String] = []
        for word in ["harbour", "library"] {
            let text = String(repeating: "We meet at the \(word) on Friday evening. ", count: 12)
            _ = try? VoiceSummary.compose(text, kind: .voice, generate: { input, instructions, _ in
                inputs.append(instructions + input)
                return "We meet at the \(word) on Friday."
            }, grounded: { _ in true }, progress: { _ in })
        }
        XCTAssertEqual(inputs.count, 2)
        XCTAssertFalse(inputs.last?.contains("harbour") ?? true)
    }
}
