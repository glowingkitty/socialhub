// Media sync (docs/specs/media-sync.md): store keys, the sizes an item needs before it is
// acknowledged, refill order, the auto-download settings, the unknown-sender rule, the storage
// sums, progress and "N more days", and the core ops' arguments. Web counterparts:
// frontend/src/lib/media-sync.ts, frontend/src/lib/media-store.ts.
import XCTest
@testable import SocialHubKit

@MainActor
final class MediaSyncLogicTests: XCTestCase {
    typealias Logic = MediaSyncLogic

    func testPDFBackgroundDownloadsOnlyThePreview() {
        var item = MediaSyncItem(chat: "c", message: "m", index: 0, kind: .file, filename: "plan.PDF", thumbnail: true)
        XCTAssertEqual(item.automaticParts, [.thumb])
        XCTAssertEqual(MediaSyncLogic.neededParts(item.kind, thumbnail: true), [.thumb, .full])
        item.thumbnail = false
        XCTAssertTrue(item.automaticParts.isEmpty)
        item.filename = nil
        item.mime = "application/pdf"
        XCTAssertTrue(item.automaticParts.isEmpty)
        item.mime = "text/plain"
        XCTAssertEqual(item.automaticParts, [.full])
    }

    func testKeysAndFolderNamesStayInsideTheStore() {
        XCTAssertEqual(Logic.itemKey(chat: "c1", message: "m2", index: 3), "c1/m2/3")
        XCTAssertEqual(Logic.fileName(index: 0, part: .thumb), "0-thumb")
        XCTAssertEqual(Logic.pathComponent("0b6c1d7e-aa11-4c1b-9f3e-1e2f3a4b5c6d"), "0b6c1d7e-aa11-4c1b-9f3e-1e2f3a4b5c6d")
        for unsafe in ["../x", "a/b", ".", "..", "request:acct:1", "", "x12"] {
            let name = Logic.pathComponent(unsafe)
            XCTAssertTrue(name.hasPrefix("x"), unsafe)
            XCTAssertFalse(name.contains("/"), unsafe)
            XCTAssertFalse(name.contains(".."), unsafe)
        }
        XCTAssertNotEqual(Logic.pathComponent("x12"), Logic.pathComponent("12"), "an encoded id never equals a plain one")
    }

    func testNeededPartsReadOrderAndRefillOrder() {
        XCTAssertEqual(Logic.neededParts(.image), [.thumb, .feed, .full])
        XCTAssertEqual(Logic.neededParts(.video), [.thumb, .poster, .full])
        XCTAssertEqual(Logic.neededParts(.audio), [.full])
        XCTAssertEqual(Logic.neededParts(.file), [.full])
        XCTAssertEqual(Logic.readOrder(.video, .feed), [.feed, .poster])
        XCTAssertEqual(Logic.readOrder(.image, .feed), [.feed, .full])
        XCTAssertEqual(Logic.readOrder(.image, .thumb), [.thumb])
        XCTAssertEqual(Logic.refillOrder([.full, .poster, .thumb]), [.thumb, .poster, .full], "small sizes first, full last")
        XCTAssertEqual(Logic.refillOrder([.full]), [.full])
        XCTAssertEqual(Logic.refillOrder([.thumb, .feed]), [], "nothing to send without the full file")
    }

