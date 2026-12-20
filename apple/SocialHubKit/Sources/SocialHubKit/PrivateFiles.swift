// Private files and settings the kit keeps on the device, sealed by the app (AGENTS.md "Private
// data at rest"; docs/legal/data-inventory.md section 1; app side Core/PrivateFileSealer.swift on
// top of Core/SecureStore.swift).
//
// The kit is Foundation-only (it also builds on Linux), so it cannot hold Keychain keys or
// CryptoKit: the app installs a `PrivateFileSealer` at launch (SocialHubApp.init,
// SocialHubWatchApp.init) before any store opens. Every private file the kit writes (post drafts
// and their media, the demo state, the catch-up queue, the private settings below) goes through
// `PrivateFiles`: sealed bytes at `<file>.sealed`, Data Protection on iOS/watchOS, the folder
// excluded from backups. A plaintext file an older build left at `<file>` is read once, sealed
// and shredded (`migrate`).
import Foundation

/// Seals and opens one file's bytes (AES-GCM under a Keychain key per `purpose` in the app).
public protocol PrivateFileSealer: Sendable {
    /// Whether the bytes are really sealed (false only for the kit's default, tests and Linux).
    var seals: Bool { get }
    func seal(_ plain: Data, purpose: String, name: String, container: String?) throws -> Data
    /// nil when the bytes don't open (tampered, or the key is gone).
    func open(_ sealed: Data, purpose: String, name: String, container: String?) -> Data?
    /// Removes the purpose's key (sign-out wipe, account removed).
    func forget(purpose: String, container: String?)
}

/// Kit default before the app installs its sealer: bytes stay as they are. Only Linux tools and
/// kit tests run with it; the apps always install the Keychain sealer first.
public struct UnsealedFiles: PrivateFileSealer {
    public init() {}
    public var seals: Bool { false }
    public func seal(_ plain: Data, purpose: String, name: String, container: String?) throws -> Data { plain }
    public func open(_ sealed: Data, purpose: String, name: String, container: String?) -> Data? { sealed }
    public func forget(purpose: String, container: String?) {}
}

public enum PrivateFiles {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var installed: PrivateFileSealer = UnsealedFiles()

    /// The app's sealer (installed once at launch; tests install a fake one).
    public static var sealer: PrivateFileSealer {
        get { lock.withLock { installed } }
        set { lock.withLock { installed = newValue } }
    }

    /// Where the sealed bytes of `file` live.
    public static func sealedURL(_ file: URL) -> URL { file.appendingPathExtension("sealed") }

    static var writeOptions: Data.WritingOptions {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        // Readable after the first unlock: a post can finish uploading while the phone is locked.
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        return options
    }

    /// Seals `plain` to `<file>.sealed` (folder created, excluded from backups) and removes a
    /// plaintext copy at `file` if one is there.
    public static func write(_ plain: Data, to file: URL, purpose: String, container: String? = nil) throws {
        let sealed = try sealer.seal(plain, purpose: purpose, name: file.lastPathComponent, container: container)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        DeviceFiles.excludeFromBackup(folder)
        try sealed.write(to: sealedURL(file), options: writeOptions)
        if FileManager.default.fileExists(atPath: file.path) { shred(file) }
    }

    /// The plain bytes of `file`: from `<file>.sealed`, or once from a plaintext file an older build
    /// wrote there (then sealed and shredded). A sealed file that doesn't open is removed.
    public static func read(_ file: URL, purpose: String, container: String? = nil) -> Data? {
        let sealedFile = sealedURL(file)
        if let sealed = try? Data(contentsOf: sealedFile) {
            if let plain = sealer.open(sealed, purpose: purpose, name: file.lastPathComponent, container: container) { return plain }
            try? FileManager.default.removeItem(at: sealedFile)
            return nil
        }
        return migrate(file, purpose: purpose, container: container)
    }

    /// An older build's plaintext file: sealed in place and shredded; returns its bytes.
    @discardableResult
    public static func migrate(_ file: URL, purpose: String, container: String? = nil) -> Data? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let plain = try? Data(contentsOf: file) else { return nil }
        try? write(plain, to: file, purpose: purpose, container: container)
        return plain
    }

    public static func exists(_ file: URL) -> Bool {
        FileManager.default.fileExists(atPath: sealedURL(file).path) || FileManager.default.fileExists(atPath: file.path)
    }

    /// Removes the sealed file and any plaintext copy.
    public static func remove(_ file: URL) {
        try? FileManager.default.removeItem(at: sealedURL(file))
        if FileManager.default.fileExists(atPath: file.path) { shred(file) }
    }

    /// Size of the sealed file (or the plaintext one), for storage totals.
    public static func size(_ file: URL) -> Int {
        for url in [sealedURL(file), file] {
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber { return size.intValue }
        }
        return 0
    }

    /// Securely removes a plaintext file or folder: overwrites the bytes with random data first
    /// (best effort; flash may keep old blocks, which Data Protection or FileVault covers), then
    /// deletes it. Twin of the app's `SecureStore.shred`.
    public static func shred(_ url: URL) {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        if isDirectory.boolValue {
            for child in (try? manager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] { shred(child) }
        } else if let handle = try? FileHandle(forWritingTo: url) {
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toOffset: 0)
            var left = size
            while left > 0 {
                let chunk = Int(min(left, 1 << 20))
                handle.write(Data((0..<chunk).map { _ in UInt8.random(in: 0...255) }))
                left -= UInt64(chunk)
            }
            try? handle.synchronize()
            try? handle.close()
        }
        try? manager.removeItem(at: url)
    }
}

