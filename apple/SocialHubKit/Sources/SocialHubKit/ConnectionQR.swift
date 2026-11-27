// Text of the rotating connection QR. The server-signed token comes first. The shower's
// local username follows after `#u=`, so the scanner's confirmation screen can name them.
// The name is only part of the printed code and never goes through the server. The server
// only ever sees the token. After the request, the username is confirmed end-to-end with
// the peer card exchange.
//
// Web counterpart: frontend/src/lib/connection-qr.ts
import Foundation

public enum ConnectionQR {
    /// `v1.<id>.<expiry>.<hex64>.<b64url43>` (web `TOKEN`).
    static var token: Regex<Substring> { /^v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}$/ }
    static var username: Regex<(Substring, Substring)> { /^u=([a-z][a-z0-9_]{2,39})$/ }

    public static func text(token: String, username: String) -> String {
        username.isEmpty ? token : "\(token)#u=\(username)"
    }

    /// The token and the optional username of a scanned code, or nil for any other text.
    public static func parse(_ text: String) -> (token: String, username: String)? {
        // JavaScript `split("#", 2)`: the first two pieces, later pieces dropped.
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "#")
        let token = parts[0]
        let suffix = parts.count > 1 ? parts[1] : ""
        guard token.wholeMatch(of: Self.token) != nil else { return nil }
        let name = suffix.wholeMatch(of: Self.username).map { String($0.1) } ?? ""
        return (token, name)
    }
}
