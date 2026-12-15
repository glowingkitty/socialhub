import CryptoKit
import Foundation

private final class OfflineModelAssetTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private static let hosts: Set<String> = [
        "huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co",
        "cdn-lfs-us-1.hf.co", "cas-bridge.xethub.hf.co", "us.aws.cdn.hf.co",
    ]

    static func permits(_ url: URL) -> Bool {
        url.scheme == "https" && hosts.contains(url.host ?? "") && url.port == nil &&
            url.user == nil && url.password == nil && url.fragment == nil
    }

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
        guard let url = request.url, Self.permits(url) else {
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
                throw OfflineModelAsset.TransferError.incomplete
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
            guard bytes + Int64(data.count) <= size else { throw OfflineModelAsset.TransferError.incomplete }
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
            finish(.failure(OfflineModelAsset.TransferError.incomplete))
        }
    }
}

/// A pinned, content-addressed asset. Only the download URL and optional byte offset go on the wire.
struct OfflineModelAsset: Decodable, Sendable {
    let path: String
    let url: URL
    let sha256: String
    let sizeBytes: Int64

    enum TransferError: Error { case incomplete, untrustedSource }

    static func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    func transfer(to target: URL, offset: Int64, unmetered: Bool,
                  report: @escaping @Sendable (Int64, Bool) -> Void) async throws {
        guard OfflineModelAssetTransfer.permits(url) else { throw TransferError.untrustedSource }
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
        config.allowsExpensiveNetworkAccess = !unmetered
        config.allowsConstrainedNetworkAccess = !unmetered
        config.waitsForConnectivity = true
        // The per-task delegate receives Foundation's serialized data callbacks and writes directly
        // to the partial file. Cancelling leaves the last written byte available for a Range retry.
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let request = {
            var value = URLRequest(url: url)
            if offset > 0 { value.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
            return value
        }()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let delegate = OfflineModelAssetTransfer(file: file, size: sizeBytes, offset: offset,
                                                   report: report, finish: { continuation.resume(with: $0) })
                let task = session.dataTask(with: request)
                task.delegate = delegate
                task.resume()
            }
        } onCancel: { session.invalidateAndCancel() }
        try Task.checkCancellation()
    }

    static func digest(_ url: URL) throws -> String {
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
