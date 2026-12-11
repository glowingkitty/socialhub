// Cross-posting through Buffer on the live core (docs/specs/crossposting.md). Every op is the
// web's core op with the same arguments: the core keeps the key in the end-to-end encrypted
// settings, checks the platforms' limits and sends through SocialHub's server (which passes the
// key to Buffer for that one request and never stores it). Nothing of that is done in Swift.
//
// Web counterparts: frontend/src/lib/backend/real.ts (`crosspost`), frontend/src/lib/crosspost.ts.
import Foundation

extension LiveSession {
    /// The account's Buffer connection (never the key, only its last four characters).
    public func bufferConnection() async throws -> BufferConnection {
        BufferConnection(try await call("buffer"))
    }

    /// Checks the key with Buffer, lists its channels and stores it in the encrypted settings.
    public func connectBuffer(key: String, provider: CrosspostProvider = .buffer, target: String = "") async throws -> BufferConnection {
        BufferConnection(try await call("buffer_connect", ["key": .string(key), "provider": .string(provider.rawValue), "target": .string(target)]))
    }

    /// Reads the channels again (after connecting one in Buffer).
    public func refreshBuffer(accountId: String? = nil) async throws -> BufferConnection {
        BufferConnection(try await call("buffer_refresh", accountId.map { ["id": .string($0)] } ?? [:]))
    }

    /// The default channels and/or "post now" or "add to queue" (remembered for every device).
    public func chooseBuffer(defaults: [String]? = nil, mode: CrosspostMode? = nil) async throws -> BufferConnection {
        var args: [String: JSONValue] = [:]
        if let defaults { args["defaults"] = .array(defaults.map(JSONValue.string)) }
        if let mode { args["mode"] = .string(mode.rawValue) }
        return BufferConnection(try await call("buffer_choose", .object(args)))
    }

    /// Removes the key from the settings (all devices).
    public func disconnectBuffer(accountId: String? = nil) async throws -> BufferConnection {
        BufferConnection(try await call("buffer_disconnect", accountId.map { ["id": .string($0)] } ?? [:]))
    }

    /// What each chosen channel would refuse. `media`: "image" or "video" per attachment.
    public func checkCrosspost(channels: [String], text: String, media: [String]) async throws -> [String: [CrosspostProblem]] {
        CrosspostProblem.parse(try await call("crosspost_check", [
            "channels": .array(channels.map(JSONValue.string)), "text": .string(text),
            "media": .array(media.map(JSONValue.string)),
        ]))
    }

    /// Uses the size, format and duration of the prepared bytes.
    public func checkCrosspost(channels: [String], text: String, prepared: [PreparedPostMedia]) async throws -> [String: [CrosspostProblem]] {
        let media = prepared.map { item -> JSONValue in
            let mime = switch item.fileExtension.lowercased() {
            case "mp4", "m4v": "video/mp4"
            case "mov": "video/quicktime"
            case "webm": "video/webm"
            case "gif": "image/gif"
            case "png": "image/png"
            case "webp": "image/webp"
            default: "image/jpeg"
            }
            return .object([
                "kind": .string(item.kind.rawValue), "mime": .string(mime),
                "size": .number(Double(item.fileBytes)), "duration": item.duration.map(JSONValue.number) ?? .null,
            ])
        }
        return CrosspostProblem.parse(try await call("crosspost_check", [
            "channels": .array(channels.map(JSONValue.string)), "text": .string(text), "media": .array(media),
        ]))
    }

    /// After a public post is published (or while it waits for review: then `waiting`).
    public func crosspost(postId: String, channels: [String], mode: CrosspostMode) async throws -> CrosspostResult {
        CrosspostResult(try await call("crosspost", [
            "post_id": .string(postId), "channels": .array(channels.map(JSONValue.string)), "mode": .string(mode.rawValue),
        ]))
    }

    public func retryCrosspost(postId: String, channels: [String]) async throws -> CrosspostResult {
        CrosspostResult(try await call("crosspost_retry", [
            "post_id": .string(postId), "channels": .array(channels.map(JSONValue.string)),
        ]))
    }

    /// Sends cross-posts whose post was published since (held for review, app closed); the post ids.
    @discardableResult
    public func resumeCrossposts() async throws -> [String] {
        (try await call("crosspost_resume")["sent"].array ?? []).compactMap(\.text)
    }

    /// Updated delivery and moderation releases returned by the same device-owned resume request.
    public func resumeCrosspostResults() async throws -> [String: [CrosspostRow]] {
        (try await call("crosspost_resume"))["results"].object?.mapValues(CrosspostRow.list) ?? [:]
    }

    /// A post's results (author only).
    public func crossposts(postId: String) async throws -> [CrosspostRow] {
        CrosspostRow.list(try await call("crossposts", ["post_id": .string(postId)])["crossposts"])
    }
}
