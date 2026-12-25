// Text of the rotating connection QR. The server-signed token comes first. After `#` (a
// fragment: never sent anywhere) follow the shower's local username (`u=`, so the scanner can
// name them) and their private-profile key (`k=`, docs/specs/private-profile.md): with it the
// scanner decrypts what they share and prefills the new contact. The server only ever sees the
// token, and only ciphertext of the profile. Old codes without `k` still connect.
//
// Web counterpart: frontend/src/lib/connection-qr.ts
import Foundation

public enum ConnectionQR {
    /// A scanned connection code: the token, the optional username and the optional profile key.
    public struct Code: Equatable, Sendable {
        public var token: String
        public var username: String
        public var key: String?
        /// The event or space the person showing the code is at (`MetDefault.parseHint`), a public id.
        public var met: String?
        /// The code's one-time key (`&o=`, Marco's decision B, PA-29): opens the owner's sealed
        /// profile-key copy for the single redemption that uses the code. Never sent to the server.
        public var once: String?
        public init(token: String, username: String, key: String? = nil, met: String? = nil, once: String? = nil) {
            self.token = token; self.username = username; self.key = key; self.met = met; self.once = once
        }
    }

    /// `v1.<id>.<expiry>.<hex64>.<b64url43>` (web `TOKEN`).
    /// v1: server-issued (one more release); v2: made on the device (docs/specs/offline-qr.md).
    static var token: Regex<Substring> { /^(?:v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}|v2\.\d{1,12}\.[a-zA-Z0-9_-]{150})$/ }
    static var username: Regex<Substring> { /^[a-z][a-z0-9_]{2,39}$/ }
    /// The profile key: 32 bytes as unpadded base64url (web `KEY`).
    static var key: Regex<Substring> { /^[A-Za-z0-9_-]{43}$/ }

    public static func text(token: String, username: String, key: String? = nil, met: String? = nil, once: String? = nil) -> String {
        var fields: [String] = []
        if !username.isEmpty { fields.append("u=\(username)") } // i18n-ignore: URL
        if let key, !key.isEmpty { fields.append("k=\(key)") } // i18n-ignore: URL
        if let met, !met.isEmpty { fields.append("m=\(met)") } // i18n-ignore: URL
        if let once, once.wholeMatch(of: Self.key) != nil { fields.append("o=\(once)") } // i18n-ignore: URL
        return fields.isEmpty ? token : "\(token)#\(fields.joined(separator: "&"))" // i18n-ignore: URL
    }

    public static func url(token: String, username: String, key: String? = nil, met: String? = nil, once: String? = nil, origin: String = ShareLinks.liveOrigin) -> String {
        let suffix = text(token: token, username: username, key: key, met: met, once: once).components(separatedBy: "#").dropFirst().first
        return "\(origin)/connect#c=\(token)" + (suffix.map { "&" + $0 } ?? "") // i18n-ignore: URL
    }

    /// The code of a scanned link or a legacy QR.
    public static func parse(_ text: String) -> Code? {
        // JavaScript `split("#", 2)`: the first two pieces, later pieces dropped.
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "#")
        let suffix = parts.count > 1 ? parts[1] : ""
        let params = fragment(suffix)
        let token: String
        if let url = URL(string: parts[0]), let host = url.host {
            guard ["https", "http"].contains(url.scheme ?? ""), ShareLinks.hosts.contains(host),
                  url.path == "/connect", let value = params["c"] else { return nil }
            token = value
        } else {
            token = parts[0]
        }
        guard token.wholeMatch(of: Self.token) != nil else { return nil }
        let name = params["u"].flatMap { $0.wholeMatch(of: Self.username) != nil ? $0 : nil } ?? ""
        let key = params["k"].flatMap { $0.wholeMatch(of: Self.key) != nil ? $0 : nil }
        let met = params["m"].flatMap { MetDefault.parseHint($0) != nil ? $0 : nil }
        let once = params["o"].flatMap { $0.wholeMatch(of: Self.key) != nil ? $0 : nil }
        return Code(token: token, username: name, key: key, met: met, once: once)
    }

    /// `URLSearchParams` of the fragment: `&`-separated, URL-encoded pairs; the first value wins.
    static func fragment(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for pair in text.split(separator: "&", omittingEmptySubsequences: true) {
            let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let decode = { (value: Substring) -> String in
                let plain = String(value).replacingOccurrences(of: "+", with: " ")
                return plain.removingPercentEncoding ?? plain
            }
            let name = decode(pieces[0])
            let value = pieces.count > 1 ? decode(pieces[1]) : ""
            if result[name] == nil { result[name] = value }
        }
        return result
    }
}
