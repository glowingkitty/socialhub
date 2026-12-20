// App Store Connect status of an uploaded SocialHub build (iOS and macOS), and optionally its
// TestFlight "What to Test" text. Runs ON THE MAC (CryptoKit + URLSession, no dependencies):
//
//   xcrun swift apple/scripts/asc-build-status.swift --bundle-id dev.socialhub.app --build 202611271830 \
//     [--app-version 0.3.0] [--platforms IOS,MAC_OS] [--whats-new apple/TESTFLIGHT_NOTES.md]
//
// Auth: App Store Connect API key from env ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8). The key,
// its ids and the token are never printed.
// Output (stdout): one JSON line per requested platform:
//   {"platform":"IOS","version":"0.2.0","build":"202611271830","processingState":"VALID","betaState":"READY_FOR_BETA_SUBMISSION"}
//   processingState is PROCESSING, VALID, INVALID, FAILED, or MISSING (not visible yet).
//   betaState is buildBetaDetail.internalBuildState (e.g. MISSING_EXPORT_COMPLIANCE, IN_BETA_TESTING).
// Exit: 0 every requested platform VALID; 3 some still PROCESSING or MISSING; 4 some INVALID or
//       FAILED; 2 key rejected, no permission, or no app record; 1 usage or network error.
// --whats-new sets the text between <!-- what-to-test:start/end --> on every found build (all
// existing localizations, or en-US when there is none); a failure there is reported, not fatal.
import CryptoKit
import Foundation

func say(_ message: String) { FileHandle.standardError.write(Data(("asc: " + message + "\n").utf8)) }
func fail(_ code: Int32, _ message: String) -> Never { say(message); exit(code) }

var bundleID = ""
var buildNumber = ""
var appVersion = ""   // optional: build numbers count per version, so 0.3.0 #1 and 0.4.0 #1 can coexist
var platforms = ["IOS", "MAC_OS"]
var notesPath: String?
var rest = Array(CommandLine.arguments.dropFirst())
while !rest.isEmpty {
    let flag = rest.removeFirst()
    guard !rest.isEmpty else { fail(1, "\(flag) needs a value") }
    let value = rest.removeFirst()
    switch flag {
    case "--bundle-id": bundleID = value
    case "--build": buildNumber = value
    case "--app-version": appVersion = value
    case "--platforms": platforms = value.split(separator: ",").map { String($0) }
    case "--whats-new": notesPath = value
    default: fail(1, "unknown option \(flag)")
    }
}
guard !bundleID.isEmpty, !buildNumber.isEmpty else { fail(1, "usage: --bundle-id ID --build N [--platforms IOS,MAC_OS] [--whats-new FILE]") }

let env = ProcessInfo.processInfo.environment
guard let keyID = env["ASC_KEY_ID"], !keyID.isEmpty,
      let issuerID = env["ASC_ISSUER_ID"], !issuerID.isEmpty,
      let keyPath = env["ASC_KEY_PATH"], !keyPath.isEmpty
else { fail(2, "set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (App Store Connect API key)") }

