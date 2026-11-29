import XCTest
@testable import SocialHubKit

/// The sticker library's Foundation-only logic (docs/specs/stickers.md; web sticker-library.ts,
/// sticker-convert.ts and the core's `telegram_pack_name`).
@MainActor
final class StickersTests: XCTestCase {
    func testTelegramLinks() throws {
        XCTAssertEqual(try Stickers.telegramPackName("t.me/addstickers/Hearts_2"), "Hearts_2")
        XCTAssertEqual(try Stickers.telegramPackName("https://telegram.me/addstickers/Cats"), "Cats")
        XCTAssertEqual(try Stickers.telegramPackName("tg://addstickers?set=Dogs"), "Dogs")
        XCTAssertEqual(try Stickers.telegramPackName("https://t.me/addemoji/Faces?x=1"), "Faces")
        XCTAssertEqual(try Stickers.telegramPackName("  JustAName "), "JustAName")
        for (link, code) in [("https://t.me/somechannel", "not_a_sticker_link"), ("t.me/+AbCdEf", "not_a_sticker_link"),
                             ("https://t.me/joinchat/xyz", "not_a_sticker_link"), ("https://example.org/addstickers/x", "invalid_sticker_link"),
                             ("1bad", "invalid_sticker_link"), ("", "invalid_sticker_link"), ("has space", "invalid_sticker_link")] {
            XCTAssertThrowsError(try Stickers.telegramPackName(link), link) { XCTAssertEqual(($0 as? StickerError)?.code, code, link) }
        }
    }

    func testSniff() {
        XCTAssertEqual(Stickers.sniff(Data("RIFF\0\0\0\0WEBPVP8 ".utf8)), .webp)
        XCTAssertEqual(Stickers.sniff(Data([0x89]) + Data("PNG\r\n\u{1a}\n....IHDR".utf8)), .png)
        XCTAssertEqual(Stickers.sniff(Data([0x89]) + Data("PNG\r\n\u{1a}\n....acTL".utf8)), .apng)
        XCTAssertEqual(Stickers.sniff(Data("GIF89a".utf8)), .gif)
        XCTAssertEqual(Stickers.sniff(Data([0x1f, 0x8b, 0x08])), .tgs)
        XCTAssertEqual(Stickers.sniff(Data([0x1a, 0x45, 0xdf, 0xa3, 0x01])), .webm)
        XCTAssertNil(Stickers.sniff(Data("<html>".utf8)))
        XCTAssertNil(Stickers.sniff(Data()))
        let frame: [UInt8] = [0x21, 0xf9, 0x04, 0, 0, 0]
        XCTAssertFalse(Stickers.animatedGif(Data("GIF89a".utf8) + Data(frame)))
        XCTAssertTrue(Stickers.animatedGif(Data("GIF89a".utf8) + Data(frame + frame)))
    }