    func testSettingsDefaultsOverridesAndCoreJSON() {
        var settings = Logic.Settings()
        XCTAssertTrue(settings.isOn(.voice, .cellular))
        XCTAssertTrue(settings.isOn(.photo, .cellular))
        XCTAssertTrue(settings.isOn(.video, .wifi))
        XCTAssertFalse(settings.isOn(.video, .cellular), "videos wait for Wi-Fi by default")
        XCTAssertFalse(settings.isOn(.file, .cellular))
        XCTAssertFalse(settings.isOn(.photo, .offline))
        settings.set(.photo, .cellular, false)
        settings.set(.video, .cellular, true)
        XCTAssertFalse(settings.isOn(.photo, .cellular))
        XCTAssertTrue(settings.isOn(.video, .cellular))
        XCTAssertEqual(settings.json["photo"]["cellular"], .bool(false))
        XCTAssertEqual(settings.json["file"]["wifi"], .bool(true))
        let defaults = UserDefaults(suiteName: "MediaSyncLogicTests-\(UUID().uuidString)")!
        settings.save(defaults)
        XCTAssertEqual(Logic.Settings.load(defaults), settings)
        XCTAssertTrue(Logic.settingsKey.hasPrefix(DeviceWipe.keyPrefix), "wiped on sign-out")
        XCTAssertEqual(Logic.MediaType(.audio), .voice)
        XCTAssertEqual(Logic.MediaType.allCases.map(\.label), ["Voice messages", "Photos", "Videos", "Files"])
    }

    func testUnknownSendersNeverDownloadByThemselves() {
        func person(_ id: String, connected: Bool) -> Person {
            Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
                   connected: connected, following: false, mutual: 0, interests: [], closeFriend: nil)
        }
        let met = person("acct:a", connected: true)
        let stranger = person("acct:b", connected: false)
        var chat = Conversation(id: "c1", personIds: ["acct:a"], title: "A", unread: 0, messages: [])
        XCTAssertTrue(Logic.isKnown(chat, people: [met, stranger]))
        chat.link = "received"
        XCTAssertTrue(Logic.isKnown(chat, people: [met, stranger]), "a link chat with someone met is known")
        chat.personIds = ["acct:b"]
        XCTAssertFalse(Logic.isKnown(chat, people: [met, stranger]), "a link chat with someone not met isn't")
        let request = Conversation(id: RequestChats.chatId(for: "acct:b"), personIds: ["acct:b"], title: "B", unread: 0, messages: [])
        XCTAssertFalse(Logic.isKnown(request, people: [met, stranger]))
    }

    func testGoneErrorsAreNotAvailableOthersRetry() {
        XCTAssertTrue(Logic.isGone(CoreError("410: expired")))
        XCTAssertTrue(Logic.isGone(CoreError("404: media_not_found")))
        XCTAssertFalse(Logic.isGone(CoreError("transport_failed")))
        XCTAssertFalse(Logic.isGone(CoreError("500: internal")))
    }

    func testUsageTotalsPerChatAndLargestFiles() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let files: [Logic.StoredFile] = [
            .init(chat: "a", message: "m1", index: 0, part: "thumb", size: 10, kind: .image, at: at),
            .init(chat: "a", message: "m1", index: 0, part: "full", size: 90, kind: .image, at: at),
            .init(chat: "a", message: "m2", index: 0, part: "full", size: 30, kind: .audio, at: at),
            .init(chat: "b", message: "m3", index: 1, part: "full", size: 500, kind: .file, at: at),
        ]
        let usage = Logic.usage(files)
        XCTAssertEqual(usage.total, 630)
        XCTAssertEqual(usage.chats.map(\.chat), ["b", "a"], "largest chat first")
        XCTAssertEqual(usage.chats.map(\.files), [1, 2], "files, not sizes")
        XCTAssertEqual(usage.largest.map(\.id), ["b/m3/1", "a/m1/0", "a/m2/0"])
        XCTAssertEqual(usage.largest[1].size, 100, "every size of one file together")
        XCTAssertEqual(Logic.usage(files, largest: 1).largest.count, 1)
        XCTAssertTrue(Logic.usage([]).isEmpty)
    }

    func testProgressDaysAndCopy() {
        XCTAssertEqual(Logic.percent(received: 0, total: 0), 0)
        XCTAssertEqual(Logic.percent(received: 17, total: 50), 34)
        XCTAssertEqual(Logic.percent(received: 60, total: 50), 100)
        XCTAssertEqual(Logic.Copy.transfer(percent: 34), "Transferring chats and media from your other device · 34 %")
        XCTAssertEqual(MediaTransferStatus(active: true, total: 49, received: 16, history: "requested").percent, 32)
        XCTAssertEqual(MediaTransferStatus(active: false, total: 3, received: 3, history: "received").percent, 100)
        XCTAssertEqual(MediaTransferStatus(active: true, total: 4, received: 1, history: "transfer").percent, 40,
                       "history comes through an approved transfer, not as a step of the media bar")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(Logic.moreDays(until: now.addingTimeInterval(3 * 86_400 - 60), now: now), 3)
        XCTAssertEqual(Logic.moreDays(until: now.addingTimeInterval(-1), now: now), 0)
        XCTAssertEqual(Logic.Copy.moreDays(1), "Available for 1 more day · Get the app to keep it")
        XCTAssertEqual(Logic.Copy.moreDays(12), "Available for 12 more days · Get the app to keep it")
        XCTAssertEqual(Logic.Copy.files(1), "1 file")
        XCTAssertEqual(Logic.Copy.total(4_404_019, files: 12), "4.2 MB used by 12 files")
        XCTAssertEqual(Logic.Copy.deleteChatBody(files: 3, bytes: 1_200_000, title: "Lena"),
                       "3 files (1.1 MB) from Lena leave this device. Messages stay, and other people and your other devices keep their copies.")
        XCTAssertEqual(Logic.Copy.keptDefault, "Kept in the chat")
        XCTAssertEqual(Logic.format(3 * 1024 * 1024 * 1024 / 2), "1.5 GB")
        XCTAssertEqual(Logic.date(1_800_000_000_000), now)
        XCTAssertEqual(Logic.date(1_800_000_000), now)
        XCTAssertNil(Logic.date(nil))
    }
}

