// Chat photos and videos (docs/specs/chat-media.md): layout, summaries, names, the demo's storage
// and the live mirror keeping the sender's pending bubble. Web counterparts:
// frontend/src/lib/chat-media.ts, frontend/tests/flows/chat-media.spec.ts
import XCTest
@testable import SocialHubKit

@MainActor
final class ChatMediaLogicTests: XCTestCase {
    private func item(_ kind: ChatMedia.Kind, _ w: Int, _ h: Int) -> ChatMedia { ChatMedia(kind: kind, width: w, height: h) }

    func testLayoutKeepsShapesFromTheStart() {
        XCTAssertEqual(ChatMediaLogic.ratio([item(.image, 1600, 1200)]), 4.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(ChatMediaLogic.ratio([item(.image, 600, 3000)]), 0.5, "very tall pictures are clamped")
        XCTAssertEqual(ChatMediaLogic.ratio([item(.image, 1, 1), item(.video, 2, 1)]), 1, "several: squares")
        let six = Array(repeating: item(.image, 4, 3), count: 6)
        XCTAssertEqual(ChatMediaLogic.more(six, at: 3), 2)
        XCTAssertEqual(ChatMediaLogic.more(six, at: 2), 0)
    }

    func testSummariesLabelsAndClock() {
        XCTAssertEqual(ChatMediaLogic.summary([item(.image, 1, 1)]), "Photo")
        XCTAssertEqual(ChatMediaLogic.summary([item(.video, 1, 1)]), "Video")
        XCTAssertEqual(ChatMediaLogic.summary(Array(repeating: item(.image, 1, 1), count: 6)), "6 photos")
        XCTAssertEqual(ChatMediaLogic.summary([item(.image, 1, 1), item(.video, 1, 1)]), "A photo and a video")
        XCTAssertEqual(ChatMediaLogic.summary([item(.image, 1, 1), item(.image, 1, 1), item(.video, 1, 1)]), "2 photos and a video")
        var video = item(.video, 1920, 1080)
        video.duration = 42.4
        XCTAssertEqual(ChatMediaLogic.label(video, index: 2, count: 3), "Open video (0:42) 3 of 3")
        XCTAssertEqual(ChatMediaLogic.label(item(.image, 1, 1), index: 0, count: 3), "Open photo 1 of 3")
        XCTAssertEqual(ChatMediaLogic.clock(75), "1:15")
    }

    func testFileNames() {
        var message = Message(id: "m", authorId: "lena", text: "", time: "14:05", sentAt: Date(timeIntervalSince1970: 1_796_000_000),
                              media: [item(.image, 1, 1), ChatMedia(kind: .video, width: 1, height: 1, filename: "clip.mp4")])
        XCTAssertEqual(ChatMediaLogic.filename(message, index: 1), "clip.mp4")
        XCTAssertEqual(ChatMediaLogic.filename(message, index: 0, timeZone: TimeZone(identifier: "UTC")!), "SocialHub photo 2026-11-29 01-33.jpg")
        message.media?[0].mime = "image/webp"
        XCTAssertTrue(ChatMediaLogic.filename(message, index: 0).hasSuffix(".webp"))
        XCTAssertEqual(ChatMediaLogic.sendName("Holiday / pic.HEIC", kind: .image, fileExtension: "jpg"), "Holiday  pic.jpg")
        XCTAssertEqual(ChatMediaLogic.sendName(nil, kind: .video, fileExtension: "mp4"), "video.mp4")
    }

    func testDemoKeepsTheSizesOnThisDevice() throws {
        let files = PostDraftStore.temporary().files
        let prepared = try PostComposerTests.prepared(files, kind: .video)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chat-media-\(UUID().uuidString)")
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let message = try XCTUnwrap(state.sendDemoMedia([(prepared, "data:image/jpeg;base64,AA==", "clip.mp4")], files: files,
                                                        caption: "Look", to: "christopher", folder: folder))
        let stored = try XCTUnwrap(message.media?.first)
        XCTAssertEqual(stored.kind, .video)
        XCTAssertEqual(stored.duration, 12)
        for part in [ChatMediaLogic.Part.thumb, .feed, .full, .poster] {
            let url = try XCTUnwrap(ChatMediaLogic.localURL(stored, part, storedIn: folder))
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(part)")
        }
        XCTAssertEqual(state.conversations.first { $0.id == "christopher" }?.messages.last?.text, "Look")
        XCTAssertEqual(ChatMediaLogic.list(state.conversations.first { $0.id == "christopher" }!).count, 1)
    }

    func testTheLiveMirrorKeepsTheSendersPendingBubble() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.conversations = [Conversation(id: "c1", personIds: ["acct:p2"], title: "Mika", unread: 0, messages: [
            Message(id: "sending-1", authorId: "me", text: "", time: "10:00", media: [ChatMedia(kind: .image, width: 4, height: 3)],
                    upload: MessageUpload(phase: .uploading, done: 1, total: 3)),
        ])]
        let chat = LiveChat(id: "c1", personIds: ["acct:p2"], title: "Mika", messages: [
            LiveMessage(id: "m1", authorId: "acct:p2", sender: "mika", text: "Hi", createdAt: "2026-11-29T10:00:00Z"),
        ])
        LiveMirror.apply(people: [], chats: [chat], openChatId: "c1", to: &state)
        XCTAssertEqual(state.conversations[0].messages.map(\.id), ["m1", "sending-1"])
    }
}
