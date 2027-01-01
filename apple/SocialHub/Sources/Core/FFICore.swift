// The shared Rust client core through its C ABI (crate socialhub-apple-core, header
// apple/CoreHeaders/SocialHubCore/SocialHubCore.h, Clang module `SocialHubCore` from
// build/core/SocialHubCore.xcframework). One handle, used from one serial queue: calls block on
// the network, so they never run on the main thread or the Swift cooperative pool. Every
// returned string and byte buffer is freed with `sh_string_free` / `sh_bytes_free`.
//
// Web counterparts: frontend/src/lib/backend/core.worker.ts (the WASM core in a Worker; `profile_image` bytes)
import Foundation
import os
import SocialHubKit
#if canImport(SocialHubCore)
import SocialHubCore

/// The core handle; only used on the core's serial queue (and freed in deinit).
private struct CoreHandle: @unchecked Sendable {
    let raw: OpaquePointer
}

final class FFICore: CoreBridge, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.socialhub.core", qos: .userInitiated)
    private let handle: CoreHandle

    init(apiURL: String) throws {
        #if os(watchOS)
        let value = apiURL.withCString { sh_core_new_watch($0, WatchNetwork.request) }
        #else
        let value = apiURL.withCString { sh_core_new($0) }
        #endif
        guard let raw = value else { throw CoreError("invalid_api_url") }
        handle = CoreHandle(raw: raw)
    }

    deinit { sh_core_free(handle.raw) }

    /// Runs `body` on the core's queue and resumes the caller with its result.
    private func run<T: Sendable>(cancellable: Bool = false,
                                  _ body: @escaping @Sendable (OpaquePointer) throws -> T) async throws -> T {
        let handle = self.handle
        let cancelled = cancellable ? OSAllocatedUnfairLock(initialState: false) : nil
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
                queue.async {
                    continuation.resume(with: Result {
                        if cancelled?.withLock({ $0 }) == true { throw CancellationError() }
                        return try body(handle.raw)
                    })
                }
            }
        } onCancel: {
            cancelled?.withLock { $0 = true }
        }
    }

    /// Takes ownership of a returned C string.
    private static func take(_ pointer: UnsafeMutablePointer<CChar>?) -> String? {
        guard let pointer else { return nil }
        defer { sh_string_free(pointer) }
        return String(cString: pointer)
    }

    /// `{"ok":true,"result":…}` → result; `{"ok":false,"error":"…"}` → CoreError.
    private static func unwrap(_ pointer: UnsafeMutablePointer<CChar>?) throws -> JSONValue {
        guard let text = take(pointer) else { throw CoreError("core_no_result") }
        let envelope: JSONValue
        do { envelope = try JSONValue.parse(text) } catch { throw CoreError("core_invalid_envelope") }
        if envelope["ok"].bool == true { return envelope["result"] }
        throw CoreError(envelope["error"].string ?? "core_failed")
    }

    /// What Home shows (crates/socialhub-home through `sh_home`; docs/specs/home.md). Pure and quick.
    static func home(_ op: String, _ input: JSONValue) throws -> JSONValue {
        try op.withCString { op in try input.jsonText.withCString { try unwrap(sh_home(op, $0)) } }
    }

    #if !os(watchOS)
    /// Where nobody speaks in 16 kHz mono `samples` (crates/socialhub-vad through `sh_voice_pause_cuts`;
    /// docs/specs/chat-files.md "Pauses"). Runs on the calling thread: call it off the main actor.
    static func voicePauses(_ samples: [Float]) throws -> VoicePauses {
        let result = try samples.withUnsafeBufferPointer { buffer in
            try unwrap(sh_voice_pause_cuts(buffer.baseAddress, buffer.count))
        }
        guard let duration = result["duration"].double, let pairs = result["cuts"].array else { throw CoreError("voice_pauses_invalid") }
        return VoicePauses(duration: duration, cuts: pairs.compactMap { pair in
            guard let start = pair.array?.first?.double, let end = pair.array?.last?.double else { return nil }
            return VoicePauses.Cut(start: start, end: end)
        })
    }

    static func fetchLinkPreview(_ address: URL) async throws -> ChatLinkPreview? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ChatLinkPreview?, Error>) in
            // A third-party site can be slow. Its fetch never queues behind chat operations
            // or holds up the authenticated core's serial queue.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try address.absoluteString.withCString {
                        ChatLinkPreview(wire: try Self.unwrap(sh_core_link_preview($0)))
                    }
                })
            }
        }
    }
    #endif

    func call(_ op: String, _ args: JSONValue, bytes: Data?) async throws -> JSONValue {
        let json = args.isNull ? "{}" : args.jsonText
        return try await run(cancellable: op == "chat_send" || op == "chat_send_media") { handle in
            try op.withCString { op in
                try json.withCString { json in
                    if let bytes {
                        return try bytes.withUnsafeBytes { raw in
                            let base = raw.bindMemory(to: UInt8.self).baseAddress
                            return try Self.unwrap(sh_core_call(handle, op, json, base, raw.count))
                        }
                    }
                    return try Self.unwrap(sh_core_call(handle, op, json, nil, 0))
                }
            }
        }
    }

    /// No core handle and no queue: pure signing from material the session keeps in memory.
    func qrCodes(material: JSONValue, nowMs: Double, count: Int) throws -> JSONValue {
        try material.jsonText.withCString { try Self.unwrap(sh_qr_codes($0, nowMs, count)) }
    }

    func restore(record: JSONValue, master: String) async throws -> JSONValue {
        let text = record.jsonText
        return try await run { handle in
            try text.withCString { record in
                try master.withCString { master in try Self.unwrap(sh_core_restore(handle, record, master)) }
            }
        }
    }

    func takeJournal() async -> JSONValue? {
        let text: String?? = try? await run { handle in Self.take(sh_core_take_journal(handle)) }
        guard let text = text ?? nil else { return nil }
        return try? JSONValue.parse(text)
    }

    func master() async -> String? {
        let master: String?? = try? await run { handle in Self.take(sh_core_master(handle)) }
        return master ?? nil
    }

    func chatFile(chat: String, message: String) async throws -> Data {
        try await run { handle in
            try chat.withCString { chat in
                try message.withCString { message in
                    var length = 0
                    var error: UnsafeMutablePointer<CChar>?
                    guard let bytes = sh_core_chat_file(handle, chat, message, &length, &error) else {
                        throw CoreError(Self.take(error) ?? "chat_file_failed")
                    }
                    defer { sh_bytes_free(bytes, length) }
                    return Data(bytes: bytes, count: length)
                }
            }
        }
    }

    func chatBackupFile() async throws -> Data {
        try await run { handle in
            var length = 0
            var error: UnsafeMutablePointer<CChar>?
            guard let bytes = sh_core_chat_backup_file(handle, &length, &error) else {
                throw CoreError(Self.take(error) ?? "chat_backup_failed")
            }
            defer { sh_bytes_free(bytes, length) }
            return Data(bytes: bytes, count: length)
        }
    }

    func relayAckPending() async -> Bool {
        (try? await call("relay_ack_pending", [:], bytes: nil))?.bool == true
    }

    func contactPhoto(id: String) async throws -> Data {
        try await run { handle in
            try id.withCString { id in
                var length = 0
                var error: UnsafeMutablePointer<CChar>?
                guard let bytes = sh_core_contact_photo(handle, id, &length, &error) else {
                    throw CoreError(Self.take(error) ?? "contact_photo_failed")
                }
                defer { sh_bytes_free(bytes, length) }
                return Data(bytes: bytes, count: length)
            }
        }
    }
    func postMedia(post: String, index: Int, part: String) async throws -> Data {
        try await run { handle in
            try post.withCString { post in
                try part.withCString { part in
                    var length = 0
                    var error: UnsafeMutablePointer<CChar>?
                    guard let bytes = sh_core_post_media(handle, post, index, part, &length, &error) else {
                        throw CoreError(Self.take(error) ?? "post_media_failed")
                    }
                    defer { sh_bytes_free(bytes, length) }
                    return Data(bytes: bytes, count: length)
                }
            }
        }
    }

    func chatMedia(chat: String, message: String, index: Int, part: String) async throws -> Data {
        try await run { handle in
            try chat.withCString { chat in
                try message.withCString { message in
                    try part.withCString { part in
                        var length = 0
                        var error: UnsafeMutablePointer<CChar>?
                        guard let bytes = sh_core_chat_media(handle, chat, message, index, part, &length, &error) else {
                            throw CoreError(Self.take(error) ?? "chat_media_failed")
                        }
                        defer { sh_bytes_free(bytes, length) }
                        return Data(bytes: bytes, count: length)
                    }
                }
            }
        }
    }

    func groupPhoto(chat: String, size: String) async throws -> Data {
        try await run { handle in
            try chat.withCString { chat in
                try size.withCString { size in
                    var length = 0
                    var error: UnsafeMutablePointer<CChar>?
                    guard let bytes = sh_core_group_photo(handle, chat, size, &length, &error) else {
                        throw CoreError(Self.take(error) ?? "group_photo_failed")
                    }
                    defer { sh_bytes_free(bytes, length) }
                    return Data(bytes: bytes, count: length)
                }
            }
        }
    }

    func stickerBytes(id: String, part: String) async throws -> Data {
        try await run { handle in
            try id.withCString { id in
                try part.withCString { part in
                    var length = 0
                    var error: UnsafeMutablePointer<CChar>?
                    guard let bytes = sh_core_sticker_bytes(handle, id, part, &length, &error) else {
                        throw CoreError(Self.take(error) ?? "sticker_bytes_failed")
                    }
                    defer { sh_bytes_free(bytes, length) }
                    return Data(bytes: bytes, count: length)
                }
            }
        }
    }

    /// One part of an opened synced draft's item (docs/specs/posting.md "Drafts").
    func draftMedia(handle mediaHandle: String, part: String) async throws -> Data {
        try await run { handle in
            try mediaHandle.withCString { mediaHandle in
                try part.withCString { part in
                    var length = 0
                    var error: UnsafeMutablePointer<CChar>?
                    guard let bytes = sh_core_draft_media(handle, mediaHandle, part, &length, &error) else {
                        throw CoreError(Self.take(error) ?? "draft_media_failed")
                    }
                    defer { sh_bytes_free(bytes, length) }
                    return Data(bytes: bytes, count: length)
                }
            }
        }
    }

    func chatSticker(chat: String, message: String, part: String) async throws -> Data {
        try await run { handle in
            try chat.withCString { chat in
                try message.withCString { message in
                    try part.withCString { part in
                        var length = 0
                        var error: UnsafeMutablePointer<CChar>?
                        guard let bytes = sh_core_chat_sticker(handle, chat, message, part, &length, &error) else {
                            throw CoreError(Self.take(error) ?? "chat_sticker_failed")
                        }
                        defer { sh_bytes_free(bytes, length) }
                        return Data(bytes: bytes, count: length)
                    }
                }
            }
        }
    }

    func telegramStickerFile(fileId: String, ticket: String) async throws -> Data {
        try await run { handle in
            try fileId.withCString { fileId in
                try ticket.withCString { ticket in
                    var length = 0
                    var error: UnsafeMutablePointer<CChar>?
                    guard let bytes = sh_core_telegram_sticker_file(handle, fileId, ticket, &length, &error) else {
                        throw CoreError(Self.take(error) ?? "telegram_error")
                    }
                    defer { sh_bytes_free(bytes, length) }
                    return Data(bytes: bytes, count: length)
                }
            }
        }
    }

    func profileImage(person: String, kind: String, size: String) async throws -> Data {
        try await run { handle in
            try person.withCString { person in
                try kind.withCString { kind in
                    try size.withCString { size in
                        var length = 0
                        var error: UnsafeMutablePointer<CChar>?
                        guard let bytes = sh_core_profile_image(handle, person, kind, size, &length, &error) else {
                            throw CoreError(Self.take(error) ?? "profile_image_failed")
                        }
                        defer { sh_bytes_free(bytes, length) }
                        return Data(bytes: bytes, count: length)
                    }
                }
            }
        }
    }

    func profileBackground(person: String, kind: String, size: String) async throws -> Data {
        try await run { handle in
            try person.withCString { person in
                try kind.withCString { kind in
                    try size.withCString { size in
                        var length = 0
                        var error: UnsafeMutablePointer<CChar>?
                        guard let bytes = sh_core_profile_background(handle, person, kind, size, &length, &error) else {
                            throw CoreError(Self.take(error) ?? "profile_background_failed")
                        }
                        defer { sh_bytes_free(bytes, length) }
                        return Data(bytes: bytes, count: length)
                    }
                }
            }
        }
    }
}
#endif
