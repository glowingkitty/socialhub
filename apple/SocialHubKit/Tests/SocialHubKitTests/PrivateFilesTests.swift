// Private files at rest (SocialHubKit PrivateFiles.swift, PrivateWorkingFiles.swift): the kit's
// stores seal through the app's sealer, plaintext of older builds is sealed and shredded, and no
// plaintext stays on disk. A reversible fake sealer stands in for the app's Keychain sealer.
import Foundation
@testable import SocialHubKit
import XCTest

/// XOR with a marker: enough to prove the bytes went through the sealer and back.
final class FakeSealer: PrivateFileSealer, @unchecked Sendable {
    static let marker = Data("FAKESEAL".utf8)
    private let lock = NSLock()
    private var forgotten: [String] = []
    var seals: Bool { true }

    func seal(_ plain: Data, purpose: String, name: String, container: String?) throws -> Data {
        Self.marker + Data(plain.map { $0 ^ 0xA5 })
    }

    func open(_ sealed: Data, purpose: String, name: String, container: String?) -> Data? {
        guard sealed.starts(with: Self.marker) else { return nil }
        return Data(sealed.dropFirst(Self.marker.count).map { $0 ^ 0xA5 })
    }

    func forget(purpose: String, container: String?) { lock.withLock { forgotten.append(purpose) } }
    var forgottenPurposes: [String] { lock.withLock { forgotten } }
}

