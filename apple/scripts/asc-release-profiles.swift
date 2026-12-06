// App Store provisioning profiles for the release export with the local distribution certificate
// (manual signing), for when Xcode's automatic export cannot regenerate its own profile ("Cloud
// signing permission error" with the API key). Runs ON THE MAC (CryptoKit + URLSession):
//
//   xcrun swiftc -O -o apple/build/asc-release-profiles apple/scripts/asc-release-profiles.swift
//   apple/build/asc-release-profiles --bundle-id dev.socialhub.app
//
// Creates one profile per platform from the App ID's current capabilities, bound to the
// Apple Distribution identity in the build keychain. Xcode 16 and later loads the profiles
// from ~/Library/Developer/Xcode/UserData/Provisioning Profiles. Prints name, type and UUID.
// Auth: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8); the key, its ids and the token are never printed.
// Extensions (the Notification Service Extension): `--bundle-id dev.socialhub.app.notifications
// --register --name "SocialHub Notifications"` registers the App ID when it is missing (no extra
// capabilities: Keychain sharing needs none) and names the profiles "<name> <platform> App Store
// release <build>".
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
var watchOnly = false
var register = false
var profilePrefix = "SocialHub"
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let arg = args.removeFirst()
    switch arg {
    case "--bundle-id": bundleIdentifier = args.isEmpty ? "" : args.removeFirst()
    case "--watch-only": watchOnly = true
    case "--register": register = true
    case "--name": profilePrefix = args.isEmpty ? "" : args.removeFirst()
    default: fail(1, "unknown option \(arg)")
    }
}
guard !bundleIdentifier.isEmpty else { fail(1, "--bundle-id is required") }
let build = env["SOCIALHUB_RELEASE_BUILD"] ?? String(Int(Date().timeIntervalSince1970))
guard !build.isEmpty, build.utf8.allSatisfy({ (48...57).contains($0) }) else { fail(1, "invalid release build number") }

func localDistributionFingerprints() -> Set<String> {
    let security = Process()
    security.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    var arguments = ["find-identity", "-v", "-p", "codesigning"]
    if let keychain = env["SOCIALHUB_BUILD_KEYCHAIN"], !keychain.isEmpty {
        arguments.append((keychain as NSString).expandingTildeInPath)
    }
    security.arguments = arguments
    let pipe = Pipe()
    security.standardOutput = pipe
    do { try security.run() } catch { fail(1, "cannot inspect the build keychain") }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    security.waitUntilExit()
    guard security.terminationStatus == 0 else { fail(1, "cannot read signing identities from the build keychain") }
    return Set(String(decoding: output, as: UTF8.self).split(separator: "\n").compactMap { line in
        guard line.contains("Apple Distribution:"),
              let fingerprint = line.split(whereSeparator: \.isWhitespace).dropFirst().first,
              fingerprint.count == 40 else { return nil }
        return fingerprint.lowercased()
    })
}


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

guard !profilePrefix.isEmpty else { fail(1, "--name needs a value") }
let (_, bundles) = await request("GET", "/v1/bundleIds", query: [("filter[identifier]", bundleIdentifier)])
let foundBundle = ((bundles["data"] as? [JSON]) ?? []).first(where: {
    (($0["attributes"] as? JSON)?["identifier"] as? String) == bundleIdentifier
})?["id"] as? String
let bundle: String
if let foundBundle {
    bundle = foundBundle
} else if register {
    let body: JSON = ["data": ["type": "bundleIds", "attributes": [
        "identifier": bundleIdentifier, "name": profilePrefix, "platform": "UNIVERSAL"]]]
    let (status, created) = await request("POST", "/v1/bundleIds", body: body)
    guard status == 201, let id = (created["data"] as? JSON)?["id"] as? String else {
        fail(status == 409 ? 1 : 2, "could not register the App ID \(bundleIdentifier): \(status) \(errorText(created))")
    }
    say("registered the App ID \(bundleIdentifier)")
    bundle = id
} else {
    fail(1, "no App ID \(bundleIdentifier)")
}
let fingerprints = localDistributionFingerprints()
guard !fingerprints.isEmpty else { fail(1, "the build keychain has no valid Apple Distribution certificate with its private key") }
let (certificateStatus, certificates) = await request("GET", "/v1/certificates", query: [("filter[certificateType]", "DISTRIBUTION"), ("limit", "50")])
guard certificateStatus == 200 else { fail(1, "could not list distribution certificates: \(certificateStatus) \(errorText(certificates))") }
let certificate = ((certificates["data"] as? [JSON]) ?? []).first { entry in
    guard let attributes = entry["attributes"] as? JSON,
          let encoded = attributes["certificateContent"] as? String,
          let der = Data(base64Encoded: encoded) else { return false }
    let fingerprint = Insecure.SHA1.hash(data: der).map { String(format: "%02x", $0) }.joined()
    return fingerprints.contains(fingerprint)
}
guard let certificateID = certificate?["id"] as? String else {
    fail(1, "no active App Store Connect distribution certificate matches the build keychain identity")
}

let folder = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Developer/Xcode/UserData/Provisioning Profiles")
do {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
} catch {
    fail(1, "cannot create the Xcode provisioning profiles directory")
}
let profileTypes = watchOnly ? [("watchOS", "IOS_APP_STORE", "mobileprovision")] :
    [("iOS", "IOS_APP_STORE", "mobileprovision"), ("macOS", "MAC_APP_STORE", "provisionprofile")]
for (label, type, ext) in profileTypes {
    let name = "\(profilePrefix) \(label) App Store release \(build)"
    let (lookupStatus, found) = await request("GET", "/v1/profiles", query: [
        ("filter[name]", name), ("filter[profileType]", type), ("filter[profileState]", "ACTIVE"),
        ("include", "bundleId,certificates")
    ])
    guard lookupStatus == 200 else { fail(1, "could not look up \(name): \(lookupStatus) \(errorText(found))") }
    let existing = (found["data"] as? [JSON])?.first { entry in
        guard let attributes = entry["attributes"] as? JSON, attributes["name"] as? String == name,
              let relationships = entry["relationships"] as? [String: JSON],
              let profileBundle = relationships["bundleId"]?["data"] as? JSON,
              let profileCertificates = relationships["certificates"]?["data"] as? [JSON] else { return false }
        return profileBundle["id"] as? String == bundle && profileCertificates.contains { $0["id"] as? String == certificateID }
    }
    let profile: JSON
    if let existing {
        profile = existing
    } else {
        let body: JSON = ["data": ["type": "profiles", "attributes": ["name": name, "profileType": type],
                                   "relationships": ["bundleId": ["data": ["type": "bundleIds", "id": bundle]],
                                                     "certificates": ["data": [["type": "certificates", "id": certificateID]]]]]]
        let (status, created) = await request("POST", "/v1/profiles", body: body)
        guard status == 201, let newProfile = created["data"] as? JSON else {
            fail(1, "could not create \(name): \(status) \(errorText(created))")
        }
        profile = newProfile
    }
    guard let attributes = profile["attributes"] as? JSON,
          let content = attributes["profileContent"] as? String, let data = Data(base64Encoded: content),
          let uuid = attributes["uuid"] as? String, UUID(uuidString: uuid) != nil else {
        fail(1, "the App Store profile for \(name) is missing its content or UUID")
    }
    let file = URL(fileURLWithPath: "\(folder)/\(uuid).\(ext)")
    do { try data.write(to: file, options: .atomic) } catch { fail(1, "could not install \(name)") }
    print("\(name)\t\(type)\t\(uuid)")
}
