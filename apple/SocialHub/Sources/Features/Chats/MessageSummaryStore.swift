// On-device summaries per message part (Marco, 14 Dec 2026; docs/specs/voice-transcription.md "Summaries").
// Automatic for long voice messages (and calls on the device that transcribed them); for any text
// message, voice message, call card or PDF on request ("Summarize" in the message menu). Made by Apple
// Intelligence on this device, then shared end-to-end encrypted with everyone in the chat (core
// `message_summary_record` / `call_summary_record`), so all their devices show it. Until it is shared
// (offline) it is kept sealed on this device and sent later. The server only ever sees ciphertext.
// Web counterparts: frontend/src/lib/summaries.ts and message-summary.ts.
import CryptoKit
import Foundation
import FoundationModels
import NaturalLanguage
import Observation
import SocialHubKit

/// The on-device model: Apple Intelligence (Foundation Models), or a fixed answer in UI tests.
@MainActor
enum OnDeviceSummary {
    enum Failure: Error { case unavailable, unusable }

    /// "apple" while this device can summarize now, else nil.
    static var model: String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHTestNoMessageSummary") { return nil }
        if testing { return "apple" }
        #endif
        guard #available(iOS 26, macOS 26, *), case .available = SystemLanguageModel.default.availability else { return nil }
        return "apple"
    }

    #if DEBUG
    private static var testing: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHTestVoiceSummary") || arguments.contains("-SHTestTextSummary")
            || arguments.contains("-SHTestCallSummary")
    }
    #endif

    /// One accepted paragraph (VoiceSummary.accept), retried once; long sources are summarised piece by
    /// piece first (map), then once more from those notes (reduce). `progress` gets 0…1.
    static func summarize(_ text: String, kind: VoiceSummary.Kind, progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws -> String {
        #if DEBUG
        if testing {
            try await Task.sleep(for: .milliseconds(400))
            progress(1)
            return kind == .call
                ? "Lena and you meet on Saturday at nine at the market. Lena brings the bikes and you bring coffee." // i18n-ignore: sample generated summary
                : "The repair workshop is on Saturday at ten in the ground-floor room. Omar brings the extension cord and a sewing kit is still needed." // i18n-ignore: sample generated summary
        }
        #endif
        guard #available(iOS 26, macOS 26, *), case .available = SystemLanguageModel.default.availability else { throw Failure.unavailable }
        let language = NLLanguageRecognizer.dominantLanguage(for: text).flatMap {
            Locale(identifier: "en").localizedString(forLanguageCode: $0.rawValue) // i18n-ignore: the model's prompt is English
        }
        let pieces = VoiceSummary.chunks(text).filter { $0.contains { !$0.isWhitespace } }
        var source = text
        if pieces.count > 1 {
            var notes: [String] = []
            for (index, piece) in pieces.enumerated() {
                try Task.checkCancellation()
                notes.append(try await respond(piece, kind: kind, language: language, sourceCharacters: piece.count))
                progress(Double(index + 1) / Double(pieces.count + 1))
            }
            source = notes.joined(separator: "\n")
        }
        for _ in 0..<2 {
            try Task.checkCancellation()
            let output = try await respond(source, kind: kind, language: language, sourceCharacters: text.count)
            if let accepted = VoiceSummary.accept(output, source: text, kind: kind) {
                progress(1)
                return accepted
            }
        }
        throw Failure.unusable
    }

    @available(iOS 26, macOS 26, *)
    private static func respond(_ passage: String, kind: VoiceSummary.Kind, language: String?, sourceCharacters: Int) async throws -> String {
        // A fresh session each time: the default SystemLanguageModel is the on-device model, with no tools.
        let session = LanguageModelSession(model: SystemLanguageModel.default,
                                           instructions: VoiceSummary.instructions(kind, language: language, sourceCharacters: sourceCharacters))
        return try await session.respond(to: passage).content
    }
}

/// Every part's summary state on this device (web `summaries.ts`). Keys: `chat/message/part`, where part
/// is `text`, `voice-N`, `pdf-N` or `call`.
@MainActor @Observable
final class MessageSummaryStore {
    static let shared = MessageSummaryStore()

    enum State: Equatable {
        case idle
        case working(Double?)
        case done(String)
        case failed
    }

    /// Shares a summary made here with everyone in the chat (nil in the demo, which has no server).
    typealias Share = @MainActor (String) async throws -> Void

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

