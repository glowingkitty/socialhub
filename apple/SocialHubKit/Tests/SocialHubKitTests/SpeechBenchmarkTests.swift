import XCTest
@testable import SocialHubKit

final class SpeechBenchmarkTests: XCTestCase {
    func testWordErrorRate() {
        XCTAssertEqual(SpeechBenchmark.wordErrorRate(reference: "Hello, world!", hypothesis: "hello world"), 0)
        XCTAssertEqual(SpeechBenchmark.wordErrorRate(reference: "a b c d", hypothesis: "a x c"), 0.5, accuracy: 1e-9)
        XCTAssertEqual(SpeechBenchmark.wordErrorRate(reference: "a b", hypothesis: ""), 1)
        XCTAssertEqual(SpeechBenchmark.wordErrorRate(reference: "", hypothesis: "a"), 1)
        XCTAssertEqual(SpeechBenchmark.wordErrorRate(reference: "Süße Grüße", hypothesis: "süße grüße."), 0)
    }

    func testCorpusHasEightPerLanguage() {
        XCTAssertEqual(SpeechBenchmark.corpus.filter { $0.language == "en" }.count, 8)
        XCTAssertEqual(SpeechBenchmark.corpus.filter { $0.language == "de" }.count, 8)
        XCTAssertEqual(Set(SpeechBenchmark.corpus.map(\.id)).count, 16)
    }

    func testVerdictUsesTolerance() {
        let rows = [
            SpeechBenchmark.Measurement(engine: "apple", sample: "en-1", language: "en", wer: 0.05, realTimeFactor: 0.1),
            SpeechBenchmark.Measurement(engine: "voz", sample: "en-1", language: "en", wer: 0.05, realTimeFactor: 0.05),
            SpeechBenchmark.Measurement(engine: "apple", sample: "de-1", language: "de", wer: 0.20, realTimeFactor: 0.1),
            SpeechBenchmark.Measurement(engine: "voz", sample: "de-1", language: "de", wer: 0.10, realTimeFactor: 0.05),
        ]
        XCTAssertEqual(SpeechBenchmark.verifiedLanguages(SpeechBenchmark.summarize(rows)), ["en"])
    }

    func testPolicy() {
        let verified: Set<String> = ["en"]
        XCTAssertFalse(AppleSpeechPolicy.shouldUseApple(preferredLanguages: ["en-GB"], osSupported: true, localeInstalled: true))
        XCTAssertTrue(AppleSpeechPolicy.shouldUseApple(preferredLanguages: ["en-GB"], osSupported: true, localeInstalled: true,
                                                       verifiedLanguages: verified))
        XCTAssertFalse(AppleSpeechPolicy.shouldUseApple(preferredLanguages: ["de-DE"], osSupported: true, localeInstalled: true,
                                                        verifiedLanguages: verified))
        XCTAssertFalse(AppleSpeechPolicy.shouldUseApple(preferredLanguages: ["en"], osSupported: false, localeInstalled: true,
                                                        verifiedLanguages: verified))
        XCTAssertFalse(AppleSpeechPolicy.shouldUseApple(preferredLanguages: ["en"], osSupported: true, localeInstalled: false,
                                                        verifiedLanguages: verified))
        XCTAssertTrue(AppleSpeechPolicy.shouldUseApple(preferredLanguages: ["de"], osSupported: true, localeInstalled: true, forced: true))
        XCTAssertFalse(AppleSpeechPolicy.needsVozDownload(useApple: true))
    }
}
