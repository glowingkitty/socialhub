// The durable hand-off between the extension and the app (docs/specs/share-extension.md).
// The share key seals requests, chat pictures and the temporary upload authorization snapshot.
// The app's live Rust core sends chat messages and acknowledges completed recipients.
import Foundation
#if canImport(CryptoKit)
import CryptoKit
import Darwin

/// A process-death-safe lease on a single queued share. The extension releases it after
/// staging and the app releases it after recording the outcome.
public final class ShareInboxLease {
    private var fd: Int32?
    fileprivate init(_ fd: Int32) { self.fd = fd }
    public func release() {
        guard let fd else { return }
        self.fd = nil
        Darwin.close(fd)
    }
    deinit { release() }
}

public struct ShareAccess: Codable, Equatable, Sendable {
    public var accountID: String
    public var guest: Bool
    public var publishingAllowed: Bool?
    /// Guests send files only where the plans allow it.
    public var sendsFiles: Bool?

    public init(accountID: String, guest: Bool, publishingAllowed: Bool?, sendsFiles: Bool? = nil) {
        self.accountID = accountID
        self.guest = guest
        self.publishingAllowed = publishingAllowed
        self.sendsFiles = sendsFiles
    }
}

public struct ShareInbox: Sendable {
    public let directory: URL
    private let key: SymmetricKey

