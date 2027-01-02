// GDPR on Apple devices: the export archive (same schema as the web), the device wipe and the
// live deletion flow against the fake core (LiveSessionTests.FakeBridge).
import XCTest
@testable import SocialHubKit

final class ZipArchiveTests: XCTestCase {
    func testStoredArchiveRoundTripsDataAndFilesWithCRC() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let media = dir.appendingPathComponent("photo.png")
        let big = Data((0..<(3 << 20)).map { UInt8($0 % 251) })
        try big.write(to: media)
        let out = dir.appendingPathComponent("a.zip")
        var last = 0.0
        try ZipArchive.write([ZipArchive.Entry(path: "export.json", text: "{\"ok\":true}"),
                              ZipArchive.Entry(path: "media/ü/photo.png", source: .file(media))], to: out) { done, total in
            last = Double(done) / Double(total)
        }
        XCTAssertEqual(last, 1)
        let read = try ZipArchive.read(Data(contentsOf: out))
        XCTAssertEqual(String(decoding: read["export.json"]!, as: UTF8.self), "{\"ok\":true}")
        XCTAssertEqual(read["media/ü/photo.png"], big)
        XCTAssertThrowsError(try ZipArchive.write([ZipArchive.Entry(path: "x", text: "1"), ZipArchive.Entry(path: "x", text: "2")], to: out))
    }

    func testCRC32MatchesTheStandardCheckValue() {
        XCTAssertEqual(ZipArchive.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }
}

final class DataExportTests: XCTestCase {
    func testGuestExportHasEveryDeviceCategoryAndTheOriginalMedia() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let photo = dir.appendingPathComponent("c1.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]).write(to: photo)
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.contacts = [SavedContact(id: "c1", name: "Robin Privacy", email: "", phone: "+49 151", notes: "Met at the seed swap", photoId: "c1")]
        let consent = LocalConsent(acceptedAt: "2026-11-28T10:00:00.000Z", terms: LegalVersions.terms, privacy: LegalVersions.privacy)
        let input = DataExport.Input(state: state, settings: DemoSettings(), localUsername: "robin_guest", consent: consent,
                                     defaults: ["socialhub-recent-emoji": ["🙂"]], contactPhotos: [(id: "c1", url: photo)])
        let url = try DataExport.write(input, to: dir, now: Date(timeIntervalSince1970: 1_795_000_000))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("socialhub-export-"))
        let zip = try ZipArchive.read(Data(contentsOf: url))
        XCTAssertNotNil(zip["index.html"]); XCTAssertNotNil(zip["README.txt"])
        let doc = try JSONValue.parse(String(decoding: zip["export.json"]!, as: UTF8.self))
        XCTAssertEqual(doc["schema"], "socialhub.export")
        XCTAssertEqual(doc["version"], 1)
        XCTAssertEqual(doc["kind"], "guest")
        XCTAssertEqual(doc["server"], JSONValue.null)
        XCTAssertEqual(Set(doc["device"].object!.keys), ["profile", "consent", "contacts", "contact_photos", "chats", "posts", "events", "spaces", "settings", "encrypted_device_journal", "storage"])
        XCTAssertEqual(doc["device"]["profile"]["local_username"], "robin_guest")
        XCTAssertEqual(doc["device"]["consent"]["privacy"], JSONValue.string(LegalVersions.privacy))
        XCTAssertEqual(doc["device"]["contacts"][0]["notes"], "Met at the seed swap")
        let path = doc["device"]["contact_photos"]["c1"].string!
        XCTAssertEqual(zip[path], try Data(contentsOf: photo))
        XCTAssertEqual(doc["files"][0]["bytes"], 7)
        XCTAssertTrue(String(decoding: zip["index.html"]!, as: UTF8.self).contains("Robin Privacy"))
    }

    func testAccountExportCarriesTheServerPartAndItsMedia() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let media = dir.appendingPathComponent("p1-0.jpg")
        try Data([1, 2, 3]).write(to: media)
        let server: JSONValue = ["server": ["identity": ["kind": "account", "email": "ari@example.test"], "metadata_kept": ["IP in memory only"]],
                                 "decrypted": ["contacts": [], "posts": [["id": "p1", "media": [["index": 0]]]], "chats": [:], "peer_names": [:]]]
        let (doc, files) = DataExport.collect(DataExport.Input(state: nil, settings: nil, localUsername: "", consent: nil, hasDeviceJournal: true,
                                                               server: server, serverMedia: [(post: "p1", index: 0, url: media)]))
        XCTAssertEqual(doc["kind"], "account")
        XCTAssertEqual(doc["server"]["decrypted"]["posts"][0]["media_files"][0], "media/server-posts/p1-1.jpg")
        XCTAssertEqual(files.map(\.path), ["media/server-posts/p1-1.jpg"])
        XCTAssertTrue(DataExport.indexHTML(doc).contains("IP in memory only"))
    }
}

