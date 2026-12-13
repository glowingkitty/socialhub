// Web counterparts: frontend/src/lib/private-photo/check.worker.ts and network.ts.
import CryptoKit
import Face
import Foundation
import Moderator
import SocialHubKit

/// The SDK's licensed default HTTP transport uses URLSession.shared. Inspect its requests
/// before handing them to an isolated session with cookies and redirects disabled.
final class DesertAntPhotoLicenseProtocol: URLProtocol, @unchecked Sendable {
    private static let handled = "SocialHubDesertAntLicenceChecked"
    private var transfer: Task<Void, Never>?

    override class func canInit(with request: URLRequest) -> Bool {
        property(forKey: handled, in: request) == nil && DesertAntPhotoNetwork.handles(request)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = DesertAntSetup.apiKey
        let app = Bundle.main.bundleIdentifier ?? ""
        let token = UserDefaults.standard.string(forKey: "ai.desertant.license.\(key.isEmpty ? app : key)")
            .flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }?["token"] as? String
        #if os(macOS)
        let platform = "server"
        #else
        let platform = "ios"
        #endif
        guard let checked = DesertAntPhotoNetwork.licenseRequest(
            request, app: app, platform: platform, key: key,
            installID: UserDefaults.standard.string(forKey: "ai.desertant.usage.deviceId"), token: token
        ), let tagged = (checked as NSURLRequest).mutableCopy() as? NSMutableURLRequest else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        URLProtocol.setProperty(true, forKey: Self.handled, in: tagged)
        let outgoing = tagged as URLRequest
        transfer = Task {
            do {
                let (data, response) = try await Self.session.data(for: outgoing)
                try Task.checkCancellation()
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                if !Task.isCancelled { client?.urlProtocol(self, didFailWithError: error) }
            }
        }
    }

    override func stopLoading() { transfer?.cancel() }

    private static let session = URLSession(configuration: modelSessionConfiguration(),
                                            delegate: PrivatePhotoRedirects(allowModelHosts: false),
                                            delegateQueue: nil)
}

private func modelSessionConfiguration() -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.protocolClasses = []
    return configuration
}

private final class PrivatePhotoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let allowModelHosts: Bool
    init(allowModelHosts: Bool) { self.allowModelHosts = allowModelHosts }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard allowModelHosts, let destination = request.url, destination.scheme == "https",
              let host = destination.host, destination.port == nil, destination.user == nil,
              destination.password == nil, destination.fragment == nil,
              ["huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs.hf.co",
               "cdn-lfs-us-1.hf.co", "cas-bridge.xethub.hf.co"].contains(host) else {
            completionHandler(nil)
            return
        }
        completionHandler(URLRequest(url: destination))
    }
}

