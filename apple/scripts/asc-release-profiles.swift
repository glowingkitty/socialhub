// App Store provisioning profiles for the release export with the local distribution certificate
// (manual signing), for when Xcode's automatic export cannot regenerate its own profile ("Cloud
// signing permission error" with the API key). Runs ON THE MAC (CryptoKit + URLSession):
//
//   xcrun swiftc -O -o apple/build/asc-release-profiles apple/scripts/asc-release-profiles.swift
//   apple/build/asc-release-profiles --bundle-id dev.socialhub.app
//
// For each of "SocialHub iOS App Store release" (IOS_APP_STORE) and "SocialHub macOS App Store
// release" (MAC_APP_STORE): deletes the old profile of that name (so it picks up the App ID's
// current capabilities, e.g. Associated Domains, Push Notifications), creates a new one with every
// DISTRIBUTION (Apple Distribution) certificate of the team, and installs it in
// ~/Library/MobileDevice/Provisioning Profiles. Prints one line per profile (name, type, uuid).
// Auth: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8); the key, its ids and the token are never printed.
// Exit: 0 both installed; 2 key rejected or no permission; 1 anything else.
import CryptoKit
import Foundation

func say(_ message: String) { FileHandle.standardError.write(Data(("asc-profiles: " + message + "\n").utf8)) }
func fail(_ code: Int32, _ message: String) -> Never { say(message); exit(code) }

let env = ProcessInfo.processInfo.environment
let keyID = env["ASC_KEY_ID"] ?? "", issuerID = env["ASC_ISSUER_ID"] ?? ""
let keyPath = (env["ASC_KEY_PATH"] ?? "").replacingOccurrences(of: "~", with: NSHomeDirectory())
guard !keyID.isEmpty, !issuerID.isEmpty, !keyPath.isEmpty else { fail(1, "ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH are required") }
var bundleIdentifier = ""
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let arg = args.removeFirst()
    switch arg {
    case "--bundle-id": bundleIdentifier = args.isEmpty ? "" : args.removeFirst()
    default: fail(1, "unknown option \(arg)")
    }
}
guard !bundleIdentifier.isEmpty else { fail(1, "--bundle-id is required") }

func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func makeToken() -> String {
    guard let pem = try? String(contentsOfFile: keyPath, encoding: .utf8),
          let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) else { fail(2, "cannot read the API key (ASC_KEY_PATH)") }
    let now = Int(Date().timeIntervalSince1970)
    let header: [String: Any] = ["alg": "ES256", "kid": keyID, "typ": "JWT"]
    let claims: [String: Any] = ["iss": issuerID, "iat": now, "exp": now + 1080, "aud": "appstoreconnect-v1"]
    guard let h = try? JSONSerialization.data(withJSONObject: header), let c = try? JSONSerialization.data(withJSONObject: claims)
    else { fail(1, "cannot encode the token") }
    let input = base64URL(h) + "." + base64URL(c)
    guard let signature = try? key.signature(for: Data(input.utf8)) else { fail(2, "cannot sign the token") }
    return input + "." + base64URL(signature.rawRepresentation)
}
let token = makeToken()
typealias JSON = [String: Any]

func errorText(_ object: JSON) -> String {
    ((object["errors"] as? [JSON]) ?? []).map { ($0["detail"] as? String) ?? ($0["title"] as? String) ?? "" }.joined(separator: "; ")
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
        if status == 401 || status == 403 { fail(2, "\(method) \(path): \(status) \(errorText((try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]))") }
        return (status, (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:])
    } catch {
        fail(1, "cannot reach App Store Connect: \(error.localizedDescription)")
    }
}

let (_, bundles) = await request("GET", "/v1/bundleIds", query: [("filter[identifier]", bundleIdentifier)])
guard let bundle = ((bundles["data"] as? [JSON]) ?? []).first(where: {
    (($0["attributes"] as? JSON)?["identifier"] as? String) == bundleIdentifier
})?["id"] as? String else { fail(1, "no App ID \(bundleIdentifier)") }
let (_, certificates) = await request("GET", "/v1/certificates", query: [("filter[certificateType]", "DISTRIBUTION"), ("limit", "50")])
let certs = ((certificates["data"] as? [JSON]) ?? []).compactMap { $0["id"] as? String }
guard !certs.isEmpty else { fail(1, "the team has no Apple Distribution certificate") }

let folder = NSHomeDirectory() + "/Library/MobileDevice/Provisioning Profiles"
try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for (name, type, ext) in [("SocialHub iOS App Store release", "IOS_APP_STORE", "mobileprovision"),
                          ("SocialHub macOS App Store release", "MAC_APP_STORE", "provisionprofile")] {
    let (_, existing) = await request("GET", "/v1/profiles", query: [("filter[name]", name), ("limit", "50")])
    for old in (existing["data"] as? [JSON]) ?? [] {
        guard let id = old["id"] as? String else { continue }
        if let uuid = (old["attributes"] as? JSON)?["uuid"] as? String {
            try? FileManager.default.removeItem(atPath: "\(folder)/\(uuid).\(ext)")
        }
        let (status, object) = await request("DELETE", "/v1/profiles/\(id)")
        if status != 204 { say("could not delete the old \(name) (\(status) \(errorText(object)))") }
    }
    let body: JSON = ["data": ["type": "profiles", "attributes": ["name": name, "profileType": type],
                               "relationships": ["bundleId": ["data": ["type": "bundleIds", "id": bundle]],
                                                 "certificates": ["data": certs.map { ["type": "certificates", "id": $0] }]]]]
    let (status, created) = await request("POST", "/v1/profiles", body: body)
    guard status == 201, let attributes = (created["data"] as? JSON)?["attributes"] as? JSON,
          let content = attributes["profileContent"] as? String, let data = Data(base64Encoded: content),
          let uuid = attributes["uuid"] as? String else { fail(1, "could not create \(name): \(status) \(errorText(created))") }
    guard FileManager.default.createFile(atPath: "\(folder)/\(uuid).\(ext)", contents: data) else { fail(1, "could not install \(name)") }
    print("\(name)\t\(type)\t\(uuid)")
}