@MainActor
final class LiveMediaSyncTests: XCTestCase {
    private func signedIn() async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveMediaSyncTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        XCTAssertFalse(session.newDeviceSignIn)
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        return (session, bridge)
    }

    func testLogInMarksANewDeviceForTheTransfer() async throws {
        let (session, _) = try await signedIn()
        XCTAssertTrue(session.newDeviceSignIn, "a log in on this installation starts the transfer once")
    }

    func testOpsSendTheWebWorkersArguments() async throws {
        let (session, bridge) = try await signedIn()
        bridge.stubs["media_policy"] = ["policy": "auto"]
        let auto = try await session.mediaPolicyAuto(kind: .video, size: 5_000, network: .cellular, settings: .init(), known: true)
        XCTAssertTrue(auto)
        XCTAssertEqual(bridge.args(of: "media_policy")?["kind"], "video")
        XCTAssertEqual(bridge.args(of: "media_policy")?["network"], "cellular")
        XCTAssertEqual(bridge.args(of: "media_policy")?["known"], .bool(true))
        XCTAssertEqual(bridge.args(of: "media_policy")?["settings"]["video"]["cellular"], .bool(false))

        bridge.stubs["media_items"] = [
            ["chat": "c1", "message": "m1", "index": 0, "kind": "image", "size": 1200, "mime": "image/jpeg",
             "filename": .null, "at": 1_800_000_000_000, "mine": false, "objects": ["o1", "o2"]],
            ["chat": "c1", "message": "m0", "index": 1, "kind": "audio", "size": 300, "at": 1_799_000_000_000, "mine": true],
        ]
        let items = try await session.mediaItems()
        XCTAssertEqual(items.map(\.key), ["c1/m1/0", "c1/m0/1"])
        XCTAssertEqual(items[0].kind, .image)
        XCTAssertEqual(items[1].kind, .audio)
        XCTAssertEqual(items[1].mine, true)
        XCTAssertEqual(items[0].at, Date(timeIntervalSince1970: 1_800_000_000))

        bridge.stubs["media_ack"] = ["ok": true]
        try await session.mediaAck(chat: "c1", message: "m1", index: 0)
        XCTAssertEqual(bridge.args(of: "media_ack")?["index"], 0)

        bridge.stubs["media_request"] = ["requests": ["r1"]]
        try await session.mediaRequest([("c1", "m1", 0)])
        XCTAssertEqual(bridge.args(of: "media_request")?["items"][0]["message"], "m1")

        bridge.stubs["media_requests"] = [["request": "r9", "from_device": "d2", "transfer": .null, "chat": "c1", "message": "m1", "index": 0, "kind": "video"]]
        let requests = try await session.mediaRequests()
        XCTAssertEqual(requests.first?.fromDevice, "d2")
        XCTAssertEqual(requests.first?.kind, .video)

        bridge.stubs["media_refill"] = ["pending": true]
        try await session.mediaRefill(to: "d2", chat: "c1", message: "m1", index: 0, part: .thumb, bytes: Data([1, 2]))
        XCTAssertEqual(bridge.args(of: "media_refill")?["to_device"], "d2")
        XCTAssertEqual(bridge.args(of: "media_refill")?["part"], "thumb")

        bridge.stubs["media_refills_apply"] = [["chat": "c1", "message": "m1", "index": 0]]
        let applied = try await session.mediaRefillsApply()
        XCTAssertEqual(applied.first?.message, "m1")

        bridge.stubs["media_transfer_start"] = ["active": true, "total": 9, "received": 2, "history": "requested"]
        let status = try await session.mediaTransferStart(have: ["c1/m1/0"])
        XCTAssertTrue(status.active)
        XCTAssertEqual(bridge.args(of: "media_transfer_start")?["have"], ["c1/m1/0"])
        XCTAssertEqual(status.text, "Transferring chats and media from your other device · 20 %")

        bridge.stubs["history_import"] = ["merged": 4, "done": true]
        let merged = try await session.historyImport()
        XCTAssertEqual(merged, 4)
    }
}

