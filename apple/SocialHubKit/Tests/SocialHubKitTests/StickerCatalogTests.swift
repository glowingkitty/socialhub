// Stickers in live chats (Marco, 29 Nov 2026: they were broken): a received sticker id becomes the
// app's own sticker in the bubble; unknown ids stay text. Web: frontend/tests/real/chat-stickers.spec.ts
import XCTest
@testable import SocialHubKit

final class StickerCatalogTests: XCTestCase {
    override func tearDown() { StickerCatalog.packs = [] }

    func testReceivedStickerIdRendersAsSticker() {
        let hi = MessageSticker(id: "hello/hi", pack: "hello", src: "/stickers/hello/hi.svg", alt: "Hi!")
        StickerCatalog.packs = [StickerPack(id: "hello", title: "Hello & thanks", stickers: [hi])]
        var live = LiveMessage(id: "m1", authorId: "acct:p2", sender: "mika", text: "Sticker: Hi!", createdAt: "2026-11-29T10:00:00Z")
        live.stickerId = "hello/hi"
        XCTAssertEqual(live.asMessage().sticker, hi)
        live.stickerId = "hello/unknown"
        XCTAssertNil(live.asMessage().sticker)
        XCTAssertEqual(live.asMessage().text, "Sticker: Hi!")
    }
}