final class DeviceWipeTests: XCTestCase {
    func testWipeRemovesEverySocialHubFolderAndSetting() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("wipe-\(UUID().uuidString)")
        let tmp = root.appendingPathComponent("tmp")
        for name in DeviceWipe.folders + ["Other"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: root.appendingPathComponent(name).appendingPathComponent("f"))
        }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try Data("t".utf8).write(to: tmp.appendingPathComponent("picked.mov"))
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = UserDefaults(suiteName: "wipe-\(UUID().uuidString)")!
        defaults.set("{\"username\":\"ari\"}", forKey: "socialhub-local-profile")
        defaults.set(true, forKey: "socialhub-video-muted")
        defaults.set("keep", forKey: "unrelated")
        defaults.set(["Sam"], forKey: "knownNames")
        let snapshot = DeviceWipe.defaultsSnapshot(defaults)
        XCTAssertEqual(snapshot["socialhub-local-profile"]?["username"], "ari")
        let removed = DeviceWipe.wipe(applicationSupport: root, temporary: tmp, defaults: defaults)
        XCTAssertEqual(Set(removed.folders), Set(DeviceWipe.folders))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Other").path))
        for name in DeviceWipe.folders { XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path)) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: tmp.path), [])
        XCTAssertNil(defaults.object(forKey: "socialhub-local-profile"))
        XCTAssertNil(defaults.object(forKey: "socialhub-video-muted"))
        XCTAssertNil(defaults.object(forKey: "knownNames"), "older builds' unprefixed private keys go too")
        XCTAssertTrue(PrivatePrefs.for(defaults).keys().isEmpty)
        XCTAssertEqual(defaults.string(forKey: "unrelated"), "keep")
    }

    func testWipeRemovesTheSavedPeopleListsAndTheRememberedCity() throws {
        let caches = FileManager.default.temporaryDirectory.appendingPathComponent("caches-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: caches) }
        let lists = ["public-directory.json", "public-directory-account.json", "public-directory-visitor.json"]
        for name in lists + ["other.json"] { try Data("x".utf8).write(to: caches.appendingPathComponent(name)) }
        let defaults = UserDefaults(suiteName: "wipe-\(UUID().uuidString)")!
        DirectoryMemory.remember(account: "me1", near: "48.1,11.6", defaults: defaults)
        DeviceWipe.wipe(applicationSupport: caches.appendingPathComponent("none"), caches: caches, defaults: defaults)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: caches.path), ["other.json"])
        XCTAssertNil(DirectoryMemory.recall(defaults: defaults))
        XCTAssertNotEqual(PublicDirectory.requestKey(viewer: "account", account: "me1", near: "48.1,11.6"),
                          PublicDirectory.requestKey(viewer: "account", account: "me2", near: "48.1,11.6"),
                          "an answer for the previous account never counts for the next one")
    }

    /// The app target has no unit tests: every way out must go through `wipeDevice()`, and that must
    /// forget the People list.
    func testEveryWayOutWipesThePeopleList() throws {
        var apple = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { apple.deleteLastPathComponent() }
        func body(_ start: String, in file: String) throws -> String {
            let text = try String(contentsOf: apple.appendingPathComponent("SocialHub/Sources/" + file), encoding: .utf8)
            let from = try XCTUnwrap(text.range(of: start), "\(file): \(start)")
            let rest = text[from.lowerBound...]
            return String(rest[..<(try XCTUnwrap(rest.range(of: "\n    }\n"))).lowerBound])
        }
        let privacy = "Features/Privacy/AppModel+Privacy.swift"
        let wipe = try body("func wipeDevice()", in: privacy)
        XCTAssertTrue(wipe.contains("resetDirectory()"))
        XCTAssertEqual(wipe.components(separatedBy: "DeviceWipe.wipe(").count, wipe.components(separatedBy: "caches: caches").count)
        for (start, file) in [("func deleteAccount(_ reauth", privacy), ("func deleteAccount(passkey", privacy),
                              ("func wipeDeletedElsewhere()", privacy), ("func wipeSignedOutElsewhere()", privacy),
                              ("func signOutLive()", "App/AppModel.swift"), ("private func logOut()", "Features/Security/AppLock.swift")] {
            XCTAssertTrue(try body(start, in: file).contains("wipeDevice()"), start)
        }
        XCTAssertTrue(try body("private func logOut()", in: "Features/Security/AppLock.swift").contains("signOutLive()"))
        let app = try String(contentsOf: apple.appendingPathComponent("SocialHub/Sources/App/AppModel.swift"), encoding: .utf8)
        XCTAssertTrue(app.contains("onAccountDeleted = { [weak self] in Task { await self?.wipeDeletedElsewhere() } }"))
        XCTAssertTrue(app.contains("onDeviceSignedOut = { [weak self] in Task { await self?.wipeSignedOutElsewhere() } }"))
    }
}