    /// A summary made earlier on this device for exactly this source. One that could not be shared yet
    /// (offline) shows here and is shared now; a shared one shows from the chat instead.
    func load(_ key: String, context: String, share: Share?, sharedExists: Bool) async {
        guard state(key) == .idle || state(key) == .failed else { return }
        let bound = Self.digest(context)
        guard let note = Self.vault(key, bound: bound).load().flatMap({ try? JSONDecoder().decode(Note.self, from: $0) }),
              !note.shared, !sharedExists, state(key) == .idle || state(key) == .failed else { return }
        states[key] = .done(note.text)
        if let share { await publish(key, bound: bound, text: note.text, share: share) }
    }

    /// Makes (or remakes, replacing the old one) the summary of a part and shares it with the chat.
    /// `source` gives the text and may take a while (a PDF's pages), reporting its share of the progress.
    /// `stillWanted`: checked again before sharing, so a device does not resend when another one's
    /// automatic summary arrived meanwhile.
    func run(_ key: String, kind: VoiceSummary.Kind, context: String? = nil,
             source: @escaping @MainActor (@escaping @MainActor (Double) -> Void) async throws -> String,
             share: Share?, stillWanted: (@MainActor () -> Bool)? = nil) {
        running[key]?.task.cancel()
        let id = UUID()
        let previous = state(key)
        if case .working = previous {} else { before[key] = { if case .done = previous { return previous }; return .idle }() }
        states[key] = .working(nil)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.running[key]?.id == id { self.running[key] = nil } }
            let progress: @MainActor (Double) -> Void = { value in
                if !Task.isCancelled { self.states[key] = .working(value) }
            }
            do {
                let document = kind == .document
                // Only a PDF's pages take long to read: the rest shows "Summarising…" until the model reports.
                let text = try await source { done in if document { progress(done / 2) } }
                let summary = try await OnDeviceSummary.summarize(text, kind: kind) { done in progress(document ? 0.5 + done / 2 : done) }
                try Task.checkCancellation()
                if let stillWanted, !stillWanted() { self.states[key] = .idle; return }
                self.states[key] = .done(summary)
                let bound = Self.digest(context ?? text)
                try? Self.vault(key, bound: bound).save(JSONEncoder().encode(Note(text: summary, shared: false)))
                if let share { await self.publish(key, bound: bound, text: summary, share: share) }
            } catch {
                // Cancelled: cancel(_:) already showed the earlier state again.
                if !Task.isCancelled { self.states[key] = .failed }
            }
        }
        running[key] = (id, task)
    }

    private func publish(_ key: String, bound: String, text: String, share: Share) async {
        do {
            try await share(text)
            try? Self.vault(key, bound: bound).save(JSONEncoder().encode(Note(text: text, shared: true)))
            // From now on it shows from the chat, like on every other device.
            if state(key) == .done(text) { states[key] = .idle }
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

    private struct Note: Codable { var text: String; var shared: Bool }
    private static let service = "dev.socialhub.summaries"
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("SocialHub/summaries", isDirectory: true)
    }
    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private static func vault(_ key: String, bound: String) -> SealedChatListVault {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return SealedChatListVault(file: folder.appendingPathComponent(digest(key) + ".sealed"), service: service,
                                   context: Data("socialhub-summary:1:\(key):\(bound)".utf8))
    }
}

extension AppModel {
    /// How a summary made here reaches the chat: a message's part, or a call. `again` ("Summarize again")
    /// replaces the shown one for everyone. Nil without a server (the demo).
    func summaryShare(chatId: String, target: String, part: String, again: Bool) -> MessageSummaryStore.Share? {
        guard let live = guest.live else { return nil }
        return { text in
            _ = try await live.callOp("message_summary_record", [
                "chat_id": .string(chatId), "target": .string(target), "part": .string(part),
                "text": .string(text), "model": "apple", "again": .bool(again),
            ])
            await live.callRefreshChat(chatId)
        }
    }

    func callSummaryShare(chatId: String, call: String) -> MessageSummaryStore.Share? {
        guard let live = guest.live else { return nil }
        return { text in
            _ = try await live.callOp("call_summary_record", [
                "chat_id": .string(chatId), "call_id": .string(call), "model": "apple",
                "bullets": .array([.string(text)]), "again": true,
            ])
            await live.callRefreshChat(chatId)
        }
    }
}