actor PrivatePhotoChecks {
    static let shared = PrivatePhotoChecks()
    static let modelsChanged = Notification.Name("socialhub-private-photo-models-changed")

    enum Model: String, CaseIterable, Sendable {
        case face, moderator
        var revision: String { self == .face ? "v1.0.0" : "v1.1.0" }
        var entries: [Entry] { self == .face ? PrivatePhotoChecks.faceFiles : PrivatePhotoChecks.moderation }
        var name: String {
            switch self {
            case .face: L10n.Settings.modelFace
            case .moderator: L10n.Settings.modelModerator
            }
        }
    }

    struct Installed: Identifiable, Sendable {
        let id: Model
        let bytes: UInt64
    }

    struct Entry: Sendable {
        let path: String
        let sha256: String
    }
    private static let faceFiles = [
        Entry(path: "face_detect.mlmodelc/analytics/coremldata.bin", sha256: "c72f4beb0ac40a21d7a72edc2360a728044b868d5c12c0b06e8ec51a7808d658"),
        Entry(path: "face_detect.mlmodelc/coremldata.bin", sha256: "0b2c5d6712cbdde51968932468b8e54ac7eee4bcb446e9517b9d7a466e1269e7"),
        Entry(path: "face_detect.mlmodelc/model.mil", sha256: "7879c694743990dd7915224cae4c3e6b1103f39e4801bd4fca9e7893cbe887cb"),
        Entry(path: "face_detect.mlmodelc/weights/weight.bin", sha256: "8d3de2fef4383d88c2d8d4969f008f56d0cc9cdded7de7502113e8efbbe9079b"),
    ]
    private static let moderation = [
        Entry(path: "moderator.mlmodelc/analytics/coremldata.bin", sha256: "8f5698e8c693e0d85e1a8d3287c6124d3574c70a84fe2c3682b3c836ffaa9678"),
        Entry(path: "moderator.mlmodelc/coremldata.bin", sha256: "38f5a50c5736eebb89625b239f1def52d91bf286bec37840153d148e0a7ec"),
        Entry(path: "moderator.mlmodelc/metadata.json", sha256: "c007d22bb4f621340732e8b092822ff11c6932e4e6f96f3eec08639570fcf7e7"),
        Entry(path: "moderator.mlmodelc/model.mil", sha256: "eaa50133808e0f7e39abdc8f98b36f4a9f2412aaf12ba17ef0ca5d1731c3e4a5"),
        Entry(path: "moderator.mlmodelc/weights/weight.bin", sha256: "762c0a1871f44412c101798db2ba37d8943e011fcf412df706390c72fb8a3033"),
    ]
    private let session = URLSession(configuration: modelSessionConfiguration(),
                                     delegate: PrivatePhotoRedirects(allowModelHosts: true),
                                     delegateQueue: nil)
    private var faceLoading: Task<FaceDetector, Error>?
    private var moderatorLoading: Task<Moderator, Error>?
    private var removing: Set<Model> = []

    func check(_ jpeg: Data) async throws {
        if try await isSensitive(jpeg) { throw CoreError("422: image_explicit") }
        let detector = try await faceDetector()
        let faces = try await detector.faces(data: jpeg, options: .init(maxFaces: 1))
        guard !faces.isEmpty else { throw CoreError("422: image_no_face") }
    }

    func face(in data: Data) async throws -> Box? {
        let detector = try await faceDetector()
        let faces = try await detector.faces(data: data, options: .init(maxFaces: 2))
        return faces.count == 1 ? faces.first?.box : nil
    }

    func isSensitive(_ data: Data) async throws -> Bool {
        let moderator = try await loadedModerator()
        return try await moderator.analyze(data: data, options: .init(policy: .standard, quality: .accurate)).isNSFW
    }

    /// The community result is optional when the score is inconclusive.
    func communitySensitivity(_ data: Data, frame: Bool = false) async throws -> Bool? {
        guard data.count <= 8_000_000 else { return nil }
        let moderator = try await loadedModerator()
        let result = try await moderator.analyze(data: data, options: .init(policy: .standard, quality: frame ? .fast : .accurate))
        if result.score >= 0.95 { return true }
        return result.score < 0.5 ? false : nil
    }

    private func loadedModerator() async throws -> Moderator {
        guard !removing.contains(.moderator) else { throw CancellationError() }
        let work = moderatorLoading ?? Task {
            _ = DesertAntSetup.configured
            let folder = try await files(.moderator)
            let bytes = Diagnostics.fileTotals(folder).1
            Diagnostics.record(.model, [6, 1100, bytes, 3, 0, 0, 1])
            let start = Date()
            let before = Diagnostics.residentBytes()
            let moderator = Moderator(directory: folder.path)
            guard moderator.isDownloaded() else { throw URLError(.cannotDecodeContentData) }
            try await moderator.download()
            Diagnostics.modelLoaded(id: 6, version: 1100, bytes: bytes, backend: 3, start: start, residentBefore: before)
            return moderator
        }
        moderatorLoading = work
        let moderator: Moderator
        do {
            moderator = try await work.value
        } catch {
            moderatorLoading = nil
            throw CoreError("503: image_check_unavailable")
        }
        try Task.checkCancellation()
        return moderator
    }

    private func faceDetector() async throws -> FaceDetector {
        guard !removing.contains(.face) else { throw CancellationError() }
        let work = faceLoading ?? Task {
            _ = DesertAntSetup.configured
            let folder = try await files(.face)
            let bytes = Diagnostics.fileTotals(folder).1
            Diagnostics.record(.model, [5, 1000, bytes, 3, 0, 0, 1])
            let start = Date()
            let before = Diagnostics.residentBytes()
            let detector = FaceDetector(directory: folder.path)
            guard detector.isDownloaded() else { throw URLError(.cannotDecodeContentData) }
            try await detector.download()
            Diagnostics.modelLoaded(id: 5, version: 1000, bytes: bytes, backend: 3, start: start, residentBefore: before)
            return detector
        }
        faceLoading = work
        do {
            return try await work.value
        } catch {
            faceLoading = nil
            throw CoreError("503: image_check_unavailable")
        }
    }

    private static var support: URL {
        URL.applicationSupportDirectory.appendingPathComponent("SocialHub/ProfilePhotoModels")
    }

    private static var legacy: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("SocialHub/ProfilePhotoModels")
    }

    func installed() -> [Installed] {
        Model.allCases.compactMap { model in
            let folders = [Self.support, Self.legacy].compactMap { $0?.appendingPathComponent(model.rawValue) }
            let bytes = folders.reduce(UInt64(0)) { $0 + Diagnostics.fileTotals($1).1 }
            return bytes > 0 ? Installed(id: model, bytes: bytes) : nil
        }
    }

    func remove(_ model: Model) async throws {
        guard removing.insert(model).inserted else { return }
        defer {
            removing.remove(model)
            NotificationCenter.default.post(name: Self.modelsChanged, object: nil)
        }
        switch model {
        case .face:
            faceLoading?.cancel()
            _ = await faceLoading?.result
            faceLoading = nil
        case .moderator:
            moderatorLoading?.cancel()
            _ = await moderatorLoading?.result
            moderatorLoading = nil
        }
        let folders = [Self.support, Self.legacy].compactMap { $0?.appendingPathComponent(model.rawValue) }
        for folder in folders where FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private func files(_ model: Model) async throws -> URL {
        let manager = FileManager.default
        var parent = Self.support.appendingPathComponent(model.rawValue, isDirectory: true)
        let folder = parent.appendingPathComponent(model.revision, isDirectory: true)
        let oldParent = Self.legacy?.appendingPathComponent(model.rawValue, isDirectory: true)
        let old = oldParent?.appendingPathComponent(model.revision, isDirectory: true)
        let hub = URL(string: "https://huggingface.co/desert-ant-labs/\(model.rawValue)/resolve/\(model.revision)/")!
        var size = 0

        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try parent.setResourceValues(attributes)

        for file in model.entries {
            try Task.checkCancellation()
            let location = folder.appendingPathComponent(file.path)
            let candidates = [location, old?.appendingPathComponent(file.path)].compactMap { $0 }
            let cached = candidates.lazy.compactMap { url -> (URL, Data)? in
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), Self.digest(data) == file.sha256 else { return nil }
                return (url, data)
            }.first
            let bytes: Data
            if let cached { bytes = cached.1 }
            else {
                let (data, response) = try await session.download(from: hub.appendingPathComponent(file.path))
                defer { try? manager.removeItem(at: data) }
                let length = try data.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard OnDeviceModelPolicy.downloadsAutomatically(bytes: size + length),
                      (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw URLError(.cannotDecodeContentData)
                }
                bytes = try Data(contentsOf: data)
                guard Self.digest(bytes) == file.sha256 else { throw URLError(.cannotDecodeContentData) }
            }
            size += bytes.count
            guard OnDeviceModelPolicy.downloadsAutomatically(bytes: size) else { throw URLError(.cannotDecodeContentData) }
            try Task.checkCancellation()
            if cached?.0 != location {
                try manager.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: location, options: .atomic)
            }
        }
        for stale in try manager.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil) where stale.lastPathComponent != model.revision {
            try manager.removeItem(at: stale)
        }
        if let oldParent, manager.fileExists(atPath: oldParent.path) { try manager.removeItem(at: oldParent) }
        NotificationCenter.default.post(name: Self.modelsChanged, object: nil)
        return folder
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