@MainActor
final class LivePrivacyTests: XCTestCase {
    func session(_ bridge: FakeBridge, journal: MemoryJournalStore, keys: MemoryMasterKeyStore, defaults: UserDefaults) -> LiveSession {
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        return LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys),
                           profileStore: store, autoPoll: false, sleep: { _ in })
    }

    func testAccountDeletionNeedsReauthenticationAndForgetsJournalKeyAndProfile() async throws {
        let bridge = FakeBridge(), journal = MemoryJournalStore(), keys = MemoryMasterKeyStore()
        let defaults = UserDefaults(suiteName: "privacy-\(UUID().uuidString)")!
        let live = session(bridge, journal: journal, keys: keys, defaults: defaults)
        live.adopt(CoreStatus(try await bridge.call("signup", ["username": "ari"], bytes: nil)))
        _ = try await live.call("status")
        await live.finishBackgroundWork()
        XCTAssertNotNil(keys.load())
        let options = try await live.deleteOptions()
        XCTAssertTrue(options.account)
        XCTAssertEqual(options.methods, [.authenticator, .email])
        let export = try await live.exportServer()
        XCTAssertEqual(export["server"]["identity"]["kind"], "account")
        do {
            try await live.deleteAccount(nil)
            XCTFail("deleted without re-authentication")
        } catch {
            XCTAssertTrue(String(describing: error).contains("reauthentication_required"))
        }
        let id = try await live.sendDeleteCode()
        try await live.deleteAccount(.email(verificationId: id, code: "123456"))
        XCTAssertEqual(bridge.args(of: "delete_account"), ["method": "email", "verification_id": "del1", "code": "123456"])
        XCTAssertNil(keys.load())
        XCTAssertNil(try journal.load())
        XCTAssertEqual(live.phase, .signedOut)
        XCTAssertEqual(LocalProfileStore(defaults: defaults).username, "")
        XCTAssertNil(LocalProfileStore(defaults: defaults).consent)
    }

    /// A guest's server identity is made in the background: the export and the deletion ask the core.
    func testAGuestOnlineSinceTheLastLookIsDeletedOnTheServerToo() async throws {
        let bridge = FakeBridge(), journal = MemoryJournalStore(), keys = MemoryMasterKeyStore()
        let defaults = UserDefaults(suiteName: "privacy-\(UUID().uuidString)")!
        let live = session(bridge, journal: journal, keys: keys, defaults: defaults)
        live.adopt(CoreStatus(["signed_in": true, "anonymous": true, "guest_online": false]))
        await live.finishBackgroundWork()
        XCTAssertFalse(live.hasServerIdentity)
        bridge.stubs["status"] = ["signed_in": true, "anonymous": true, "guest_online": true]
        let online = await live.checkServerIdentity()
        XCTAssertTrue(online)
        try await live.deleteAccount(nil)
        XCTAssertNotNil(bridge.args(of: "delete_account"))
    }

    func testDeletedElsewhereTellsTheAppToWipe() async throws {
        let bridge = FakeBridge(), journal = MemoryJournalStore(), keys = MemoryMasterKeyStore()
        let defaults = UserDefaults(suiteName: "privacy-\(UUID().uuidString)")!
        let live = session(bridge, journal: journal, keys: keys, defaults: defaults)
        try await live.connectDevice(.connect)
        await live.finishBackgroundWork()
        var wiped = false
        live.onAccountDeleted = { wiped = true }
        bridge.failing["connections"] = "410: account_deleted"
        _ = try? await live.call("connections")
        XCTAssertTrue(wiped)
        XCTAssertNil(keys.load())
        XCTAssertEqual(live.phase, .signedOut)
    }
}

