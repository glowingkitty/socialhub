// Native-only speech model download. Inference has no access to this HTTP session.
import CryptoKit
import Foundation
import SocialHubKit

private final class SpeechAssetTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let report: @Sendable (Int64) -> Void
    init(_ report: @escaping @Sendable (Int64) -> Void = { _ in }) { self.report = report }

    private static let hosts: Set<String> = [
        "huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co",
        "cdn-lfs-us-1.hf.co", "cas-bridge.xethub.hf.co",
    ]

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https", Self.hosts.contains(url.host ?? ""),
              url.port == nil, url.user == nil, url.password == nil, url.fragment == nil else {
            completionHandler(nil)
            return
        }
        completionHandler(URLRequest(url: url))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        report(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

struct ReadAloudModel: Sendable {
    private struct Asset: Decodable, Sendable {
        let path: String
        let url: URL
        let sha256: String
        let sizeBytes: Int64
    }

    private struct Catalog: Decodable, Sendable {
        let revision: String
        let estimatedSizeBytes: Int64
        let files: [Asset]
    }

    enum ModelError: Error { case unavailable, incomplete }

    static let size = "401 MB"
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: SpeechAssetTransfer(), delegateQueue: nil)
    }()

    private static var root: URL {
        URL.applicationSupportDirectory.appendingPathComponent("SocialHubReadAloud", isDirectory: true)
    }

    private let catalog: Catalog

    init() throws {
        guard let url = Bundle.main.url(forResource: "Supertonic3", withExtension: "json") else { throw ModelError.unavailable }
        catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    private var directory: URL { Self.root.appendingPathComponent(catalog.revision, isDirectory: true) }

    var installed: URL? {
        let complete = catalog.files.allSatisfy {
            let item = directory.appendingPathComponent($0.path)
            return (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) == $0.sizeBytes
        }
        return complete ? directory : nil
    }

    func download(progress: @escaping @Sendable (Double) async -> Void) async throws -> URL {
        if let installed { return installed }
        let manager = FileManager.default
        var root = Self.root
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try root.setResourceValues(attributes)

        let staging = root.appendingPathComponent("install-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: staging) }
        var completed: Int64 = 0
        for file in catalog.files {
            try Task.checkCancellation()
            let previous = completed
            let total = catalog.estimatedSizeBytes
            let transfer = SpeechAssetTransfer { received in
                Task { await progress(Double(previous + min(file.sizeBytes, received)) / Double(total)) }
            }
            let (temporary, response) = try await Self.session.download(for: URLRequest(url: file.url), delegate: transfer)
            defer { try? manager.removeItem(at: temporary) }
            let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  size.map(Int64.init) == file.sizeBytes,
                  try Self.digest(temporary) == file.sha256 else { throw ModelError.incomplete }
            let destination = staging.appendingPathComponent(file.path)
            try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.moveItem(at: temporary, to: destination)
            completed += file.sizeBytes
            await progress(Double(completed) / Double(catalog.estimatedSizeBytes))
        }
        try Task.checkCancellation()
        if manager.fileExists(atPath: directory.path) { try manager.removeItem(at: directory) }
        try manager.moveItem(at: staging, to: directory)
        Diagnostics.record(.model, [7, 3, UInt64(catalog.estimatedSizeBytes), 4, 0, 0, 1])
        return directory
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private static func digest(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let chunk = try file.read(upToCount: 1 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
