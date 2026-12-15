// Call summaries (docs/specs/voice-transcription.md "Summaries", Marco 12 Dec 2026): the device that
// transcribed a call writes an AI summary on device when the call ends (a downloaded model
// in the app, behind `CallSummarizer`). When no device that could was in the call, the first
// participant's app that can writes it when it opens the chat. The summary is its own end-to-end
// encrypted chat message (core `call_summary_record`); web counterpart: CallSummary.tsx.
import Foundation

public extension CallCore {
    /// Every transcript message of `call` in a chat (handed-over parts included).
    func callTranscripts(_ chatId: String, call: String) -> [CallTranscriptRecord] { [] }
    /// The chat already has a summary for `call`.
    func callHasSummary(_ chatId: String, call: String) -> Bool { false }
    var callSelfName: String { L10n.Calls.you }
    /// A transcript speaker's name for the summary's input: account ids, app person ids ("me",
    /// "acct:…") alike; this account by its own name, so the summary reads the same for everyone.
    func callSpeakerName(_ id: String) -> String {
        if id == "me" { return callSelfName }
        let account = id.hasPrefix("acct:") ? String(id.dropFirst(5)) : id
        return account == callSelfId ? callSelfName : callMember(account).name
    }
}

@MainActor
public enum CallSummaryWriter {
    /// Summarizes `records` (one call's transcript parts) and sends the summary message. False when
    /// the transcript has no text, the model failed, or sending failed four times.
    @discardableResult
    public static func post(core: CallCore, summarizer: CallSummarizer, chatId: String, call: String,
                            records: [CallTranscriptRecord], sleep: LiveSleep = { try await Task.sleep(for: $0) }) async -> Bool {
        guard let model = summarizer.model, model != "apple", !records.contains(where: \.truncated) else { return false }
        let text = records.sorted { ($0.sections.first?.startedAt ?? 0) < ($1.sections.first?.startedAt ?? 0) }
            .map { $0.plainText(name: core.callSpeakerName) }.filter { !$0.isEmpty }.joined(separator: "\n")
        guard text.contains(where: { !$0.isWhitespace }),
              let raw = try? await summarizer.summarize(text) else { return false }
        let bullets = CallSummaryRecord.clean(raw)
        guard !bullets.isEmpty else { return false }
        for attempt in 0..<4 {
            do {
                _ = try await core.callOp("call_summary_record", [
                    "chat_id": .string(chatId), "call_id": .string(call), "model": .string(model),
                    "bullets": .array(bullets.map { .string($0) }),
                ])
                await core.callRefreshChat(chatId)
                return true
            } catch {
                try? await sleep(.milliseconds(800 * (attempt + 1)))
            }
        }
        return false
    }

    /// Calls in this chat with a transcript but no summary yet, that this account took part in
    /// (it speaks in the transcript, or wrote it), oldest first.
    public static func missing(_ messages: [(authorId: String, transcript: CallTranscriptRecord?, summary: CallSummaryRecord?)]) -> [String] {
        let summarized = Set(messages.compactMap { $0.summary?.model == "apple" ? nil : $0.summary?.call })
        var seen = Set<String>()
        return messages.compactMap { m -> String? in
            guard let t = m.transcript, let call = t.call, !summarized.contains(call),
                  m.authorId == "me" || t.sections.contains(where: { $0.lines.contains { $0.speaker == "me" } }),
                  seen.insert(call).inserted else { return nil }
            return call
        }
    }

    /// A chat opened on a device that can summarize: write the summaries still missing (point 5 of
    /// Marco's flow). One chat at a time per call id; at most `limit` per opening.
    private static var working = Set<String>()
    public static func catchUp(core: CallCore, summarizer: CallSummarizer?, chatId: String,
                               messages: [(authorId: String, transcript: CallTranscriptRecord?, summary: CallSummaryRecord?)], limit: Int = 3) async {
        guard let summarizer, summarizer.model != nil else { return }
        for call in missing(messages).prefix(limit) where !working.contains(call) {
            working.insert(call)
            defer { working.remove(call) }
            guard !core.callHasSummary(chatId, call: call) else { continue }
            let records = messages.compactMap { $0.transcript?.call == call ? $0.transcript : nil }
            await post(core: core, summarizer: summarizer, chatId: chatId, call: call, records: records)
        }
    }
}

extension LiveSession {
    public func callTranscripts(_ chatId: String, call: String) -> [CallTranscriptRecord] {
        chat(chatId)?.messages.compactMap { $0.callTranscript?.call == call ? $0.callTranscript : nil } ?? []
    }
    public func callHasSummary(_ chatId: String, call: String) -> Bool {
        chat(chatId)?.messages.contains { $0.callSummary?.model != "apple" && $0.callSummary?.call == call } ?? false
    }
    public var callSelfName: String { status?.accountUsername ?? L10n.Calls.you }
}
