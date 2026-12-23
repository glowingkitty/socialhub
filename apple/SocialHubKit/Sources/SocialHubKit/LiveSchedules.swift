// Scheduling uses the shared Rust core. Web counterparts: backend/real.ts and scheduled-messages.ts.
import Foundation

public struct ScheduledItem: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable {
        case scheduled, sent, failed
        case waitingForSender = "waiting_for_sender"
        case sentLate = "sent_late"
    }

    public var id: String
    public var chatId: String?
    public var due: Date
    public var status: Status
    public var text: String?
    public var revision: Int
    public var replyTo: String?
    public var demoPost: Post?

    public init(id: String, chatId: String?, due: Date, status: Status = .scheduled,
                text: String?, revision: Int = 0, replyTo: String? = nil) {
        self.id = id
        self.chatId = chatId
        self.due = due
        self.status = status
        self.text = text
        self.revision = revision
        self.replyTo = replyTo
    }

    public init?(_ value: JSONValue) {
        guard let id = value["id"].text,
              let at = (value["due_at"].text ?? value["scheduled_at"].text).flatMap(ChatActions.date) else { return nil }
        self.init(id: id, chatId: value["chat_id"].text, due: at,
                  status: Status(rawValue: value["status"].string ?? "") ?? .failed,
                  text: value["body"]["text"].string ?? value["text"].string,
                  revision: value["revision"].int ?? 0, replyTo: value["body"]["reply_to"].text)
    }

    public static let maxAdvance: TimeInterval = 30 * 86_400

    public static func accepts(_ date: Date, now: Date) -> Bool {
        date > now && date.timeIntervalSince(now) <= maxAdvance
    }
}

extension LiveSession {
    @discardableResult
    public func refreshScheduledMessages() async throws -> Int {
        guard (isSignedIn || status?.guestOnline == true), !schedulingRefresh else { return 0 }
        schedulingRefresh = true
        defer { schedulingRefresh = false }
        let current = try await call("scheduled_messages")["items"].array ?? []
        var refreshed = 0
        for item in current where item["status"].string == "waiting_for_sender" {
            if Task.isCancelled { break }
            guard let id = item["id"].text, let chat = item["chat_id"].text, item["body"]["text"].string != nil else { continue }
            let request: JSONValue = ["id": .string(id), "chat_id": .string(chat), "revision": item["revision"]]
            if (try? await call("message_schedule_prepare", request)) != nil { refreshed += 1 }
        }
        let items = refreshed > 0 ? try await call("scheduled_messages")["items"].array ?? [] : current
        scheduledMessages = items.compactMap(ScheduledItem.init)
        return refreshed
    }

    public func scheduleMessage(in chat: String, text: String, due: Date, item: ScheduledItem? = nil,
                                replyTo: String? = nil, preview: JSONValue? = nil, mentions: [JSONValue] = []) async throws {
        var request: [String: JSONValue] = [
            "chat_id": .string(chat), "text": .string(text),
            "due_at": .string(due.ISO8601Format()), "mentions": .array(mentions),
        ]
        if let item {
            request["id"] = .string(item.id)
            request["revision"] = .number(Double(item.revision))
        }
        if let preview { request["link_preview"] = preview }
        if let reply = replyTo ?? item?.replyTo { request["reply_to"] = .string(reply) }
        try await call("message_schedule_prepare", .object(request))
        try await refreshScheduledMessages()
    }

    public func cancelScheduledMessage(_ id: String) async throws {
        try await call("message_schedule_cancel", ["id": .string(id)])
        scheduledMessages.removeAll { $0.id == id }
    }

    public func scheduledPosts() async throws -> [ScheduledItem] {
        let response = try await call("scheduled_posts")
        return (response["items"].array ?? []).compactMap(ScheduledItem.init)
    }

    public func updateScheduledPost(_ id: String, text: String?, due: Date) async throws {
        var args: [String: JSONValue] = ["id": .string(id), "scheduled_at": .string(due.ISO8601Format())]
        if let text { args["text"] = .string(text) }
        try await call("post_reschedule", .object(args))
    }

    /// "Post now" on a scheduled post (core `post_publish_now`): published at once; its Buffer
    /// accounts get it now too. The feed is reloaded so it shows as "Your latest post".
    public func publishScheduledNow(_ id: String) async throws {
        try await call("post_publish_now", ["id": .string(id)])
        try? await refreshFeed()
    }

    public func cancelScheduledPost(_ id: String) async throws {
        try await call("post_schedule_cancel", ["id": .string(id)])
    }

    public func scheduleBuffer(postId: String, channels: [String]) async throws -> Bool {
        let result = CrosspostResult(try await call("crosspost", [
            "post_id": .string(postId), "channels": .array(channels.map(JSONValue.string)), "mode": .string("schedule"),
        ]))
        return channels.allSatisfy { id in result.rows.contains { $0.channelId == id && $0.status == .queued } }
    }
}