var whatsNew: String?
if let notesPath {
    guard let text = try? String(contentsOfFile: notesPath, encoding: .utf8),
          let start = text.range(of: "<!-- what-to-test:start -->"),
          let end = text.range(of: "<!-- what-to-test:end -->"), start.upperBound <= end.lowerBound
    else { fail(1, "\(notesPath) has no <!-- what-to-test:start/end --> block") }
    let body = text[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    guard body.count <= 4000 else { fail(1, "What to Test is \(body.count) characters; App Store Connect allows 4000") }
    whatsNew = body
}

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

// 1. App record for the bundle id (iOS and macOS share it: dev.socialhub.app).
let (appStatus, apps) = await request("GET", "/v1/apps", query: [("filter[bundleId]", bundleID)])
checkAuth(appStatus, apps)
let matchingApp = (apps["data"] as? [JSON] ?? []).first {
    (($0["attributes"] as? JSON)?["bundleId"] as? String) == bundleID
}
guard let appID = matchingApp?["id"] as? String else {
    fail(2, "no App Store Connect app record for bundle id \(bundleID): create it under Apps > + > New App (iOS and macOS platforms)")
}

// 2. Builds with this build number, with their version/platform and beta state.
let (buildStatus, builds) = await request("GET", "/v1/builds", query: [
    ("filter[app]", appID), ("filter[version]", buildNumber),
    ("include", "preReleaseVersion,buildBetaDetail"), ("limit", "20"),
])
checkAuth(buildStatus, builds)
var included: [String: JSON] = [:]
for item in builds["included"] as? [JSON] ?? [] {
    if let type = item["type"] as? String, let id = item["id"] as? String { included[type + "/" + id] = item }
}
func related(_ build: JSON, _ name: String) -> JSON? {
    guard let data = ((build["relationships"] as? JSON)?[name] as? JSON)?["data"] as? JSON,
          let type = data["type"] as? String, let id = data["id"] as? String else { return nil }
    return included[type + "/" + id]?["attributes"] as? JSON
}

var states: [String] = []
var found: [(platform: String, id: String)] = []
for platform in platforms {
    var line: JSON = ["platform": platform, "build": buildNumber, "processingState": "MISSING"]
    for build in builds["data"] as? [JSON] ?? [] {
        guard let pre = related(build, "preReleaseVersion"), (pre["platform"] as? String) == platform,
              appVersion.isEmpty || (pre["version"] as? String) == appVersion else { continue }
        let attributes = build["attributes"] as? JSON ?? [:]
        line["version"] = pre["version"] as? String ?? ""
        line["processingState"] = attributes["processingState"] as? String ?? "UNKNOWN"
        if let value = attributes["usesNonExemptEncryption"] as? Bool { line["usesNonExemptEncryption"] = value }
        if let id = build["id"] as? String {
            found.append((platform, id))
            var beta = related(build, "buildBetaDetail")
            if beta == nil, attributes["processingState"] as? String == "VALID" {
                let (status, detail) = await request("GET", "/v1/builds/\(id)/buildBetaDetail")
                if status == 200 { beta = (detail["data"] as? JSON)?["attributes"] as? JSON }
            }
            if let state = beta?["internalBuildState"] as? String { line["betaState"] = state }
        }
    }
    states.append(line["processingState"] as? String ?? "MISSING")
    if let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) {
        print(String(decoding: data, as: UTF8.self))
    }
}

// 3. Optional What to Test.
if let whatsNew {
    for (platform, id) in found {
        let (listStatus, list) = await request("GET", "/v1/builds/\(id)/betaBuildLocalizations")
        guard (200..<300).contains(listStatus) else { say("What to Test for \(platform) not set (\(listStatus)): \(errorText(list))"); continue }
        let localizations = list["data"] as? [JSON] ?? []
        var ok = true
        if localizations.isEmpty {
            let (status, answer) = await request("POST", "/v1/betaBuildLocalizations", body: ["data": [
                "type": "betaBuildLocalizations",
                "attributes": ["locale": "en-US", "whatsNew": whatsNew],
                "relationships": ["build": ["data": ["type": "builds", "id": id]]],
            ]])
            if !(200..<300).contains(status) { ok = false; say("What to Test for \(platform) not set (\(status)): \(errorText(answer))") }
        }
        for localization in localizations {
            guard let locID = localization["id"] as? String else { continue }
            let (status, answer) = await request("PATCH", "/v1/betaBuildLocalizations/\(locID)", body: ["data": [
                "type": "betaBuildLocalizations", "id": locID, "attributes": ["whatsNew": whatsNew],
            ]])
            if !(200..<300).contains(status) { ok = false; say("What to Test for \(platform) not set (\(status)): \(errorText(answer))") }
        }
        if ok { say("What to Test set for \(platform) build \(buildNumber)") }
    }
}

if states.contains(where: { $0 == "INVALID" || $0 == "FAILED" }) { exit(4) }
if states.allSatisfy({ $0 == "VALID" }) { exit(0) }
exit(3)