/// Private settings (names, places, ids of people, events and chats, transcripts) in one sealed
/// file instead of UserDefaults (`SocialHub/private-prefs.plist.sealed`, purpose `private-prefs`).
/// Loaded on first use, kept in memory, written through on every change. Pure preferences
/// (appearance, switches, seen hints) stay in UserDefaults.
///
/// Values are property-list values, like UserDefaults (String, Data, Bool, numbers, Date, arrays
/// and dictionaries of them).
public final class PrivatePrefs: @unchecked Sendable {
    public static let purpose = "private-prefs"
    /// The legacy container's store (today's single-account paths).
    public static let shared = PrivatePrefs(file: PrivatePrefs.defaultFile(container: nil), container: nil)

    /// Old UserDefaults keys moved here on first load (exact keys and key prefixes).
    public static let migratedKeys: [String] = [
        "socialhub-local-profile", "socialhub.ownLocation.v1", "socialhub-blocked-people", "knownNames",
        "joinedListings", "interestedEvents", "calendarAdded", "calendarEntries", "socialhub.directory.remembered",
        "demo-transcripts", "voice-transcription-notices", "conferenceChangesSeen",
        "socialhub-photo-question-booked", "socialhub-photo-question-notified",
        "socialhub-demo-checkin-settings", "socialhub-checkin-dismissed", "socialhub-checkin-activity-started",
        "socialhub-checkin-saved-spaces", "socialhub-checkin-settings",
    ]
    public static let migratedPrefixes: [String] = ["socialhub-catch-up-", "socialhub-birthday-"]

    public static func defaultFile(container: String?) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var root = base.appendingPathComponent("SocialHub", isDirectory: true)
        if let container, !container.isEmpty {
            root = root.appendingPathComponent("containers", isDirectory: true).appendingPathComponent(container, isDirectory: true)
        }
        return root.appendingPathComponent("private-prefs.plist")
    }

    public let file: URL
    public let container: String?
    private let migrateFrom: UserDefaults?
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    private var loaded = false

    /// `migrateFrom`: the defaults whose old private keys move here on first load (nil: none).
    public init(file: URL, container: String? = nil, migrateFrom: UserDefaults? = .standard) {
        self.file = file
        self.container = container
        self.migrateFrom = migrateFrom
    }

    private static let scratchLock = NSLock()
    nonisolated(unsafe) private static var scratch: [ObjectIdentifier: PrivatePrefs] = [:]

    /// The private settings that go with `defaults`: the shared store for `.standard`, otherwise
    /// one scratch store per defaults suite (tests, previews), in the temporary folder.
    public static func `for`(_ defaults: UserDefaults) -> PrivatePrefs {
        if defaults === UserDefaults.standard { return shared }
        return scratchLock.withLock {
            if let made = scratch[ObjectIdentifier(defaults)] { return made }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("private-prefs-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("private-prefs.plist")
            let made = PrivatePrefs(file: file, migrateFrom: defaults)
            scratch[ObjectIdentifier(defaults)] = made
            return made
        }
    }

    /// Every value, for the data export (DeviceWipe.defaultsSnapshot).
    public func dictionaryRepresentation() -> [String: Any] { lock.withLock { loadIfNeeded(); return values } }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = PrivateFiles.read(file, purpose: Self.purpose, container: container),
           let saved = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            values = saved
        }
        guard let defaults = migrateFrom else { return }
        var moved: [String] = []
        for (key, value) in defaults.dictionaryRepresentation()
        where Self.migratedKeys.contains(key) || Self.migratedPrefixes.contains(where: key.hasPrefix) {
            if values[key] == nil { values[key] = value }
            moved.append(key)
        }
        guard !moved.isEmpty else { return }
        if persist() { for key in moved { defaults.removeObject(forKey: key) } }
    }

    @discardableResult
    private func persist() -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) else { return false }
        return (try? PrivateFiles.write(data, to: file, purpose: Self.purpose, container: container)) != nil
    }

    /// Reads the file now (launch), so later reads don't touch the disk.
    public func load() { lock.withLock { loadIfNeeded() } }

    public func object(forKey key: String) -> Any? { lock.withLock { loadIfNeeded(); return values[key] } }
    public func string(forKey key: String) -> String? { object(forKey: key) as? String }
    public func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    public func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }
    public func array(forKey key: String) -> [Any]? { object(forKey: key) as? [Any] }
    public func dictionary(forKey key: String) -> [String: Any]? { object(forKey: key) as? [String: Any] }
    public func bool(forKey key: String) -> Bool { (object(forKey: key) as? NSNumber)?.boolValue ?? false }
    public func double(forKey key: String) -> Double { (object(forKey: key) as? NSNumber)?.doubleValue ?? 0 }
    public func integer(forKey key: String) -> Int { (object(forKey: key) as? NSNumber)?.intValue ?? 0 }

    /// Sets (nil removes) a property-list value and writes the sealed file.
    public func set(_ value: Any?, forKey key: String) {
        lock.withLock {
            loadIfNeeded()
            if let value { values[key] = value } else { values[key] = nil }
            persist()
        }
    }

    public func removeObject(forKey key: String) { set(nil, forKey: key) }

    /// Every key (the data export lists them).
    public func keys() -> [String] { lock.withLock { loadIfNeeded(); return values.keys.sorted() } }

    /// Removes keys with this prefix.
    public func removeAll(prefix: String) {
        lock.withLock {
            loadIfNeeded()
            let gone = values.keys.filter { $0.hasPrefix(prefix) }
            guard !gone.isEmpty else { return }
            for key in gone { values[key] = nil }
            persist()
        }
    }

    /// Sign-out wipe: the file, its key and the memory copy.
    public func clear() {
        lock.withLock {
            values = [:]
            loaded = true
            PrivateFiles.remove(file)
            PrivateFiles.sealer.forget(purpose: Self.purpose, container: container)
        }
    }
}
