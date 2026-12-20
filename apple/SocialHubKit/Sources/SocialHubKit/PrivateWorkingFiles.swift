// A sealed folder whose files system APIs need as file URLs (players, image views, AVFoundation
// exports, transcription): post draft attachments, own post media, stickers (AGENTS.md "Private
// data at rest"; docs/legal/data-inventory.md section 1; PrivateFiles.swift).
//
// Kept: `<directory>/<relative>.sealed` (PrivateFiles: AES-GCM under the purpose's Keychain key,
// excluded from backups). Used: a plaintext working copy under the temporary folder
// `socialhub-open/<purpose>-<hash>/<relative>` with complete file protection, made on first use
// and removed with the item, by `SealedFolder.purgeTemporary()` at launch and on sign-out. A
// plaintext file an older build left at `<directory>/<relative>` is sealed and shredded on first
// use. A store in the temporary folder (tests, UI tests, one-off sends) is not sealed at all.
import Foundation

public struct PrivateWorkingFiles: Sendable, Equatable {
    /// Where the sealed files live.
    public let directory: URL
    public let purpose: String
    public let container: String?
    /// Whether files are sealed (false for folders in the temporary folder).
    public let sealed: Bool
    /// Where working copies live (`directory` itself when not sealed).
    public let workDirectory: URL

    /// `sealed: nil`: sealed unless `directory` is in the temporary folder.
    public init(directory: URL, purpose: String, container: String? = nil, sealed: Bool? = nil) {
        self.directory = directory
        self.purpose = purpose
        self.container = container
        let temporary = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        let inTemporary = directory.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(temporary)
        let seals = sealed ?? !inTemporary
        self.sealed = seals
        workDirectory = seals ? Self.temporaryRoot.appendingPathComponent("\(purpose)-\(Self.hash(directory.path))", isDirectory: true) : directory
    }

    /// The temporary folder the app's `SealedFolder.purgeTemporary()` removes.
    public static var temporaryRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("socialhub-open", isDirectory: true)
    }

    /// A stable short id of the folder (FNV-1a), so two stores of one purpose don't share copies.
    static func hash(_ text: String) -> String {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(value, radix: 36)
    }

    private func kept(_ relative: String) -> URL { directory.appendingPathComponent(relative) }
    private func working(_ relative: String) -> URL { workDirectory.appendingPathComponent(relative) }

    static var workingOptions: Data.WritingOptions {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(.completeFileProtection)
        #endif
        return options
    }

    private func prepareWorking(_ url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        DeviceFiles.excludeFromBackup(Self.temporaryRoot)
        DeviceFiles.excludeFromBackup(folder)
    }

    /// A file URL for `relative` (the working copy, decrypted now if needed). Writers that fill
    /// the URL themselves (an AVFoundation export) call `commit` afterwards.
    public func url(_ relative: String) -> URL {
        let url = working(relative)
        guard sealed, !FileManager.default.fileExists(atPath: url.path),
              let plain = PrivateFiles.read(kept(relative), purpose: purpose, container: container) else { return url }
        try? prepareWorking(url)
        try? plain.write(to: url, options: Self.workingOptions)
        return url
    }

    /// The URL to write into directly (no decrypting); call `commit` when the file is complete.
    public func writableURL(_ relative: String) throws -> URL {
        let url = working(relative)
        try prepareWorking(url)
        return url
    }

    /// Seals the working copy a system API wrote (an export, a recording).
    public func commit(_ relative: String) throws {
        guard sealed else { return }
        let plain = try Data(contentsOf: working(relative))
        try PrivateFiles.write(plain, to: kept(relative), purpose: purpose, container: container)
    }

    public func write(_ data: Data, _ relative: String) throws {
        guard sealed else {
            try prepareWorking(working(relative))
            try data.write(to: working(relative), options: PrivateFiles.writeOptions)
            return
        }
        try PrivateFiles.write(data, to: kept(relative), purpose: purpose, container: container)
        // The working copy is made again on the next `url` (never a stale one).
        try? FileManager.default.removeItem(at: working(relative))
    }

    /// The bytes: the working copy if there is one (and readable), else the sealed file.
    public func data(_ relative: String) throws -> Data {
        if let plain = try? Data(contentsOf: working(relative)) { return plain }
        guard sealed, let plain = PrivateFiles.read(kept(relative), purpose: purpose, container: container) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return plain
    }

    public func exists(_ relative: String) -> Bool {
        FileManager.default.fileExists(atPath: working(relative).path) || (sealed && PrivateFiles.exists(kept(relative)))
    }

    /// Bytes on disk (sealed size, or the working copy's).
    public func size(_ relative: String) -> Int {
        if sealed, PrivateFiles.exists(kept(relative)) { return PrivateFiles.size(kept(relative)) }
        return ((try? FileManager.default.attributesOfItem(atPath: working(relative).path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// Removes a file or a folder (`relative` may name a folder), sealed and working copies.
    public func remove(_ relative: String) {
        if sealed {
            let url = kept(relative)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                // Sealed files are removed; a plaintext file an older build left is shredded.
                for name in (try? FileManager.default.subpathsOfDirectory(atPath: url.path)) ?? [] where !name.hasSuffix(".sealed") {
                    let child = url.appendingPathComponent(name)
                    var childDirectory: ObjCBool = false
                    if FileManager.default.fileExists(atPath: child.path, isDirectory: &childDirectory), !childDirectory.boolValue {
                        PrivateFiles.shred(child)
                    }
                }
                try? FileManager.default.removeItem(at: url)
            } else {
                PrivateFiles.remove(url)
            }
        }
        try? FileManager.default.removeItem(at: working(relative))
    }

    /// Names directly in the folder (sealed or working), without `.sealed`.
    public func names() -> Set<String> {
        var names = Set((try? FileManager.default.contentsOfDirectory(atPath: workDirectory.path)) ?? [])
        if sealed {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] {
                names.insert(name.hasSuffix(".sealed") ? String(name.dropLast(".sealed".count)) : name)
            }
        }
        return names
    }

    /// Everything: sealed files (older plaintext shredded), working copies and the key.
    public func clear() {
        if sealed {
            PrivateFiles.shredPlaintext(in: directory)
            try? FileManager.default.removeItem(at: directory)
            PrivateFiles.sealer.forget(purpose: purpose, container: container)
        }
        try? FileManager.default.removeItem(at: workDirectory)
    }

    /// Seals every plaintext file an older build left in the folder (launch, in the background).
    public func migrateAll() {
        guard sealed, let paths = FileManager.default.subpaths(atPath: directory.path) else { return }
        for path in paths where !path.hasSuffix(".sealed") {
            var isDirectory: ObjCBool = false
            let url = directory.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
            PrivateFiles.migrate(url, purpose: purpose, container: container)
        }
    }
}

extension PrivateFiles {
    /// Shreds plaintext (non-`.sealed`) files in a folder before it is removed.
    public static func shredPlaintext(in directory: URL) {
        for path in FileManager.default.subpaths(atPath: directory.path) ?? [] where !path.hasSuffix(".sealed") {
            let url = directory.appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue { shred(url) }
        }
    }
}
