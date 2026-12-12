// Web counterparts: read-aloud/model.ts and read-aloud/read-aloud.worker.ts.
import CryptoKit
import Foundation
import SocialHubKit

private final class SpeechAssetTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let hosts: Set<String> = [
        "huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co",
        "cdn-lfs-us-1.hf.co", "cas-bridge.xethub.hf.co", "us.aws.cdn.hf.co",
    ]

    private let file: FileHandle
    private let size: Int64
    private let offset: Int64
    private let report: @Sendable (Int64, Bool) -> Void
    private let finish: @Sendable (Result<Void, Error>) -> Void
    private var bytes: Int64
    private var failure: Error?
    private var lastReport = TimeInterval.zero

    init(file: FileHandle, size: Int64, offset: Int64,
         report: @escaping @Sendable (Int64, Bool) -> Void,
         finish: @escaping @Sendable (Result<Void, Error>) -> Void) {
        self.file = file
        self.size = size
        self.offset = offset
        self.report = report
        self.finish = finish
        bytes = offset
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https", Self.hosts.contains(url.host ?? ""),
              url.port == nil, url.user == nil, url.password == nil, url.fragment == nil else {
            completionHandler(nil)
            return
        }
        var redirected = URLRequest(url: url)
        if offset > 0 { redirected.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        completionHandler(redirected)
    }

    func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        report(bytes, true)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let response = response as? HTTPURLResponse else { completionHandler(.cancel); return }
        do {
            if response.statusCode == 200 {
                try file.truncate(atOffset: 0)
                try file.seek(toOffset: 0)
                bytes = 0
            } else if response.statusCode != 206 ||
                        response.value(forHTTPHeaderField: "Content-Range") != "bytes \(offset)-\(size - 1)/\(size)" {
                throw ReadAloudModel.ModelError.incomplete
            }
            report(bytes, false)
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard bytes + Int64(data.count) <= size else { throw ReadAloudModel.ModelError.incomplete }
            try file.write(contentsOf: data)
            bytes += Int64(data.count)
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastReport >= 0.15 || bytes == size {
                lastReport = now
                report(bytes, false)
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = failure ?? error {
            finish(.failure(error))
        } else if bytes == size {
            finish(.success(()))
        } else {
            finish(.failure(ReadAloudModel.ModelError.incomplete))
        }
    }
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
    private static var root: URL {
        URL.applicationSupportDirectory.appendingPathComponent("SocialHubReadAloud", isDirectory: true)
    }
    private let catalog: Catalog
    var total: Int64 { catalog.estimatedSizeBytes }

    init() throws {
        guard let url = Bundle.main.url(forResource: "Supertonic3", withExtension: "json") else { throw ModelError.unavailable }
        catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    private var directory: URL { Self.root.appendingPathComponent(catalog.revision, isDirectory: true) }
    private var staging: URL { Self.root.appendingPathComponent(catalog.revision + "-partial", isDirectory: true) }

    var installed: URL? {
        let complete = catalog.files.allSatisfy {
            Self.fileSize(directory.appendingPathComponent($0.path)) == $0.sizeBytes
        }
        return complete ? directory : nil
    }

    func download(progress: @escaping @Sendable (Int64, Bool) -> Void) async throws -> URL {
        if let installed { return installed }
        let manager = FileManager.default
        var root = Self.root
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try root.setResourceValues(attributes)

        var completed: Int64 = 0
        for file in catalog.files {
            try Task.checkCancellation()
            let destination = staging.appendingPathComponent(file.path)
            try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if Self.fileSize(destination) > file.sizeBytes { try manager.removeItem(at: destination) }
            let previous = completed
            let received = Self.fileSize(destination)
            progress(previous + received, false)
            if received < file.sizeBytes {
                try await Self.transfer(file, to: destination, offset: received) { bytes, waiting in
                    progress(previous + bytes, waiting)
                }
            }
            if try Self.digest(destination) != file.sha256 {
                try manager.removeItem(at: destination)
                throw ModelError.incomplete
            }
            completed += file.sizeBytes
        }
        try Task.checkCancellation()
        if manager.fileExists(atPath: directory.path) { try manager.removeItem(at: directory) }
        try manager.moveItem(at: staging, to: directory)
        Diagnostics.record(.model, [7, 3, UInt64(total), 4, 0, 0, 1])
        return directory
    }

    func remove() throws {
        for folder in [directory, staging] where FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private static func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    private static func transfer(_ asset: Asset, to target: URL, offset: Int64,
                                 report: @escaping @Sendable (Int64, Bool) -> Void) async throws {
        let manager = FileManager.default
        if !manager.fileExists(atPath: target.path) { _ = manager.createFile(atPath: target.path, contents: nil) }
        let file = try FileHandle(forWritingTo: target)
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(offset))
        try Task.checkCancellation()

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.allowsCellularAccess = false
        config.waitsForConnectivity = true
        // The per-task delegate receives Foundation's serialized data callbacks and writes directly
        // to the partial file. Cancelling leaves the last written byte available for a Range retry.
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let request = {
            var value = URLRequest(url: asset.url)
            if offset > 0 { value.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
            return value
        }()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let delegate = SpeechAssetTransfer(file: file, size: asset.sizeBytes, offset: offset,
                                                   report: report, finish: { continuation.resume(with: $0) })
                let task = session.dataTask(with: request)
                task.delegate = delegate
                task.resume()
            }
        } onCancel: { session.invalidateAndCancel() }
        try Task.checkCancellation()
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
