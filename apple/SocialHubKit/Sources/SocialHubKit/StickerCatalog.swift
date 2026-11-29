// The app's sticker packs, looked up by id (docs/specs/chat-media.md "Stickers"). A sticker
// travels inside the encrypted message as its id and description only; each device draws the
// artwork from its own packs. DemoFixtures.decode installs the exported packs.
//
// Web counterpart: frontend/src/lib/stickers.ts (STICKER_PACKS), backend/real.ts (stickerById);
// tests: frontend/tests/flows/chat-stickers.spec.ts, frontend/tests/real/chat-stickers.spec.ts
import Foundation

public enum StickerCatalog {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var packs: [StickerPack] = []
    }
    private static let box = Box()

    public static var packs: [StickerPack] {
        get { box.lock.withLock { box.packs } }
        set { box.lock.withLock { box.packs = newValue } }
    }

    /// A known sticker by its id ("hello/hi"); unknown ids show as their text.
    public static func sticker(_ id: String) -> MessageSticker? {
        packs.lazy.flatMap(\.stickers).first { $0.id == id }
    }
}
