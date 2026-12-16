import SocialHubKit
import XCTest

final class LocalSummariesTests: XCTestCase {
    func testTheEngineFollowsTheTierThenTheMemory() {
        XCTAssertEqual(LocalSummaries.engine(coreAdvanced: true, memory: 0, gpu: false), .apple)
        XCTAssertEqual(LocalSummaries.engine(coreAdvanced: false, memory: 7_900_000_000, gpu: true), .gemma)
        XCTAssertEqual(LocalSummaries.engine(coreAdvanced: false, memory: 5_900_000_000, gpu: true), .none, "iPhone 13 Pro")
        XCTAssertEqual(LocalSummaries.engine(coreAdvanced: false, memory: 16_000_000_000, gpu: false), .none)
    }

    func testOnlyApplesModelIsOnByItself() {
        XCTAssertTrue(LocalSummaries.isOn(nil, engine: .apple))
        XCTAssertFalse(LocalSummaries.isOn(nil, engine: .gemma))
        XCTAssertTrue(LocalSummaries.isOn(true, engine: .gemma))
        XCTAssertFalse(LocalSummaries.isOn(false, engine: .apple))
        XCTAssertFalse(LocalSummaries.isOn(true, engine: .none))
    }

    func testTheCardIsOfferedOnceForALongReceivedMessage() {
        let long = String(repeating: "We meet at the harbour on Friday evening. ", count: 12)
        func offers(_ engine: LocalSummaries.Engine = .gemma, _ choice: Bool? = nil, installed: Bool = false,
                    received: Bool = true, text: String? = nil) -> Bool {
            LocalSummaries.offers(engine: engine, choice: choice, installed: installed, received: received, text: text ?? long)
        }
        XCTAssertTrue(offers())
        XCTAssertFalse(offers(.gemma, false), "Not now hides it for good")
        XCTAssertFalse(offers(installed: true))
        XCTAssertFalse(offers(received: false))
        XCTAssertFalse(offers(text: "See you."))
        XCTAssertFalse(offers(.apple))
        XCTAssertFalse(offers(.none))
    }
}
