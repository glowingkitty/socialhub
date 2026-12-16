// The summary model's background transfer (docs/specs/live-activities.md): the system keeps it
// going while the app is suspended or closed by the system, waits out network loss and wakes the
// app when the file is there. Only the pinned download URL (and the system's resume data) is used.
import Foundation

final class ModelBackgroundDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let identifier = "dev.socialhub.app.model-download"
    static let shared = ModelBackgroundDownload()

    enum Event: Sendable {
        /// `path` is the asset's path under `folder`.
        case progress(path: String, bytes: Int64)
        case waiting(path: String)
        /// The whole file is at its `.partial` place, not yet verified.
        case received(path: String)
        /// The transfer ended without the file; resume data, if any, was saved.
        case failed(path: String, cancelledBySystem: Bool)
    }

    let folder = URL.applicationSupportDirectory.appending(path: "SocialHubSummaries", directoryHint: .isDirectory)
    private let lock = NSLock()
    private var handler: (@MainActor (Event) -> Void)?
    private var completion: (@MainActor () -> Void)?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.allowsCellularAccess = false
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return URLSession(configuration: config, delegate: self, delegateQueue: queue)
    }()

    /// Set the listener first: creating the session delivers what happened while the app was away.
    func connect(_ handler: @escaping @MainActor (Event) -> Void) {
        lock.withLock { self.handler = handler }
        _ = session
    }

    /// The system's completion handler for a background launch, called once everything is handled.
    func setCompletion(_ completion: @escaping @MainActor () -> Void) {
        lock.withLock { self.completion = completion }
    }

    func takeCompletion() -> (@MainActor () -> Void)? {
        lock.withLock { defer { completion = nil }; return completion }
    }

    func partial(_ path: String) -> URL { folder.appending(path: path).appendingPathExtension("partial") }
    private func resumeFile(_ path: String) -> URL { folder.appending(path: path).appendingPathExtension("resume") }

    func hasResumeData(_ path: String) -> Bool { FileManager.default.fileExists(atPath: resumeFile(path).path) }

    func discard(_ path: String) {
        for url in [partial(path), resumeFile(path)] { try? FileManager.default.removeItem(at: url) }
    }

    func running(_ path: String) async -> Bool {
        await session.allTasks.contains { $0.taskDescription == path && $0.state != .canceling && $0.state != .completed }
    }

    func start(path: String, url: URL) {
        let file = resumeFile(path)
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: file) {
            try? FileManager.default.removeItem(at: file)
            task = session.downloadTask(withResumeData: data)
        } else {
            task = session.downloadTask(with: url)
        }
        task.taskDescription = path
        task.resume()
    }

    /// Stop, keeping what arrived for the next try.
    func cancel(_ path: String) {
        session.getAllTasks { tasks in
            for case let task as URLSessionDownloadTask in tasks where task.taskDescription == path {
                task.cancel(byProducingResumeData: { [weak self] data in self?.save(data, path) })
            }
        }
    }

    /// Gives up every transfer but `path` (a model the app no longer offers), keeping nothing.
    func cancelOthers(than path: String) {
        session.getAllTasks { tasks in
            for task in tasks where task.taskDescription != path { task.cancel() }
        }
    }

    private func save(_ resumeData: Data?, _ path: String) {
        guard let resumeData else { return }
        try? FileManager.default.createDirectory(at: resumeFile(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try? resumeData.write(to: resumeFile(path), options: .atomic)
    }

    private func send(_ event: Event) {
        let handler = lock.withLock { self.handler }
        DispatchQueue.main.async { MainActor.assumeIsolated { handler?(event) } }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let path = downloadTask.taskDescription else { return }
        send(.progress(path: path, bytes: totalBytesWritten))
    }

    func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        if let path = task.taskDescription { send(.waiting(path: path)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let path = downloadTask.taskDescription else { return }
        // Background sessions follow redirects themselves; the pinned checksum decides what is kept.
        let response = downloadTask.response as? HTTPURLResponse
        guard response?.statusCode == 200 || response?.statusCode == 206,
              downloadTask.currentRequest?.url?.scheme == "https" else {
            send(.failed(path: path, cancelledBySystem: false))
            return
        }
        // The system deletes `location` when this returns. Moves within the container are atomic.
        let target = partial(path)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: location, to: target)
            send(.received(path: path))
        } catch {
            send(.failed(path: path, cancelledBySystem: false))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let path = task.taskDescription, let error = error as NSError? else { return }
        save(error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, path)
        let cancelledBySystem = error.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil
        // Our own cancel: nothing failed, and a new request may already be running.
        if error.code == NSURLErrorCancelled, !cancelledBySystem { return }
        send(.failed(path: path, cancelledBySystem: cancelledBySystem))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        // Queued after the events above; the store calls the completion when verifying is done.
        DispatchQueue.main.async { MainActor.assumeIsolated { SummaryModelStore.shared.backgroundEventsFinished() } }
    }
}