    public init(directory: URL, shareKey: Data) {
        self.directory = directory
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: shareKey),
                                     info: Data("socialhub-share-inbox-v1".utf8), outputByteCount: 32)
    }

    private static let manifest = "request.sealed"
    private static let targets = "targets.sealed"
    private static let access = "access.sealed"
    private static let transferIdentity = "transfer-identity.sealed"

    /// The folder of one share (its manifest and its files).
    public func folder(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
    }

    /// Absolute location of a share's file.
    public func url(of file: IncomingShareFile, in id: UUID) -> URL? {
        // Relative paths only, inside the share's folder.
        guard !file.path.isEmpty, !file.path.hasPrefix("/"), !file.path.split(separator: "/").contains("..") else { return nil }
        return folder(id).appendingPathComponent(file.path)
    }

    /// Creates the share's folder (before the extension copies files into it).
    @discardableResult
    public func prepare(_ id: UUID) throws -> URL {
        try ensure(directory)
        let folder = folder(id)
        try ensure(folder)
        return folder
    }

    public func lease(_ id: UUID) throws -> ShareInboxLease? {
        let path = folder(id).appendingPathComponent("delivery.lock").path
        let flags = O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK
        let fd = Darwin.open(path, flags, mode_t(0o600))
        guard fd >= 0 else {
            if errno == EWOULDBLOCK { return nil }
            throw CocoaError(.fileWriteUnknown)
        }
        return ShareInboxLease(fd)
    }

    public func write(_ request: ShareRequest) throws {
        try prepare(request.id)
        try seal(JSONEncoder().encode(request), to: folder(request.id).appendingPathComponent(Self.manifest),
                 context: request.id.uuidString.lowercased())
    }

    public func read(_ id: UUID) -> ShareRequest? {
        guard let plain = open(folder(id).appendingPathComponent(Self.manifest), context: id.uuidString.lowercased()),
              let request = try? JSONDecoder().decode(ShareRequest.self, from: plain), request.id == id else { return nil }
        return request
    }

    /// Finished shares waiting for the app, oldest first.
    public func pending() -> [ShareRequest] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { UUID(uuidString: $0.lastPathComponent).flatMap(read) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
    }

    /// Drops expired shares and folders without a readable manifest that are older than a day
    /// (an extension that was closed mid-copy). Returns the removed ids.
    @discardableResult
    public func purge(now: Date = Date()) -> [UUID] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        var removed: [UUID] = []
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
            if let request = read(id) {
                guard request.expired(at: now) else { continue }
            } else {
                let created = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
                guard now.timeIntervalSince(created) > ShareRequest.lifetime else { continue }
            }
            remove(id)
            removed.append(id)
        }
        return removed
    }

    /// Everything, on sign-out.
    public func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Chats for the extension

    public func writeTargets(_ targets: [ShareTarget]) throws {
        try ensure(directory)
        try seal(JSONEncoder().encode(targets), to: directory.appendingPathComponent(Self.targets), context: "targets")
    }

    public func readTargets() -> [ShareTarget] {
        guard let plain = open(directory.appendingPathComponent(Self.targets), context: "targets") else { return [] }
        return (try? JSONDecoder().decode([ShareTarget].self, from: plain)) ?? []
    }

    public func writeAccess(_ access: ShareAccess?) throws {
        let file = directory.appendingPathComponent(Self.access)
        guard let access else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        try ensure(directory)
        try seal(JSONEncoder().encode(access), to: file, context: Self.access)
    }

    public func readAccess() -> ShareAccess? {
        guard let plain = open(directory.appendingPathComponent(Self.access), context: Self.access) else { return nil }
        return try? JSONDecoder().decode(ShareAccess.self, from: plain)
    }

    public func writeTransferIdentity(_ identity: JSONValue?) throws {
        let file = directory.appendingPathComponent(Self.transferIdentity)
        guard let identity else {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            return
        }
        try ensure(directory)
        let record: JSONValue = ["identity": identity, "expires": .number(Date().addingTimeInterval(30 * 60).timeIntervalSince1970)]
        try seal(JSONEncoder().encode(record), to: file, context: Self.transferIdentity)
    }

    public func readTransferIdentity() -> JSONValue? {
        guard let plain = open(directory.appendingPathComponent(Self.transferIdentity), context: Self.transferIdentity),
              let record = try? JSONDecoder().decode(JSONValue.self, from: plain),
              let expires = record["expires"].double, expires > Date().timeIntervalSince1970 else { return nil }
        return record["identity"]
    }

    // MARK: Files

    /// Shared files are sealed under the share key in 1 MiB records, so the extension never holds a
    /// whole file in memory (docs/legal/data-inventory.md section 1, App Group ShareInbox). Each
    /// record is `[4-byte big-endian length][AES-GCM combined box]`, bound to the share folder, the
    /// file's path, the record's index and whether it is the last one (no reordering or cutting).
    public static let fileRecord = 1 << 20

    public static func sealedName(_ path: String) -> String { path + ".sealed" }

    private static func validPath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
    }

    private func recordContext(_ folder: URL, _ path: String, _ index: Int, last: Bool) -> Data {
        Data("share-file:\(folder.lastPathComponent):\(path):\(index):\(last ? 1 : 0)".utf8)
    }

    /// Seals `source` into the share folder as `<path>.sealed`, streaming.
    public func sealFile(from source: URL, path: String, in folder: URL) throws {
        guard Self.validPath(path) else { throw CocoaError(.fileWriteInvalidFileName) }
        let target = folder.appendingPathComponent(Self.sealedName(path))
        try? FileManager.default.removeItem(at: target)
        #if os(iOS) || os(watchOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        #else
        let attributes: [FileAttributeKey: Any] = [:]
        #endif
        guard FileManager.default.createFile(atPath: target.path, contents: nil, attributes: attributes) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let input = try FileHandle(forReadingFrom: source)
            defer { try? input.close() }
            let output = try FileHandle(forWritingTo: target)
            defer { try? output.close() }
            var index = 0
            var chunk = try input.read(upToCount: Self.fileRecord) ?? Data()
            while true {
                let next = chunk.count < Self.fileRecord ? Data() : (try input.read(upToCount: Self.fileRecord) ?? Data())
                let last = next.isEmpty
                guard let combined = try AES.GCM.seal(chunk, using: key,
                                                      authenticating: recordContext(folder, path, index, last: last)).combined else {
                    throw CocoaError(.fileWriteUnknown)
                }
                var length = UInt32(combined.count).bigEndian
                try output.write(contentsOf: Data(bytes: &length, count: 4))
                try output.write(contentsOf: combined)
                if last { break }
                chunk = next
                index += 1
            }
            try output.synchronize()
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    /// Seals bytes already in memory (small files, a recorded voice message).
    public func sealFile(_ data: Data, path: String, in folder: URL) throws {
        let staging = folder.appendingPathComponent(".\(UUID().uuidString).plain")
        // Never left on disk: the plain copy exists only while it is sealed.
        defer { try? FileManager.default.removeItem(at: staging) }
        #if os(iOS) || os(watchOS)
        try data.write(to: staging, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: staging, options: .atomic)
        #endif
        try sealFile(from: staging, path: path, in: folder)
    }

    /// Opens `<path>.sealed` record by record; `body` gets each plain record in order.
    private func openRecords(_ path: String, in folder: URL, _ body: (Data) throws -> Void) throws {
        let file = folder.appendingPathComponent(Self.sealedName(path))
        let size = ((try FileManager.default.attributesOfItem(atPath: file.path))[.size] as? NSNumber)?.uint64Value ?? 0
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var offset: UInt64 = 0
        var index = 0
        while offset < size {
            guard let head = try input.read(upToCount: 4), head.count == 4 else { throw CocoaError(.fileReadCorruptFile) }
            let length = head.reduce(0) { ($0 << 8) | UInt64($1) }
            guard length >= 28, length <= UInt64(Self.fileRecord + 28),
                  let combined = try input.read(upToCount: Int(length)), combined.count == Int(length) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            offset += 4 + length
            let box = try AES.GCM.SealedBox(combined: combined)
            try body(try AES.GCM.open(box, using: key, authenticating: recordContext(folder, path, index, last: offset >= size)))
            index += 1
        }
        guard index > 0 else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// The shared file's bytes: sealed, or (a share an older build queued, at most a day old) the
    /// plain file it left. nil when it is missing or doesn't open.
    public func fileData(_ path: String, in folder: URL) -> Data? {
        guard Self.validPath(path) else { return nil }
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.sealedName(path)).path) {
            var plain = Data()
            do { try openRecords(path, in: folder) { plain.append($0) } } catch { return nil }
            return plain
        }
        return try? Data(contentsOf: folder.appendingPathComponent(path), options: .mappedIfSafe)
    }

    /// Decrypts the shared file to `destination` (complete file protection), streaming. The caller
    /// removes it after use.
    public func openFile(_ path: String, in folder: URL, to destination: URL) throws {
        guard Self.validPath(path) else { throw CocoaError(.fileReadInvalidFileName) }
        try? FileManager.default.removeItem(at: destination)
        let sealed = folder.appendingPathComponent(Self.sealedName(path))
        guard FileManager.default.fileExists(atPath: sealed.path) else {
            try FileManager.default.copyItem(at: folder.appendingPathComponent(path), to: destination)
            return
        }
        #if os(iOS) || os(watchOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        #else
        let attributes: [FileAttributeKey: Any] = [:]
        #endif
        guard FileManager.default.createFile(atPath: destination.path, contents: nil, attributes: attributes) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            try openRecords(path, in: folder) { try output.write(contentsOf: $0) }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    public func hasFile(_ path: String, in folder: URL) -> Bool {
        Self.validPath(path) && (FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.sealedName(path)).path)
            || FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path))
    }

    /// Runs `body` with a readable file URL for a system API that needs one (PDF and image
    /// previews, the core's staging, the voice message's duration): a decrypted temporary copy
    /// (complete file protection) removed right after, or the plain file when `inbox` is nil (the
    /// in-app sheet's UI test fixtures) or an older build left one.
    public static func withReadableFile<T>(_ inbox: ShareInbox?, path: String, in folder: URL,
                                           _ body: (URL) throws -> T) throws -> T {
        guard validPath(path) else { throw CocoaError(.fileReadInvalidFileName) }
        let sealed = folder.appendingPathComponent(sealedName(path))
        guard let inbox, FileManager.default.fileExists(atPath: sealed.path) else {
            return try body(folder.appendingPathComponent(path))
        }
        let ext = (path as NSString).pathExtension
        var copy = FileManager.default.temporaryDirectory.appendingPathComponent("share-open-\(UUID().uuidString)")
        if !ext.isEmpty { copy.appendPathExtension(ext) }
        defer { try? FileManager.default.removeItem(at: copy) }
        try inbox.openFile(path, in: folder, to: copy)
        return try body(copy)
    }

    /// The bytes with or without an inbox (see `withReadableFile`).
    public static func fileData(_ inbox: ShareInbox?, path: String, in folder: URL) -> Data? {
        if let inbox { return inbox.fileData(path, in: folder) }
        guard validPath(path) else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent(path), options: .mappedIfSafe)
    }

    private func ensure(_ folder: URL) throws {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        var copy = folder
        try copy.setResourceValues(resources)
    }

    private func seal(_ plain: Data, to file: URL, context: String) throws {
        let box = try AES.GCM.seal(plain, using: key, authenticating: Data(context.utf8))
        guard let encrypted = box.combined else { throw CocoaError(.fileWriteUnknown) }
        #if os(iOS)
        try encrypted.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try encrypted.write(to: file, options: .atomic)
        #endif
    }

    private func open(_ file: URL, context: String) -> Data? {
        guard let data = try? Data(contentsOf: file), let box = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: Data(context.utf8))
    }
}
#endif
