import Foundation

// AI summaries of chat messages (Marco, 14 Dec 2026; docs/specs/voice-transcription.md "Summaries").
// A summary of a voice message, a text message or a PDF is made on a participant's device and sent as
// an ordinary end-to-end encrypted chat message beside the original (core `message_summary_record`,
// `{target, part, text, model, again?}`). Every device of every participant shows it on the original.
// Web counterparts: frontend/src/lib/message-summary.ts `sharedSummaries`, summaries.ts.

/// A shared summary of message `target`'s `part` (`text`, `voice-0`, `pdf-0`), core `message_summary_ok`.
public struct MessageSummaryRecord: Codable, Hashable, Sendable {
    public var target: String
    public var part: String
    public var text: String
    /// "apple", "offline" or "browser": who made it, always on a participant's device.
    public var model: String
    /// Made with "Summarize again": it replaces the earlier one for everyone (the latest wins).
    public var again: Bool

    public init(target: String, part: String, text: String, model: String, again: Bool = false) {
        self.target = target; self.part = part; self.text = text; self.model = model; self.again = again
    }

    public var note: String { MessageSummaries.note(model) }

    /// Only what the core would send: anything else shows nothing.
    public static func received(_ json: JSONValue) -> MessageSummaryRecord? {
        guard let target = json["target"].string, !target.isEmpty, target.count <= 64,
              let part = json["part"].string, MessageSummaries.partOK(part),
              let text = json["text"].string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.count <= MessageSummaries.maxCharacters,
              let model = json["model"].string, MessageSummaries.models.contains(model) else { return nil }
        return MessageSummaryRecord(target: target, part: part, text: text, model: model, again: json["again"].bool == true)
    }
}

public enum MessageSummaries {
    public static let maxCharacters = 1_200
    public static let downloadableModels: Set<String> = [LocalSummaries.gemmaModel]
    public static let models: Set<String> = downloadableModels.union([LocalSummaries.appleModel, "apple", "offline", "browser",
                                                                        "qwen3.5-2b", "qwen3.5-0.8b"]) // no longer offered, still readable

    /// `text`, `voice-N` or `pdf-N` (N: one or two digits), like the core's `summary_part_ok`.
    public static func partOK(_ part: String) -> Bool {
        if part == "text" { return true }
        for prefix in ["voice-", "pdf-"] where part.hasPrefix(prefix) {
            let number = part.dropFirst(prefix.count)
            return !number.isEmpty && number.count <= 2 && number.allSatisfy(\.isASCII) && number.allSatisfy(\.isNumber)
        }
        return false
    }

    /// Model attribution for supported summaries.
    public static func note(_ model: String) -> String {
        switch model {
        case "gemma-4-e2b": L10n.Voice.summaryProcessed(model: "Gemma 4 E2B") // i18n-ignore: model name
        case "afm-core-advanced": L10n.Voice.summaryProcessed(model: "Apple Intelligence") // i18n-ignore: model name
        case "qwen3.5-2b": L10n.Voice.summaryProcessed(model: "Qwen3.5 2B") // i18n-ignore: model name
        case "qwen3.5-0.8b": L10n.Voice.summaryProcessed(model: "Qwen3.5 0.8B") // i18n-ignore: model name
        case "browser": L10n.Calls.summaryNoteBrowser
        default: L10n.Calls.summaryNoteOffline
        }
    }

    /// The chat's shared summaries by "messageId/part": the latest made with "Summarize again", else the
    /// first one (several devices may have raced). Deleted ones are skipped.
    public static func shared(_ messages: [Message]) -> [String: MessageSummaryRecord] {
        var chosen: [String: MessageSummaryRecord] = [:]
        for message in messages {
            guard let summary = message.messageSummary, summary.model != "apple", message.details?.deleted != true else { continue }
            let key = "\(summary.target)/\(summary.part)"
            if chosen[key] == nil || summary.again { chosen[key] = summary }
        }
        return chosen
    }

    /// The part "Summarize" works on: the voice message, else the PDF, else the text (web `messageSummaryPart`).
    public static func part(of message: Message) -> String? {
        guard message.details?.deleted != true, message.sticker == nil, message.callTranscript == nil,
              message.callSummary == nil, message.messageSummary == nil, message.call == nil, message.system == nil else { return nil }
        let media = message.media ?? []
        if let voice = media.firstIndex(where: { $0.kind == .audio }) { return "voice-\(voice)" }
        if let pdf = media.firstIndex(where: { isPDF($0) }) { return "pdf-\(pdf)" }
        return VoiceSummary.isEligible(text: message.text) ? "text" : nil
    }

    public static func isPDF(_ item: ChatMedia) -> Bool {
        item.kind == .file && (item.mime == "application/pdf" || (item.filename ?? "").lowercased().hasSuffix(".pdf"))
    }

    /// The newest message that is not a shared summary (chat list preview, reply reminders).
    public static func lastVisible(_ messages: [Message]) -> Message? {
        messages.last { $0.messageSummary == nil && $0.callSummary == nil }
    }
}
