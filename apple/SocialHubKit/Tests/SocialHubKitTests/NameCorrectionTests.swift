import SocialHubKit
import XCTest

final class NameCorrectionTests: XCTestCase {
    let heard = "Ich denke, um 17 Uhr bin ich auch im X-Line."

    func testOnlyAListedNameMayReplaceWords() {
        let fixed = "Ich denke, um 17 Uhr bin ich auch im xHain."
        XCTAssertEqual(NameCorrection.accept(original: heard, corrected: fixed, names: ["xHain"]), fixed)
        XCTAssertNil(NameCorrection.accept(original: heard, corrected: fixed, names: ["c-base"]))
        XCTAssertNil(NameCorrection.accept(original: heard, corrected: "Ich denke, um 18 Uhr bin ich auch im xHain.", names: ["xHain"]))
        XCTAssertNil(NameCorrection.accept(original: heard, corrected: "Um 17 Uhr bin ich auch im xHain.", names: ["xHain"]))
        XCTAssertNil(NameCorrection.accept(original: heard, corrected: heard, names: ["xHain"]))
    }

    func testTheModelIsOnlyAskedWhenSomethingSoundsClose() {
        XCTAssertTrue(NameCorrection.mightApply(heard, names: ["xHain"]))
        XCTAssertFalse(NameCorrection.mightApply(heard, names: ["Museumsinsel"]))
        XCTAssertFalse(NameCorrection.mightApply("Bis gleich im xHain.", names: ["xHain"]))
    }

    func testChangedWordsAreMarked() {
        let fixed = "Bis gleich im xHain."
        XCTAssertEqual(NameCorrection.changed(original: "Bis gleich im X-Line.", corrected: fixed).map { String(fixed[$0]) }, ["xHain."])
    }
}
