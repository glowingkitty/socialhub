// On-device summaries per message part (Marco, 14 Dec 2026; docs/specs/voice-transcription.md "Summaries").
// Automatic for long voice messages (and calls on the device that transcribed them); for any text
// message, voice message, call card or PDF on request ("Summarize" in the message menu). Made by a downloaded
// model on this device, then shared end-to-end encrypted with everyone in the chat (core
// `message_summary_record` / `call_summary_record`), so all their devices show it. Until it is shared
// (offline) it is kept sealed on this device and sent later. The server only ever sees ciphertext.
// Web counterparts: frontend/src/lib/summaries.ts and message-summary.ts.
import CryptoKit
import Foundation
import Observation
import SocialHubKit

/// Every part's summary state on this device (web `summaries.ts`). Keys: `chat/message/part`, where part
/// is `text`, `voice-N`, `pdf-N` or `call`.
@MainActor @Observable
final class MessageSummaryStore {
    static let shared = MessageSummaryStore()

    private init() {
        // The entire earlier note directory held unlabelled Apple Intelligence outputs.
        try? FileManager.default.removeItem(at: Self.folder.deletingLastPathComponent().appending(path: "summaries"))
    }

    enum State: Equatable {
        case idle
        case working(OnDeviceSummary.Phase)
        case done(OnDeviceSummary.Output)
        case failed(VoiceSummary.Failure)
    }

    /// Shares a summary made here with everyone in the chat (nil in the demo, which has no server).
    typealias Share = @MainActor (OnDeviceSummary.Output, Bool) async throws -> Void

    private(set) var states: [String: State] = [:]
    /// "Summarize" taps per part: the view holding its text starts the work.
    private(set) var requests: [String: Int] = [:]
    @ObservationIgnored private var running: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var before: [String: State] = [:]

    static func key(_ chat: String, _ message: String, _ part: String) -> String { "\(chat)/\(message)/\(part)" }

    func state(_ key: String) -> State { states[key] ?? .idle }
    func requestCount(_ key: String) -> Int { requests[key] ?? 0 }
    func isWorking(_ key: String) -> Bool { if case .working = state(key) { return true }; return false }

    func request(_ key: String) { requests[key, default: 0] += 1 }

    /// Stops at once: the earlier summary (if any) shows again; a late answer is dropped.
    func cancel(_ key: String) {
        guard let run = running.removeValue(forKey: key) else { return }
        run.task.cancel()
        states[key] = before[key] ?? .idle
    }

    func interruptForBackground() {
        for key in Array(running.keys) where isWorking(key) {
            cancel(key)
            states[key] = .failed(.interrupted)
            OnDeviceSummary.record(.interrupted)
        }
    }

    /// A summary made earlier on this device for exactly this source. One that could not be shared yet
    /// (offline) shows here and is shared now; a shared one shows from the chat instead.
    func load(_ key: String, context: String, share: Share?, sharedExists: Bool) async {
        guard running[key] == nil, !isWorking(key) else { return }
        let bound = Self.digest(context)
        guard let note = Self.vault(key, bound: bound).load().flatMap({ try? JSONDecoder().decode(Note.self, from: $0) }),
              !note.shared, note.again || !sharedExists else { return }
        states[key] = .done(note.output)
        if let share { await publish(key, bound: bound, note: note, share: share) }
    }

