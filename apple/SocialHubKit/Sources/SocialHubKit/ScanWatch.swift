// Scans of your QR code while it is on screen (Marco, 23 Dec 2026: speed after a scan, and the
// owner is told at once who connected; docs/specs/privacy-architecture.md PA-28..PA-30).
// The core hands out a watch URL (`connection_code_watch`); this long-polls it outside the core,
// which runs one call at a time, so nothing waits behind it. The answer names nobody: only
// that a code of yours was used. Who it was comes from their sealed introduction.
//
// Web counterparts: frontend/src/lib/backend/real.ts (connectionCodes.watchScans),
// frontend/src/lib/components/ShareProfile.tsx (the notice).
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ScanWatch {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    /// The server answers within 25 s; a little longer here before giving up on a request.
    public static let fetch: Fetch = { url in
        var request = URLRequest(url: url)
        request.timeoutInterval = 40
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await URLSession.shared.data(for: request)
        return data
    }

    /// `<url>?after=<count>`.
    public static func waitURL(_ base: String, after: Int) -> URL? {
        guard var parts = URLComponents(string: base) else { return nil }
        parts.queryItems = [URLQueryItem(name: "after", value: String(after))]
        return parts.url
    }

    /// The count in an answer (`{"count": n}`), or nil for anything else (an error page).
    public static func count(_ data: Data) -> Int? {
        guard let text = String(data: data, encoding: .utf8), let value = try? JSONValue.parse(text) else { return nil }
        return value["count"].int
    }
}

/// Who connected with your code: their private name and photo from the introduction they
/// sealed to you (end-to-end encrypted), for the notice with "Remove and block".
public struct ScanNotice: Equatable, Sendable, Identifiable {
    public var id: String { requestId }
    public var requestId: String
    /// Their account id (without the `acct:` prefix), for removing and blocking.
    public var accountId: String
    public var name: String
    public var photo: Data?

    public init(requestId: String, accountId: String, name: String, photo: Data? = nil) {
        self.requestId = requestId; self.accountId = accountId; self.name = name; self.photo = photo
    }

    /// The newest incoming scanned row of `connection_requests {scanned: true}`.
    public static func newest(_ rows: JSONValue) -> ScanNotice? {
        let incoming = (rows.array ?? []).filter { $0["direction"].text == "incoming" }
        guard let row = incoming.max(by: { ($0["created_at"].text ?? "") < ($1["created_at"].text ?? "") }),
              let requestId = row["id"].text,
              let account = row["sender"]["id"].text ?? row["peer"]["id"].text else { return nil }
        let name = row["intro"]["name"].text ?? row["name"].text ?? ""
        let photo = row["intro"]["photo"]["data"].text.flatMap { Data(base64Encoded: $0) }
        return ScanNotice(requestId: requestId, accountId: account, name: name, photo: photo)
    }
}
