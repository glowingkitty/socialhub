// Web counterpart: frontend/src/lib/private-photo/network.ts.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum DesertAntPhotoNetwork {
    public static let host = "events.desertant.com"
    private static let models = ["face": "v1.0.0", "moderator": "v1.1.0", "voz": "v0.5.0"]

    /// Also identify the pinned SDK's licence packet when a debug environment
    /// points it at another host. The request still has to pass the real allowlist.
    public static func handles(_ request: URLRequest) -> Bool {
        if request.url?.host == host { return true }
        guard request.httpMethod == "POST", let url = request.url,
              ["license", "activate"].contains(url.lastPathComponent),
              let body = request.httpBody, body.count <= 2048,
              let data = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let model = data["model"] as? String, models[model] != nil else { return false }
        return data["sdk"] != nil || data["license"] != nil
    }

    /// Validate the vendor's exact licence envelope. The photo and the inference result are
    /// never arguments to this policy.
    public static func licenseRequest(_ request: URLRequest, app: String, platform: String,
                                      key: String, installID: String?, token: String?) -> URLRequest? {
        guard let url = request.url, url.scheme == "https", url.host == host,
              url.port == nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              request.httpMethod == "POST", request.value(forHTTPHeaderField: "Content-Type") == "application/json",
              request.value(forHTTPHeaderField: "Authorization") == (key.isEmpty ? nil : "Bearer \(key)"),
              let body = request.httpBody, body.count <= 2048,
              let data = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let model = data["model"] as? String, let version = models[model],
              data["modelVersion"] as? String == version else { return nil }
        let fields = Set(data.keys)
        switch url.path {
        case "/api/v1/license":
            guard fields == ["installId", "model", "modelVersion", "sdk", "platform", "app"],
                  let installID, UUID(uuidString: installID) != nil, data["installId"] as? String == installID,
                  let sdk = data["sdk"] as? [String: String], sdk == ["name": "desert-ant-core", "version": "6.0.1"],
                  let identity = data["app"] as? [String: String], identity == ["id": app],
                  data["platform"] as? String == platform else { return nil }
        case "/api/v1/activate":
            guard fields == ["license", "model", "modelVersion"],
                  let token, !token.isEmpty, data["license"] as? String == token else { return nil }
        default:
            return nil
        }
        var outgoing = URLRequest(url: url, timeoutInterval: request.timeoutInterval)
        outgoing.httpMethod = "POST"
        outgoing.httpShouldHandleCookies = false
        outgoing.httpBody = body
        outgoing.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { outgoing.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return outgoing
    }
}
