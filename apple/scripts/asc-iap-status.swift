// In-App Purchase readiness for SocialHub (read only): the subscription group(s), each
// subscription's product id, state, prices set, localizations, review screenshot, and the App
// Store Server Notifications URLs. Runs ON THE MAC (CryptoKit + URLSession):
//
//   xcrun swift apple/scripts/asc-iap-status.swift --bundle-id dev.socialhub.app
//
// Auth: env ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8). The key and token are never printed.
// Agreements, tax and banking are not in the API: check them in App Store Connect > Business.
import CryptoKit
import Foundation

func say(_ message: String) { FileHandle.standardError.write(Data(("asc: " + message + "\n").utf8)) }
func fail(_ code: Int32, _ message: String) -> Never { say(message); exit(code) }

var bundleID = ""
var rest = Array(CommandLine.arguments.dropFirst())
while !rest.isEmpty {
    let flag = rest.removeFirst()
    guard !rest.isEmpty else { fail(1, "\(flag) needs a value") }
    let value = rest.removeFirst()
    switch flag {
    case "--bundle-id": bundleID = value
    default: fail(1, "unknown option \(flag)")
    }
}
guard !bundleID.isEmpty else { fail(1, "usage: --bundle-id ID") }

let env = ProcessInfo.processInfo.environment
guard let keyID = env["ASC_KEY_ID"], !keyID.isEmpty,
      let issuerID = env["ASC_ISSUER_ID"], !issuerID.isEmpty,
      let keyPath = env["ASC_KEY_PATH"], !keyPath.isEmpty
else { fail(2, "set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (App Store Connect API key)") }

func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func makeToken() -> String {
    guard let pem = try? String(contentsOfFile: (keyPath as NSString).expandingTildeInPath, encoding: .utf8) else {
        fail(2, "cannot read the API key file (ASC_KEY_PATH)")
    }
    guard let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) else {
        fail(2, "the API key file is not an App Store Connect .p8 private key")
    }
    let now = Int(Date().timeIntervalSince1970)
    let header: [String: Any] = ["alg": "ES256", "kid": keyID, "typ": "JWT"]
    let claims: [String: Any] = ["iss": issuerID, "iat": now, "exp": now + 1080, "aud": "appstoreconnect-v1"]
    guard let headerData = try? JSONSerialization.data(withJSONObject: header),
          let claimsData = try? JSONSerialization.data(withJSONObject: claims)
    else { fail(1, "cannot encode the token") }
    let input = base64URL(headerData) + "." + base64URL(claimsData)
    guard let signature = try? key.signature(for: Data(input.utf8)) else { fail(2, "cannot sign the token") }
    return input + "." + base64URL(signature.rawRepresentation)
}
let token = makeToken()

typealias JSON = [String: Any]

func errorText(_ object: JSON) -> String {
    let errors = object["errors"] as? [JSON] ?? []
    return errors.map { ($0["detail"] as? String) ?? ($0["title"] as? String) ?? "" }.joined(separator: "; ")
}

func request(_ method: String, _ path: String, query: [(String, String)] = [], body: JSON? = nil) async -> (Int, JSON) {
    var components = URLComponents(string: "https://api.appstoreconnect.apple.com" + path)!
    if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
    var req = URLRequest(url: components.url!)
    req.httpMethod = method
    req.timeoutInterval = 60
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    if let body {
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    do {
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
        return (status, object)
    } catch {
        fail(1, "cannot reach App Store Connect: \(error.localizedDescription)")
    }
}

func checkAuth(_ status: Int, _ object: JSON) {
    switch status {
    case 401: fail(2, "App Store Connect rejected the API key (401): check ASC_KEY_ID, ASC_ISSUER_ID, the .p8 file and that the key is not revoked")
    case 403: fail(2, "the API key has no access (403): give it the App Manager or Admin role. \(errorText(object))")
    case 200..<300: return
    default: fail(1, "App Store Connect answered \(status): \(errorText(object))")
    }
}

func string(_ object: JSON?, _ key: String) -> String {
    guard let value = object?[key], !(value is NSNull) else { return "" }
    return "\(value)"
}

let (appStatus, appObject) = await request("GET", "/v1/apps", query: [("filter[bundleId]", bundleID), ("limit", "1"),
    ("fields[apps]", "bundleId,name")])
checkAuth(appStatus, appObject)
guard let app = (appObject["data"] as? [JSON])?.first, let appID = app["id"] as? String else {
    fail(1, "no app record for \(bundleID)")
}
print("app: \(string(app["attributes"] as? JSON, "name")) (\(bundleID))")
let (_, appInfo) = await request("GET", "/v1/apps/\(appID)", query: [("fields[apps]",
    "subscriptionStatusUrl,subscriptionStatusUrlVersion,subscriptionStatusUrlForSandbox,subscriptionStatusUrlVersionForSandbox")])
let a = (appInfo["data"] as? JSON)?["attributes"] as? JSON
print("server notifications, production: \(string(a, "subscriptionStatusUrl").isEmpty ? "not set" : string(a, "subscriptionStatusUrl")) \(string(a, "subscriptionStatusUrlVersion"))")
print("server notifications, sandbox: \(string(a, "subscriptionStatusUrlForSandbox").isEmpty ? "not set" : string(a, "subscriptionStatusUrlForSandbox")) \(string(a, "subscriptionStatusUrlVersionForSandbox"))")
let (groupStatus, groups) = await request("GET", "/v1/apps/\(appID)/subscriptionGroups", query: [("limit", "20")])
checkAuth(groupStatus, groups)
let groupList = groups["data"] as? [JSON] ?? []
if groupList.isEmpty { print("subscription groups: none") }
for group in groupList {
    guard let gid = group["id"] as? String else { continue }
    print("group: \(string(group["attributes"] as? JSON, "referenceName"))")
    let (_, subs) = await request("GET", "/v1/subscriptionGroups/\(gid)/subscriptions", query: [("limit", "50")])
    for sub in subs["data"] as? [JSON] ?? [] {
        guard let sid = sub["id"] as? String else { continue }
        let s = sub["attributes"] as? JSON
        let (_, prices) = await request("GET", "/v1/subscriptions/\(sid)/prices", query: [("limit", "200")])
        let (_, locs) = await request("GET", "/v1/subscriptions/\(sid)/subscriptionLocalizations", query: [("limit", "50")])
        let (shotStatus, shot) = await request("GET", "/v1/subscriptions/\(sid)/appStoreReviewScreenshot")
        let hasShot = shotStatus == 200 && shot["data"] is JSON
        let priceCount = (prices["data"] as? [JSON] ?? []).count
        let locCount = (locs["data"] as? [JSON] ?? []).count
        print("  \(string(s, "productId")): state \(string(s, "state")), period \(string(s, "subscriptionPeriod")), level \(string(s, "groupLevel")), prices \(priceCount), localizations \(locCount), review screenshot \(hasShot ? "yes" : "no")")
    }
}