    /// Makes (or remakes, replacing the old one) the summary of a part and shares it with the chat.
    /// `source` gives the text and may take a while (a PDF's pages), reporting its share of the progress.
    /// `stillWanted`: checked again before sharing, so a device does not resend when another one's
    /// automatic summary arrived meanwhile.
    func run(_ key: String, kind: VoiceSummary.Kind, context: String? = nil,
             source: @escaping @MainActor (@escaping @MainActor (Double) -> Void) async throws -> String,
             share: Share?, again: Bool = false, stillWanted: (@MainActor () -> Bool)? = nil) {
        guard let model = OnDeviceSummary.model else { return }
        running[key]?.task.cancel()
        let id = UUID()
        let previous = state(key)
        if case .working = previous {} else { before[key] = { if case .done = previous { return previous }; return .idle }() }
        states[key] = .working(kind == .document ? .reading(nil) : .loading)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.running[key]?.id == id { self.running[key] = nil } }
            let progress: @MainActor @Sendable (OnDeviceSummary.Phase) -> Void = { phase in
                guard self.running[key]?.id == id, case .working(let current) = self.state(key) else { return }
                if case .generating(let old?) = current, case .generating(let next) = phase, (next ?? 0) < old { return }
                self.states[key] = .working(phase)
            }
            do {
                let text = try await source { done in if kind == .document { progress(.reading(done)) } }
                try Task.checkCancellation()
                let summary = try await OnDeviceSummary.summarize(text, kind: kind, model: model, progress: progress)
                try Task.checkCancellation()
                if let stillWanted, !stillWanted() { self.states[key] = .idle; return }
                self.states[key] = .done(summary)
                let bound = Self.digest(context ?? text)
                let note = Note(output: summary, shared: false, again: again)
                try? Self.vault(key, bound: bound).save(JSONEncoder().encode(note))
                if let share { await self.publish(key, bound: bound, note: note, share: share) }
            } catch is CancellationError {
                if self.running[key]?.id == id { self.states[key] = self.before[key] ?? .idle }
            } catch {
                guard self.running[key]?.id == id, !Task.isCancelled else { return }
                let failure = error as? VoiceSummary.Failure ?? .source
                if !(error is VoiceSummary.Failure) { OnDeviceSummary.record(failure) }
                self.states[key] = .failed(failure)
            }
        }
        running[key] = (id, task)
    }

    @ObservationIgnored private var publishing = Set<String>()

    private func publish(_ key: String, bound: String, note: Note, share: Share) async {
        guard publishing.insert(key).inserted else { return }
        defer { publishing.remove(key) }
        do {
            try await share(note.output, note.again)
            guard state(key) == .done(note.output) else { return }
            var sent = note
            sent.shared = true
            try? Self.vault(key, bound: bound).save(JSONEncoder().encode(sent))
            // From now on it shows from the chat, like on every other device.
            states[key] = .idle
        } catch {
            // Offline: it stays here, marked unshared, and goes out the next time this message shows.
        }
    }

    /// Forgets everything (sign-out).
    func clear() {
        for run in running.values { run.task.cancel() }
        running = [:]; states = [:]; requests = [:]; before = [:]
        SealedChatListVault(file: Self.folder, service: Self.service).clear()
    }

    // MARK: Sealed notes

    private struct Note: Codable { var output: OnDeviceSummary.Output; var shared: Bool; var again: Bool }
    private static let service = "dev.socialhub.summaries"
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SocialHub/summaries-v2", isDirectory: true)
    }
    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private static func vault(_ key: String, bound: String) -> SealedChatListVault {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return SealedChatListVault(file: folder.appendingPathComponent(digest(key) + ".sealed"), service: service,
                                   context: Data("socialhub-summary:2:\(key):\(bound)".utf8))
    }
}

extension AppModel {
    /// How a summary made here reaches the chat: a message's part, or a call. `again` ("Summarize again")
    /// replaces the shown one for everyone. Nil without a server (the demo).
    func summaryShare(chatId: String, target: String, part: String) -> MessageSummaryStore.Share? {
        guard let live = guest.live else { return nil }
        return { output, again in
            _ = try await live.callOp("message_summary_record", [
                "chat_id": .string(chatId), "target": .string(target), "part": .string(part),
                "text": .string(output.text), "model": .string(output.model), "again": .bool(again),
            ])
            await live.callRefreshChat(chatId)
        }
    }

    func callSummaryShare(chatId: String, call: String) -> MessageSummaryStore.Share? {
        guard let live = guest.live else { return nil }
        return { output, again in
            _ = try await live.callOp("call_summary_record", [
                "chat_id": .string(chatId), "call_id": .string(call), "model": .string(output.model),
                "bullets": .array([.string(output.text)]), "again": .bool(again),
            ])
            await live.callRefreshChat(chatId)
        }
    }
}