final class PrivateFilesTests: XCTestCase {
    private var root: URL!
    private var sealer: FakeSealer!

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("private-files-" + UUID().uuidString, isDirectory: true)
        sealer = FakeSealer()
        PrivateFiles.sealer = sealer
    }

    override func tearDown() {
        PrivateFiles.sealer = UnsealedFiles()
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    /// Every file under `folder` (relative paths).
    private func files(in folder: URL) -> [String] {
        (FileManager.default.subpaths(atPath: folder.path) ?? []).filter { path in
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path, isDirectory: &isDirectory)
            return !isDirectory.boolValue
        }.sorted()
    }

    private func anyFile(in folder: URL, contains text: String) -> Bool {
        files(in: folder).contains { path in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(path)) else { return false }
            return data.range(of: Data(text.utf8)) != nil
        }
    }

    func testWriteSealsAndReadOpens() throws {
        let file = root.appendingPathComponent("note.json")
        try PrivateFiles.write(Data("Ana's address".utf8), to: file, purpose: "test")
        XCTAssertEqual(files(in: root), ["note.json.sealed"])
        XCTAssertFalse(anyFile(in: root, contains: "Ana"))
        XCTAssertEqual(PrivateFiles.read(file, purpose: "test"), Data("Ana's address".utf8))
        PrivateFiles.remove(file)
        XCTAssertEqual(files(in: root), [])
    }

    func testPlaintextOfAnOlderBuildIsSealedAndShredded() throws {
        let file = root.appendingPathComponent("old.json")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("Ben, Hauptstraße 1".utf8).write(to: file)
        XCTAssertEqual(PrivateFiles.read(file, purpose: "test"), Data("Ben, Hauptstraße 1".utf8))
        XCTAssertEqual(files(in: root), ["old.json.sealed"], "the plaintext file is gone")
        XCTAssertFalse(anyFile(in: root, contains: "Ben"))
        XCTAssertEqual(PrivateFiles.read(file, purpose: "test"), Data("Ben, Hauptstraße 1".utf8))
    }

    func testASealedFileThatDoesNotOpenIsRemoved() throws {
        let file = root.appendingPathComponent("broken.json")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("not sealed".utf8).write(to: PrivateFiles.sealedURL(file))
        XCTAssertNil(PrivateFiles.read(file, purpose: "test"))
        XCTAssertEqual(files(in: root), [])
    }

    func testPrivatePrefsMoveOldDefaultsIntoTheSealedFile() throws {
        let suite = "private-prefs-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["p1": "Carla"], forKey: "knownNames")
        defaults.set(Data("booked".utf8), forKey: "socialhub-birthday-booked")
        defaults.set(true, forKey: "voice-tap-hint-seen")
        let file = root.appendingPathComponent("private-prefs.plist")

        let prefs = PrivatePrefs(file: file, migrateFrom: defaults)
        XCTAssertEqual(prefs.dictionary(forKey: "knownNames") as? [String: String], ["p1": "Carla"])
        XCTAssertEqual(prefs.data(forKey: "socialhub-birthday-booked"), Data("booked".utf8))
        XCTAssertNil(defaults.object(forKey: "knownNames"))
        XCTAssertNil(defaults.object(forKey: "socialhub-birthday-booked"))
        XCTAssertTrue(defaults.bool(forKey: "voice-tap-hint-seen"), "pure preferences stay")
        XCTAssertEqual(files(in: root), ["private-prefs.plist.sealed"])
        XCTAssertFalse(anyFile(in: root, contains: "Carla"))

        prefs.set("Dana", forKey: "socialhub-local-profile")
        let reopened = PrivatePrefs(file: file, migrateFrom: nil)
        XCTAssertEqual(reopened.string(forKey: "socialhub-local-profile"), "Dana")
        reopened.clear()
        XCTAssertEqual(files(in: root), [])
        XCTAssertTrue(sealer.forgottenPurposes.contains(PrivatePrefs.purpose))
    }

    func testSealedPostDraftKeepsNoPlaintextOnDisk() throws {
        let store = PostDraftStore(directory: root.appendingPathComponent("PostDraft", isDirectory: true), sealed: true)
        let item = PreparedPostMedia(kind: .image, fileExtension: "jpg", width: 4, height: 3)
        try store.files.write(Data("full-bytes".utf8), item, .full)
        try store.files.write(Data("thumb-bytes".utf8), item, .thumb)
        try store.files.write(Data("feed-bytes".utf8), item, .feed)
        try store.save(StoredPostDraft(text: "meet at Ana's", audience: "met", media: [item]))

        for text in ["meet at Ana's", "full-bytes", "thumb-bytes", "feed-bytes"] {
            XCTAssertFalse(anyFile(in: store.directory, contains: text), text)
        }
        XCTAssertTrue(files(in: store.directory).allSatisfy { $0.hasSuffix(".sealed") })

        let reopened = PostDraftStore(directory: store.directory, sealed: true)
        let loaded = try XCTUnwrap(reopened.load())
        XCTAssertEqual(loaded.text, "meet at Ana's")
        XCTAssertEqual(loaded.media.map(\.id), [item.id], "the attachment is complete")
        XCTAssertEqual(try reopened.files.data(item, .full), Data("full-bytes".utf8))
        // A file URL for players: a working copy outside the kept folder, never in it.
        let url = reopened.files.url(item, .thumb)
        XCTAssertEqual(try Data(contentsOf: url), Data("thumb-bytes".utf8))
        XCTAssertFalse(url.path.hasPrefix(store.directory.path))

        reopened.remove([item.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "the working copy goes with it")
        reopened.clear()
        XCTAssertEqual(files(in: store.directory), [])
    }

    func testAnExportWrittenToTheURLIsSealedOnCommit() throws {
        let files = PostDraftFiles(directory: root.appendingPathComponent("media", isDirectory: true), sealed: true)
        let item = PreparedPostMedia(kind: .video, fileExtension: "mp4", width: 4, height: 3)
        let output = try files.writableURL(item, .full)
        try Data("video-bytes".utf8).write(to: output)
        try files.commit(item, .full)
        XCTAssertEqual(self.files(in: files.directory), ["\(item.id)/full.mp4.sealed"])
        XCTAssertFalse(anyFile(in: files.directory, contains: "video-bytes"))
        try FileManager.default.removeItem(at: output)
        XCTAssertEqual(try files.data(item, .full), Data("video-bytes".utf8))
        files.clear()
    }

    func testPlaintextDraftOfAnOlderBuildIsSealedAtLaunch() throws {
        let directory = root.appendingPathComponent("PostDraft", isDirectory: true)
        let item = PreparedPostMedia(kind: .image, fileExtension: "jpg", width: 4, height: 3)
        let media = directory.appendingPathComponent("media/\(item.id)", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        for name in ["full.jpg", "thumb.jpg", "feed.jpg"] { try Data("old-\(name)".utf8).write(to: media.appendingPathComponent(name)) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(StoredPostDraft(text: "old draft text", audience: "met", media: [item]))
            .write(to: directory.appendingPathComponent("draft.json"))

        let store = PostDraftStore(directory: directory, sealed: true)
        store.pruneOrphans()
        XCTAssertEqual(store.load()?.text, "old draft text")
        XCTAssertTrue(files(in: directory).allSatisfy { $0.hasSuffix(".sealed") }, "\(files(in: directory))")
        XCTAssertFalse(anyFile(in: directory, contains: "old draft text"))
        XCTAssertFalse(anyFile(in: directory, contains: "old-full.jpg"))
    }

    func testUnsealedDraftsInTheTemporaryFolderKeepPlainFiles() throws {
        let store = PostDraftStore.temporary()
        defer { store.clear() }
        XCTAssertFalse(store.sealed)
        let item = PreparedPostMedia(kind: .image, fileExtension: "jpg", width: 4, height: 3)
        try store.files.write(Data("x".utf8), item, .full)
        XCTAssertEqual(store.files.url(item, .full).path, store.files.directory.appendingPathComponent("\(item.id)/full.jpg").path)
    }

    func testDemoStateIsSealed() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let repository = LocalFixtureRepository(fixtures: fixtures, directory: root)
        try repository.save(DemoState(fixtures: fixtures))
        var settings = DemoSettings()
        settings.palette = "ocean"
        try repository.save(settings)
        XCTAssertEqual(files(in: root), ["demo-settings.json.sealed", "demo-state.json.sealed"])
        XCTAssertFalse(anyFile(in: root, contains: "schemaVersion"))
        XCTAssertFalse(anyFile(in: root, contains: "ocean"))
        let reopened = LocalFixtureRepository(fixtures: fixtures, directory: root)
        XCTAssertEqual(reopened.loadSettings().palette, "ocean")
        XCTAssertEqual(reopened.loadState().posts.count, fixtures.posts.count)
    }

    /// Without a Keychain (an unsigned simulator build on CI) sealing throws, so a save fails and
    /// nothing is kept: the app published a post and rolled it back (23 Dec 2026). UI tests then
    /// run unsealed (SocialHubApp.init), and saving and reopening works.
    func testASaveWithoutAWorkingSealerFailsAndUnsealedUITestFilesRoundTrip() throws {
        struct NoKeychain: PrivateFileSealer {
            var seals: Bool { true }
            func seal(_ plain: Data, purpose: String, name: String, container: String?) throws -> Data {
                throw CoreError("keychain_write_failed")
            }
            func open(_ sealed: Data, purpose: String, name: String, container: String?) -> Data? { nil }
            func forget(purpose: String, container: String?) {}
        }
        let fixtures = try SocialHubKitTests.fixtures()
        var state = DemoState(fixtures: fixtures)
        state.posts.removeLast()
        PrivateFiles.sealer = NoKeychain()
        XCTAssertThrowsError(try LocalFixtureRepository(fixtures: fixtures, directory: root).save(state))
        XCTAssertEqual(LocalFixtureRepository(fixtures: fixtures, directory: root).loadState().posts.count, fixtures.posts.count)

        PrivateFiles.sealer = UnsealedFiles()
        try LocalFixtureRepository(fixtures: fixtures, directory: root).save(state)
        XCTAssertEqual(LocalFixtureRepository(fixtures: fixtures, directory: root).loadState().posts.count, fixtures.posts.count - 1)
    }

    func testPlaintextDemoStateOfAnOlderBuildIsMigrated() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var settings = DemoSettings()
        settings.palette = "ocean"
        try JSONEncoder().encode(settings).write(to: root.appendingPathComponent("demo-settings.json"))
        let repository = LocalFixtureRepository(fixtures: fixtures, directory: root)
        XCTAssertEqual(repository.loadSettings().palette, "ocean")
        XCTAssertEqual(files(in: root), ["demo-settings.json.sealed"])
    }

    func testCatchUpQueueIsSealed() throws {
        let store = CatchUpQueueStore(directory: root)
        store.save(CatchUp.Queue())
        XCTAssertEqual(files(in: root), ["catchup-queue.json.sealed"])
        store.clear()
        XCTAssertEqual(files(in: root), [])
    }

    #if canImport(CryptoKit)
    func testSharedCatchUpQueueIsSealedUnderTheSharedKeyAndMigratesPlaintext() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try encoder.encode(CatchUp.Queue()).write(to: root.appendingPathComponent("catchup-queue.json"))
        let key = Data(repeating: 7, count: 32)
        let store = CatchUpQueueStore(directory: root, sharedKey: key)
        XCTAssertEqual(store.load(), CatchUp.Queue())
        XCTAssertEqual(files(in: root), ["catchup-queue.sealed"])
        XCTAssertEqual(CatchUpQueueStore(directory: root, sharedKey: key).load(), CatchUp.Queue())
        XCTAssertEqual(CatchUpQueueStore(directory: root, sharedKey: Data(repeating: 8, count: 32)).load(), CatchUp.Queue(),
                       "another key opens nothing (and removes the file)")
        XCTAssertEqual(files(in: root), [])
    }
    #endif

    @MainActor
    func testStickersAreSealed() async throws {
        let store = LocalStickerStore(directory: root)
        let pack = try await store.createPack("Ana's pack", source: nil)
        let sticker = try await store.addSticker(pack.id, PreparedSticker(main: StickerPartData(data: Data("sticker-art".utf8), width: 512, height: 512), format: .png), emoji: "🙂")
        XCTAssertTrue(files(in: root).allSatisfy { $0.hasSuffix(".sealed") })
        XCTAssertFalse(anyFile(in: root, contains: "Ana's pack"))
        XCTAssertFalse(anyFile(in: root, contains: "sticker-art"))
        let reopened = LocalStickerStore(directory: root)
        let packs = try await reopened.load()
        XCTAssertEqual(packs.map(\.title), ["Ana's pack"])
        let bytes = try await reopened.bytes(sticker.id, part: .main)
        XCTAssertEqual(bytes, Data("sticker-art".utf8))
        reopened.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}