    func testGzipPayloadAndLottieShape() {
        // gzip header with FNAME "a\0", 3 payload bytes, 8-byte trailer.
        let gz = Data([0x1f, 0x8b, 8, 0x08, 0, 0, 0, 0, 0, 3, 0x61, 0]) + Data([1, 2, 3]) + Data(repeating: 0, count: 8)
        XCTAssertEqual(Stickers.gzipDeflatePayload(gz), Data([1, 2, 3]))
        XCTAssertNil(Stickers.gzipDeflatePayload(Data("GIF89a".utf8)))
        XCTAssertTrue(Stickers.isLottie(Data(#"{"w":512,"h":512,"layers":[]}"#.utf8)))
        XCTAssertFalse(Stickers.isLottie(Data(#"{"w":512,"layers":[]}"#.utf8)))
    }

    func testOwnStickerMessageAndReceivedDecode() {
        var pack = OwnPack(id: "p", title: "Cats", source: .telegram(name: "Cats", title: "Cats!", link: "https://t.me/addstickers/Cats", stickerType: nil))
        let sticker = OwnSticker(id: "s1", packId: "p", emoji: "😺", format: .tgs, hasStill: true)
        var sent = Stickers.messageSticker(sticker, pack)
        XCTAssertEqual(sent.id, "own/s1")
        XCTAssertEqual(sent.alt, "😺 from Cats")
        XCTAssertNil(sent.own?.pack, "no link unless the pack is shared")
        XCTAssertEqual(sent.own?.libraryId, "s1")
        pack.share = true
        sent = Stickers.messageSticker(sticker, pack)
        XCTAssertEqual(sent.own?.pack, .init(title: "Cats!", link: "https://t.me/addstickers/Cats"))
        XCTAssertEqual(Stickers.messageSticker(OwnSticker(id: "s2", packId: "p", emoji: "", format: .png), pack).alt, "Sticker from Cats")

        let received: JSONValue = ["id": "own/x", "alt": "😺 from Cats", "format": "webm", "emoji": "😺", "width": 512, "height": 512,
                                   "media": true, "still": true, "anim": false, "pack": ["title": "Cats", "link": "https://t.me/addstickers/Cats"]]
        let decoded = Stickers.receivedSticker(received)
        XCTAssertEqual(decoded?.own, OwnMessageSticker(format: .webm, emoji: "😺", still: true, anim: false, pack: .init(title: "Cats", link: "https://t.me/addstickers/Cats")))
        XCTAssertEqual(decoded?.alt, "😺 from Cats")
        var evil = received
        evil["pack"] = ["title": "x", "link": "https://example.org/addstickers/Cats"]
        XCTAssertNil(Stickers.receivedSticker(evil)?.own?.pack, "only t.me/addstickers links are kept")
        evil["pack"] = ["title": "x", "link": "https://t.me/addstickers/Cats?x=1"]
        XCTAssertNil(Stickers.receivedSticker(evil)?.own?.pack)
        XCTAssertNil(Stickers.receivedSticker(["id": "hello/wave", "alt": "Wave"]), "built-in stickers stay by id")
        XCTAssertNil(Stickers.receivedSticker(["id": "own/x", "media": true, "format": "exe"]))

        let live = LiveMessage(id: "m1", authorId: "acct:a", sender: "a", text: "", createdAt: "", attachment: nil,
                               stickerId: "own/x", ownSticker: decoded)
        XCTAssertEqual(live.asMessage().sticker?.own?.format, .webm)

        XCTAssertEqual(Stickers.reportPart(OwnMessageSticker(format: .tgs, still: true)), .still)
        XCTAssertEqual(Stickers.reportPart(OwnMessageSticker(format: .webp)), .main)
        XCTAssertNil(Stickers.reportPart(OwnMessageSticker(format: .tgs)))
        XCTAssertEqual(ReportRequest(kind: .message, id: "m1", reason: .spam, images: ["a"]).args["images"], ["a"])
        XCTAssertEqual(ReportRequest(kind: .message, id: "m1", reason: .spam).args["images"], .null)
    }

    func testErrorTexts() {
        XCTAssertEqual(Stickers.errorText(CoreError("404: sticker_pack_not_found")), "No public sticker pack has this name. Check the link and try again.")
        XCTAssertEqual(Stickers.errorText(StickerError("demo_unavailable")), "Telegram import works in the live app.")
        XCTAssertEqual(Stickers.errorText(CoreError("429: something_else")), "Too many imports in a short time. Try again in a few minutes.")
        XCTAssertEqual(Stickers.errorText(CoreError("503: telegram_import_unavailable")), "Importing from Telegram isn’t set up on this server yet.")
        XCTAssertEqual(Stickers.errorText(CoreError("boom")), "Something went wrong. Try again.")
    }

    func testRecentList() {
        let builtin = [StickerPack(id: "blob", title: "Blob", stickers: [MessageSticker(id: "blob/hi", pack: "blob", src: "", alt: "Hi")])]
        let pack = OwnPack(id: "p1", title: "Mine", stickers: [OwnSticker(id: "s1", packId: "p1", emoji: "😀", format: .png)])
        var recent: [String] = []
        recent = RecentStickers.remember(.builtin(builtin[0].stickers[0]), in: recent)
        recent = RecentStickers.remember(.own(pack.stickers[0], pack), in: recent)
        recent = RecentStickers.remember(.builtin(builtin[0].stickers[0]), in: recent)
        XCTAssertEqual(recent, ["builtin:blob/hi", "own:s1"])
        let resolved = RecentStickers.resolve(recent + ["own:gone", "junk"], builtin: builtin, own: [pack])
        XCTAssertEqual(resolved.map(\.alt), ["Hi", "😀 from Mine"])
        var many: [String] = []
        for i in 0..<30 { many = RecentStickers.remember(.own(OwnSticker(id: "x\(i)", packId: "p1", emoji: "", format: .png), pack), in: many) }
        XCTAssertEqual(many.count, RecentStickers.limit)
        XCTAssertEqual(many.first, "own:x29")
    }

    func testProgressText() {
        XCTAssertEqual(StickerProgress(done: 2, total: 5).status("imported"), "Imported 3 of 5…")
        XCTAssertEqual(StickerProgress(done: 5, total: 5, failed: [.init(label: "a", reason: "b")]).status("imported"), "4 of 5 imported, 1 failed.")
        XCTAssertEqual(StickerProgress(done: 2, total: 2).status("added"), "2 of 2 added.")
    }

    func testTelegramSetDecodes() throws {
        let json = #"{"name":"Cats","title":"Cats!","sticker_type":"regular","link":"https://t.me/addstickers/Cats","total":3,"truncated":false,"stickers":[{"file_id":"f1","ticket":"t1","format":"webp","emoji":"😺","width":512,"height":512,"size":10},{"file_id":"f2","ticket":"t2","format":"tgs","emoji":"","width":512,"height":512,"size":10,"thumbnail":{"file_id":"th","ticket":"tt"}}]}"#
        let set = try JSONDecoder().decode(TelegramSet.self, from: Data(json.utf8))
        XCTAssertEqual(set.title, "Cats!")
        XCTAssertEqual(set.stickers[1].thumbnail, TelegramFile(fileId: "th", ticket: "tt"))
        XCTAssertEqual(Stickers.foundSummary(set), "2 stickers")
    }

    private func tempStore(editable: Bool = true) -> LocalStickerStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StickersTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return LocalStickerStore(directory: dir, canEdit: { editable })
    }
    private func png(_ tag: UInt8 = 0) -> StickerPartData {
        StickerPartData(data: Data([0x89]) + Data("PNG\r\n\u{1a}\n".utf8) + Data([tag]), width: 512, height: 512)
    }

    func testLocalStoreCreateRenameReorderDelete() async throws {
        let store = tempStore()
        let a = try await store.createPack("  First  ", source: nil)
        let b = try await store.createPack("Second", source: nil)
        XCTAssertEqual(a.title, "First")
        do { _ = try await store.createPack("   ", source: nil); XCTFail("empty title") } catch { XCTAssertEqual((error as? StickerError)?.code, "invalid_pack_title") }
        let s = try await store.addSticker(a.id, PreparedSticker(main: png(1), format: .png), emoji: "")
        let g = try await store.addSticker(a.id, PreparedSticker(main: png(2), format: .gif, still: png(3)), emoji: "🎉")
        XCTAssertTrue(g.hasStill)
        XCTAssertFalse(s.hasStill)
        try await store.updatePack(a.id, title: "Renamed", order: nil, share: true)
        try await store.updateSticker(s.id, emoji: "😀")
        try await store.reorder([b.id, a.id])
        var packs = try await store.load()
        XCTAssertEqual(packs.map(\.title), ["Second", "Renamed"])
        XCTAssertEqual(packs[1].stickers.map(\.emoji), ["😀", "🎉"])
        XCTAssertTrue(packs[1].share)
        let still = try await store.bytes(g.id, part: .still)
        XCTAssertEqual(still, png(3).data)
        try await store.removeSticker(s.id)
        try await store.deletePack(b.id)
        packs = try await store.load()
        XCTAssertEqual(packs.map(\.id), [a.id])
        XCTAssertEqual(packs[0].stickers.map(\.id), [g.id])
        try await store.deletePack(a.id)
        do { _ = try await store.bytes(g.id, part: .main); XCTFail("deleted") } catch { XCTAssertEqual((error as? StickerError)?.code, "sticker_part_missing") }
    }

    func testDemoTelegramImportIsUnavailable() async {
        let store = tempStore()
        do { _ = try await store.telegramSet("t.me/addstickers/Cats"); XCTFail() } catch { XCTAssertEqual(Stickers.errorText(error), "Telegram import works in the live app.") }
        do { _ = try await store.telegramSet("https://t.me/channel"); XCTFail() } catch { XCTAssertEqual((error as? StickerError)?.code, "not_a_sticker_link") }
    }

    func testGuestsCannotEdit() async {
        let store = tempStore(editable: false)
        do { _ = try await store.createPack("x", source: nil); XCTFail() } catch { XCTAssertEqual(Stickers.errorText(error), "Create an account to make or import sticker packs.") }
    }

    func testAddImagesListsFailuresAndKeepsTheRest() async throws {
        let store = tempStore()
        let pack = try await store.createPack("Mine", source: nil)
        var seen: [StickerProgress] = []
        let progress = try await StickerImport.addImages(to: pack, in: store, items: [
            (label: "a.png", prepare: { PreparedSticker(main: self.png(), format: .png) }),
            (label: "b.txt", prepare: { throw StickerError("unsupported_image") }),
        ], onProgress: { seen.append($0) })
        XCTAssertEqual(progress.done, 2)
        XCTAssertEqual(progress.failed, [.init(label: "b.txt", reason: "This image type can’t be used for a sticker.")])
        XCTAssertEqual(seen.first?.done, 0)
        let packs = try await store.load()
        XCTAssertEqual(packs[0].stickers.count, 1)
    }

    func testTelegramImportFormats() async throws {
        let store = FakeTelegramStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("StickersTG-\(UUID().uuidString)"))
        let webp = Data("RIFF\0\0\0\0WEBPVP8 ".utf8)
        store.files = ["w": webp, "t": Data([0x1f, 0x8b, 0x08]), "v": Data([0x1a, 0x45, 0xdf, 0xa3]), "thumb": webp, "bad": Data("<html>".utf8)]
        let set = TelegramSet(name: "Cats", title: "Cats", link: "https://t.me/addstickers/Cats", total: 4, stickers: [
            TelegramItem(fileId: "w", ticket: "x", format: .webp, emoji: "😺"),
            TelegramItem(fileId: "t", ticket: "x", format: .tgs, thumbnail: TelegramFile(fileId: "thumb", ticket: "x")),
            TelegramItem(fileId: "v", ticket: "x", format: .webm, thumbnail: TelegramFile(fileId: "thumb", ticket: "x")),
            TelegramItem(fileId: "bad", ticket: "x", format: .webp, emoji: "🐶"),
        ])
        let result = try await StickerImport.telegram(set, into: store, onProgress: { _ in })
        XCTAssertEqual(result.progress.failed, [.init(label: "🐶 4", reason: "This file isn’t a sticker.")])
        XCTAssertEqual(result.pack.source.link, "https://t.me/addstickers/Cats")
        let pack = try await store.load()[0]
        XCTAssertEqual(pack.stickers.map(\.format), [.webp, .tgs, .webm])
        XCTAssertEqual(pack.stickers.map(\.hasStill), [false, true, true])
        XCTAssertEqual(pack.stickers.map(\.hasAnim), [false, false, false], "WebM gets no animation on Apple")
        XCTAssertEqual(pack.stickers[0].emoji, "😺")
    }
}

/// The demo store with a stand-in Telegram helper.
@MainActor
private final class FakeTelegramStore: StickerStore {
    let local: LocalStickerStore
    var files: [String: Data] = [:]
    init(directory: URL) { local = LocalStickerStore(directory: directory) }
    var canEdit: Bool { true }
    func limits() async -> StickerLimits { await local.limits() }
    func load() async throws -> [OwnPack] { try await local.load() }
    func createPack(_ title: String, source: StickerPackSource?) async throws -> OwnPack { try await local.createPack(title, source: source) }
    func updatePack(_ id: String, title: String?, order: Int?, share: Bool?) async throws { try await local.updatePack(id, title: title, order: order, share: share) }
    func reorder(_ ids: [String]) async throws { try await local.reorder(ids) }
    func deletePack(_ id: String) async throws { try await local.deletePack(id) }
    func addSticker(_ packId: String, _ sticker: PreparedSticker, emoji: String) async throws -> OwnSticker { try await local.addSticker(packId, sticker, emoji: emoji) }
    func updateSticker(_ id: String, emoji: String) async throws { try await local.updateSticker(id, emoji: emoji) }
    func removeSticker(_ id: String) async throws { try await local.removeSticker(id) }
    func bytes(_ id: String, part: StickerPart) async throws -> Data { try await local.bytes(id, part: part) }
    func telegramSet(_ link: String) async throws -> TelegramSet { throw StickerError("telegram_error") }
    func telegramFile(_ file: TelegramFile) async throws -> Data {
        guard let data = files[file.fileId] else { throw StickerError("telegram_error") }
        return data
    }
}
