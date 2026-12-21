import Foundation
import XCTest
@testable import SocialHubKit

final class PostAudioTests: XCTestCase {
    func testCanonicalAudioAndDraftRestore() throws {
        let store = PostDraftStore.temporary()
        defer { store.clear() }
        let bytes = [Float(0), 0.5, -0.5].withUnsafeBufferPointer(PostAudioPCM.encode)
        XCTAssertEqual(bytes.count, 50)
        XCTAssertEqual(Array(bytes.prefix(12)), [82, 73, 70, 70, 42, 0, 0, 0, 87, 65, 86, 69])
        XCTAssertEqual(Array(bytes.suffix(6)), [0, 0, 0, 64, 0, 192])

        var clip = PreparedPostMedia(kind: .audio, fileExtension: "wav", width: 0, height: 0,
                                     duration: 3.0 / 16_000, fileBytes: bytes.count)
        clip.audioTranscript = PostAudioTranscript(text: "Garden", lang: "en", words: [
            SpokenWord(text: "Garden", start: 0, end: 0.1),
        ])
        try store.files.write(bytes, clip, .full)
        try store.save(StoredPostDraft(text: "", audience: "met", media: [clip], includeAudio: false))
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.media, [clip])
        XCTAssertEqual(restored.includeAudio, false)
        XCTAssertEqual(try store.files.data(restored.media[0], .full), bytes)
    }

    func testDraftKeepsPostTextAfterRemovingAudio() throws {
        let store = PostDraftStore.temporary()
        defer { store.clear() }
        let text = "Notes from the garden.\n\nThe seedlings are ready."
        var clip = PreparedPostMedia(kind: .audio, fileExtension: "wav", width: 0, height: 0, duration: 1)
        clip.audioTranscript = PostAudioTranscript(text: "")
        let bytes = [Float(0), 0.5, -0.5].withUnsafeBufferPointer(PostAudioPCM.encode)
        try store.files.write(bytes, clip, .full)
        try store.save(StoredPostDraft(text: text, audience: "met", media: [clip]))

        store.remove([clip.id])
        try store.save(StoredPostDraft(text: text, audience: "met", media: []))
        let restored = try XCTUnwrap(store.load())
        XCTAssertEqual(restored.text, text)
        XCTAssertTrue(restored.media.isEmpty)
        XCTAssertNil(restored.includeAudio)
    }

    func testCoreDescriptorKeepsAudioOutsideTheVisualMedia() throws {
        let clip: JSONValue = ["index": 1, "mime": "audio/wav", "size": 200_044, "duration": .number(6.25),
                               "transcript": ["text": "Good morning", "lang": "en",
                                              "words": [["word": "Good", "start": 0, "end": .number(0.35)]]]]
        let body: JSONValue = ["media": [["index": 0, "mime": "video/mp4"], clip]]
        let items = LivePosts.media(body)
        XCTAssertEqual(items.count, 2)
        XCTAssertTrue(items[0].isVideo)
        let audio = try XCTUnwrap(items[1].audioClip)
        XCTAssertEqual(audio.index, 1)
        XCTAssertEqual(audio.duration, 6.25)
        XCTAssertEqual(audio.transcript.words?.first?.text, "Good")
    }
}
