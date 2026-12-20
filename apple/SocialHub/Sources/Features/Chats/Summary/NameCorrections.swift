// i18n-ignore-file: cache keys and prompts, no UI strings.
import Foundation
import Observation
import SocialHubKit

/// Names on this device that help spell what was said. `shared` may appear in text that others read
/// (transcripts and summaries are shared with the chat): saved spaces and joined events only.
enum LocalNames {
    static var shared: [String] {
        let known = KnownNames.current()
        return known.spaces + known.events
    }
}

extension AppModel {
    /// Private names of recent contacts. Only for corrections kept on this device, never sent anywhere.
    var recentPrivateNames: [String] {
        var seen = Set<String>()
        return state.conversations
            .sorted { ($0.messages.last?.sentAt ?? .distantPast) > ($1.messages.last?.sentAt ?? .distantPast) }
            .prefix(20)
            .flatMap(\.personIds)
            .compactMap { person($0)?.privateName }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Asks the local model to fix misheard names in one transcript, once, in the summary queue.
    func correctNames(_ message: Message, index: Int, in chat: String, original: String) {
        let store = NameCorrections.shared
        let key = TranscriptStore.key(message.id, index)
        let names = LocalNames.shared + recentPrivateNames
        guard OnDeviceSummary.model != nil, store.needs(key),
              NameCorrection.mightApply(original, names: names) else { return }
        let queueKey = "\(chat)/\(message.id)/names-\(index)"
        MessageSummaryStore.shared.queue.submit(
            SummaryQueue.Item(key: queueKey, chat: chat, sentAt: message.sentAt ?? Date(), manual: false), id: queueKey
        ) {
            guard store.needs(key), let proposed = try? await OnDeviceSummary.correctNames(original, names: names),
                  !Task.isCancelled else { return }
            store.save(key, original: original,
                       corrected: NameCorrection.accept(original: original, corrected: proposed, names: names))
        }
    }
}

/// Corrections of this device, shown over the stored transcript, which stays as it was.
/// Name corrections of voice transcripts (original and corrected text): one sealed file
/// (`SocialHub/transcript-corrections.sealed`, Core/SecureStore.swift; data-inventory section 1),
/// never UserDefaults. An older build's UserDefaults copy moves here once and is removed.
@MainActor @Observable
final class NameCorrections {
    static let shared = NameCorrections()
    private struct Entry: Codable {
        var original: String
        /// Nil: looked at and left as it is (or restored by the reader).
        var corrected: String?
    }
    private static let legacyKey = "socialhub-transcript-corrections" // i18n-ignore: defaults key
    private let file = SealedFile(purpose: "transcript-corrections", name: "transcript-corrections.sealed")
    private var entries: [String: Entry]

    private init() {
        let decode = { (data: Data) in try? JSONDecoder().decode([String: Entry].self, from: data) }
        if let legacy = UserDefaults.standard.data(forKey: Self.legacyKey) {
            entries = (file.load().flatMap(decode) ?? [:]).merging(decode(legacy) ?? [:]) { kept, _ in kept }
            persist()
            UserDefaults.standard.removeObject(forKey: Self.legacyKey)
        } else {
            entries = file.load().flatMap(decode) ?? [:]
        }
    }

    func needs(_ key: String) -> Bool { entries[key] == nil }

    func corrected(_ key: String, original: String) -> String? {
        entries[key].flatMap { $0.original == original ? $0.corrected : nil }
    }

    func save(_ key: String, original: String, corrected: String?) {
        entries[key] = Entry(original: original, corrected: corrected)
        persist()
    }

    func restore(_ key: String) {
        entries[key]?.corrected = nil
        persist()
    }

    func clear() {
        entries = [:]
        file.clear()
        UserDefaults.standard.removeObject(forKey: Self.legacyKey)
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? file.save(data)
    }
}
