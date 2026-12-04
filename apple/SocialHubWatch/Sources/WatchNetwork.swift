import Foundation
import SocialHubCore

/// Apple's HTTPS transport can use the watch's Wi-Fi or cellular connection. The C callback only
/// waits on the Rust worker queue and never blocks the SwiftUI main actor.
final class WatchNetwork: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private static let session: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false
        options.urlCache = nil
        options.timeoutIntervalForRequest = 15
        options.timeoutIntervalForResource = 25
        return URLSession(configuration: options, delegate: WatchNetwork(), delegateQueue: nil)
    }()

    static let request: SHNetworkRequest = { method, address, headers, body, count, context, complete in
        guard let method, let address, let url = URL(string: String(cString: address)), url.scheme == "https",
              let headers, let fields = try? JSONDecoder().decode([String: String].self, from: Data(String(cString: headers).utf8)),
              let complete else { return }
        var request = URLRequest(url: url)
        request.httpMethod = String(cString: method)
        request.allHTTPHeaderFields = fields
        if let body { request.httpBody = Data(bytes: body, count: count) }

        let wait = DispatchSemaphore(value: 0)
        let response = Reply()
        let task = session.dataTask(with: request) { data, metadata, _ in
            defer { wait.signal() }
            guard let http = metadata as? HTTPURLResponse,
                  let data, data.count <= 16 * 1024 * 1024 else { return }
            response.status = UInt16(http.statusCode)
            response.json = http.mimeType == "application/json"
            response.data = data
        }
        task.resume()
        guard wait.wait(timeout: .now() + .seconds(30)) == .success else { task.cancel(); return }
        response.data.withUnsafeBytes { bytes in
            complete(context, response.status, response.json, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    /// Written on the URLSession queue and read after its completion signal on the core queue.
    private final class Reply: @unchecked Sendable {
        var status: UInt16 = 0
        var json = false
        var data = Data()
    }
}
