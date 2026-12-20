// File-backed encrypted uploads from the Apple share extension. Web Share Target recipients
// use the browser's normal chat upload transport (frontend/src/lib/share-delivery.ts).
import Foundation
import SocialHubKit
#if os(iOS)
import os
#endif
#if canImport(SocialHubCore)
import SocialHubCore
#endif

final class ShareBackgroundTransfer: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private static let prefix = "dev.socialhub.app.share-upload."
    private static let stageQueue = DispatchQueue(label: "dev.socialhub.app.share-stage", qos: .userInitiated)
    private let completion: (@Sendable () -> Void)?

    private init(completion: (@Sendable () -> Void)? = nil) {
        self.completion = completion
    }

    /// Stages one shared file for `chat`: the core reads a decrypted copy (complete file protection,
    /// removed right after) and writes its encrypted chunks (`<object>-<n>.sealed`) into the share's
    /// folder; they go with the folder when the app finished the share (ShareInbox.remove/purge).
    static func prepare(_ file: IncomingShareFile, for chat: String, identity: JSONValue, in folder: URL,
                        inbox: ShareInbox) async throws -> JSONValue {
        #if canImport(SocialHubCore)
        #if os(iOS)
        let available = os_proc_available_memory()
        let log = Logger(subsystem: "dev.socialhub.app", category: "Share transfer memory")
        log.info("Bytes available before share staging: \(available, privacy: .public)")
        // The small-file cleaner may briefly hold both the source and its rewritten bytes
        // alongside the crypto and transport buffers. The app can finish a pressured share.
        if available > 0 && available < 48 * 1024 * 1024 { throw CoreError("share_stage_memory") }
        defer {
            log.info("Bytes available after share staging: \(os_proc_available_memory(), privacy: .public)")
        }
        #endif
        guard !file.path.contains("/"), file.path != ".", file.path != ".." else { throw CocoaError(.fileReadInvalidFileName) }
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("share-stage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: source) }
        try inbox.openFile(file.path, in: folder, to: source)
        let args: JSONValue = [
            "identity": identity, "chat": .string(chat),
            "source": .string(source.path), "directory": .string(folder.path),
            "filename": .string(ChatFilesLogic.cleanName(file.name)), "mime": .string(file.mimeType),
        ]
        return try await withCheckedThrowingContinuation { continuation in
            stageQueue.async {
                continuation.resume(with: Result {
                    guard let reply = args.jsonText.withCString({ sh_share_stage_file($0) }) else { throw CoreError("share_stage_failed") }
                    defer { sh_string_free(reply) }
                    let envelope = try JSONValue.parse(String(cString: reply))
                    guard envelope["ok"].bool == true else { throw CoreError("share_stage_failed") }
                    return envelope["result"]
                })
            }
        }
        #else
        throw CoreError("share_stage_unavailable")
        #endif
    }

    static func enqueue(_ uploads: [JSONValue], identity: JSONValue, share id: UUID, folder: URL) {
        guard !uploads.isEmpty, let base = identity["api_url"].string, let origin = URL(string: base),
              origin.scheme == "https", let headers = identity["headers"].object,
              let session = configuration(prefix + id.uuidString.lowercased()) else { return }
        let delegate = ShareBackgroundTransfer()
        let transfer = URLSession(configuration: session, delegate: delegate, delegateQueue: nil)
        for upload in uploads {
            guard let path = upload["path"].string, path.hasPrefix("/media/"),
                  let name = upload["name"].string, !name.contains("/"),
                  let url = URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path),
                  url.host == origin.host, url.scheme == origin.scheme, url.port == origin.port else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = "PUT"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            for (key, value) in headers { request.setValue(value.string, forHTTPHeaderField: key) }
            transfer.uploadTask(with: request, fromFile: folder.appendingPathComponent(name)).resume()
        }
        transfer.finishTasksAndInvalidate()
    }

    static func shareID(for session: String) -> UUID? {
        guard session.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(session.dropFirst(prefix.count)))
    }

    #if os(iOS)
    static func reconnect(_ identifier: String, completion: @escaping @Sendable () -> Void) -> URLSession? {
        guard shareID(for: identifier) != nil, let configuration = configuration(identifier) else { return nil }
        return URLSession(configuration: configuration, delegate: ShareBackgroundTransfer(completion: completion), delegateQueue: nil)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        completion?()
    }
    #endif

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    private static func configuration(_ identifier: String) -> URLSessionConfiguration? {
        guard let container = ShareContainer.appGroup else { return nil }
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sharedContainerIdentifier = container
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        #if os(iOS)
        configuration.sessionSendsLaunchEvents = true
        #endif
        return configuration
    }
}
