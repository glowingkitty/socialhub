// UI tests and previews only (`-SHUITest -SHStickerFixture`, fixture mode): one own pack
// "Test pack" (shared Telegram link) with a generated square sticker, and a received own-pack // i18n-ignore: UI-test fixture content
// sticker from Christopher with "Add this pack". The artwork is drawn by this code (no media).
//
// Web counterparts: frontend/tests/flows/stickers-chat.spec.ts (fixtures made in the test)
import CoreGraphics
import Foundation
import SocialHubKit

extension AppModel {
    static var stickerFixtureRequested: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHUITest") && arguments.contains("-SHStickerFixture") && !DataMode.live
    }

    /// Seeds the fixture pack and the received sticker message.
    func seedStickerFixture() async {
        let store = stickerLibrary.store
        guard store.canEdit, let image = Self.fixtureArtwork(), let part = try? StickerImaging.square(image) else { return }
        do {
            let pack = try await store.createPack("Test pack", source: .telegram(name: "TestPack", title: "Test pack", // i18n-ignore: UI-test fixture content
                                                                                  link: "https://t.me/addstickers/TestPack", stickerType: "regular"))
            try await store.updatePack(pack.id, title: nil, order: nil, share: true)
            let sticker = try await store.addSticker(pack.id, PreparedSticker(main: part, format: .png), emoji: "🟣")
            await stickerLibrary.refresh()
            guard let index = state.conversations.firstIndex(where: { $0.id == "christopher" }),
                  let author = state.conversations[index].personIds.first else { return }
            let received = MessageSticker(id: "own/\(sticker.id)", pack: "own", src: "", alt: "🟣 from Test pack",
                                          own: OwnMessageSticker(format: .png, emoji: "🟣",
                                                                 pack: .init(title: "Test pack", link: "https://t.me/addstickers/TestPack"), // i18n-ignore: UI-test fixture content
                                                                 libraryId: sticker.id))
            var message = ChatMessages.make(text: ChatMessages.stickerText(received), sticker: received, id: "sticker-fixture-received")
            message.authorId = author
            state.conversations[index].messages.append(message)
        } catch {
            return
        }
    }

    /// A purple rounded square with a white dot, drawn here.
    private static func fixtureArtwork() -> CGImage? {
        guard let context = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 0.45, green: 0.3, blue: 0.85, alpha: 1))
        context.addPath(CGPath(roundedRect: CGRect(x: 8, y: 8, width: 80, height: 80), cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fillEllipse(in: CGRect(x: 36, y: 36, width: 24, height: 24))
        return context.makeImage()
    }
}