@MainActor
final class LiveContactsTests: XCTestCase {
    func testContactsRoundTripThroughTheCoreAndNeverReachThePlainFile() async throws {
        let bridge = FakeBridge(), journal = MemoryJournalStore(), keys = MemoryMasterKeyStore()
        let defaults = UserDefaults(suiteName: "contacts-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let live = LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys),
                               profileStore: store, autoPoll: false, sleep: { _ in })
        try await live.ensureGuestIdentity(.contact)
        var draft = ContactDraft()
        draft.name = "Robin Live"
        draft.phone = "+49 151 1"
        draft.notes = "Met at the market"
        draft.homeCities = ["Berlin, Germany"]
        draft.homeCityPoints = ["Berlin, Germany": GeoPoint(latitude: 52.5, longitude: 13.4)]
        draft.meetingPlace = MeetingPlace(name: "Market", latitude: 52.5, longitude: 13.41, source: "typed")
        let saved = try await live.saveContact(draft, id: nil, existing: nil, photo: Data([1, 2, 3]), removePhoto: false)
        XCTAssertEqual(saved.name, "Robin Live")
        XCTAssertEqual(saved.notes, "Met at the market")
        XCTAssertEqual(saved.meetingPlace?.name, "Market")
        XCTAssertEqual(saved.homeCityPoints?["Berlin, Germany"]?.latitude, 52.5)
        XCTAssertEqual(saved.photoId, "core:\(saved.id):o1")
        XCTAssertEqual(bridge.args(of: "contact_save")?["form"]["notes"], "Met at the market")
        let loaded = try await live.loadContacts()
        XCTAssertEqual(loaded.map(\.id), [saved.id])
        let photo = try await live.contactPhoto(saved.photoId!)
        XCTAssertEqual(String(decoding: photo, as: UTF8.self), "photo-\(saved.id)")
        try await live.deleteContact(saved.id)
        let remaining = try await live.loadContacts()
        XCTAssertEqual(remaining.count, 0)
        // Live mode never writes contacts into the app's JSON file.
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.contacts = loaded
        XCTAssertTrue(LiveMirror.persistable(state).contacts.isEmpty)
    }

    func testGuestsAreToldOnceAboutTheThreeMonthExpiry() async throws {
        let bridge = FakeBridge(), journal = MemoryJournalStore(), keys = MemoryMasterKeyStore()
        let defaults = UserDefaults(suiteName: "expiry-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let live = LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: journal, masterStore: keys),
                               profileStore: store, autoPoll: false, sleep: { _ in })
        try await live.connectDevice(.connect)
        XCTAssertEqual(live.notice, LiveSession.guestExpiryNotice)
        live.notice = nil
        try await live.connectDevice(.connect)
        XCTAssertNil(live.notice)
    }
}
