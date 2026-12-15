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

    public init(accountID: String, guest: Bool, publishingAllowed: Bool?) {
        self.accountID = accountID
        self.guest = guest
        self.publishingAllowed = publishingAllowed
    }
}

public struct ShareInbox {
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
        let fd = Darwin.open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        guard Darwin.flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            Darwin.close(fd)
            if busy { return nil }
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