@MainActor
final class MediaSyncDemoTests: XCTestCase {
    func testDemoSeedsMatchTheWebAndServeLikeItsStandInServer() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let kept = MediaSyncDemo.seed(&state, now: Date(timeIntervalSince1970: 1_800_000_000)) { _ in "data:image/jpeg;base64,AA==" }
        XCTAssertEqual(kept.count, 5, "Christopher's 3 and Friday Makers' 2 photos are kept")
        let link = try XCTUnwrap(state.conversations.first { $0.id == MediaSyncDemo.linkChatId })
        XCTAssertEqual(link.link, "received")
        XCTAssertFalse(MediaSyncLogic.isKnown(link, people: state.people), "someone not met: tap to download")
        XCTAssertEqual(link.messages.map(\.id), ["media-demo-link-hello", "media-demo-link-media", "media-demo-link-voice"])
        XCTAssertEqual(link.messages[1].media?.map(\.kind), [.image, .video])
        let lena = try XCTUnwrap(state.conversations.first { $0.id == "lena" })
        XCTAssertEqual(lena.messages.prefix(2).map(\.id), [MediaSyncDemo.goneMessageId, "media-demo-lena-recent"], "older than the chat's own")
        // Seeding twice adds nothing.
        XCTAssertTrue(MediaSyncDemo.seed(&state) { _ in nil }.isEmpty)
        XCTAssertEqual(MediaSyncDemo.served(chat: "lena", message: MediaSyncDemo.goneMessageId, index: 0, part: .thumb), .gone)
        XCTAssertEqual(MediaSyncDemo.served(chat: "lena", message: "media-demo-lena-recent", index: 0, part: .thumb),
                       .picture(.init(seed: 7, width: 1200, height: 1500), longest: 480))
        XCTAssertEqual(MediaSyncDemo.served(chat: MediaSyncDemo.linkChatId, message: "media-demo-link-media", index: 1, part: .full), .missing)
        XCTAssertEqual(MediaSyncDemo.served(chat: MediaSyncDemo.linkChatId, message: "media-demo-link-voice", index: 0, part: .full), .tone)
        let wav = MediaSyncDemo.tone()
        XCTAssertEqual(wav.count, 44 + 16_000 * 2)
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
    }
}
