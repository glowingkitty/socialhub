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

    /// A pack's name as shown: built-in packs in the UI language (web `stickerPackTitle`), others as written.
    public static func title(_ pack: StickerPack) -> String {
        switch pack.id {
        case "hello": L10n.Stickers.packHello
        case "garden": L10n.Stickers.packGarden
        case "makers": L10n.Stickers.packMakers
        default: pack.title
        }
    }

    /// A sticker's description as shown: built-in stickers in the UI language (web
    /// `stickerAltText`), others as sent. The English description travels with the message.
    public static func alt(id: String, alt: String) -> String {
        switch id {
        case "hello/hi": L10n.Stickers.altHelloHi
        case "hello/wave": L10n.Stickers.altHelloWave
        case "hello/thanks": L10n.Stickers.altHelloThanks
        case "hello/coffee": L10n.Stickers.altHelloCoffee
        case "hello/yay": L10n.Stickers.altHelloYay
        case "hello/see-you": L10n.Stickers.altHelloSeeYou
        case "garden/sprout": L10n.Stickers.altGardenSprout
        case "garden/sun": L10n.Stickers.altGardenSun
        case "garden/flower": L10n.Stickers.altGardenFlower
        case "garden/bee": L10n.Stickers.altGardenBee
        case "garden/snail": L10n.Stickers.altGardenSnail
        case "garden/can": L10n.Stickers.altGardenCan
        case "makers/bulb": L10n.Stickers.altMakersBulb
        case "makers/gear": L10n.Stickers.altMakersGear
        case "makers/robot": L10n.Stickers.altMakersRobot
        case "makers/rocket": L10n.Stickers.altMakersRocket
        case "makers/solder": L10n.Stickers.altMakersSolder
        case "makers/heart-bolt": L10n.Stickers.altMakersHeartBolt
        default: alt
        }
    }
    public static func alt(_ sticker: MessageSticker) -> String { alt(id: sticker.id, alt: sticker.alt) }
}
