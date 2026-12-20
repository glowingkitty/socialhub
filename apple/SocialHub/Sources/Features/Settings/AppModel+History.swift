// Device-owned chat history on iPhone, iPad and Mac (docs/specs/chat-history.md): which history
// service the views use (the shared core for accounts, the fixture demo's stand-in, none for
// guests), the "Bring your chat history" prompt after signing in on a new device, saving the
// backup file through the system, and the native media cap (oldest media leaves this device
// first; messages never do).
//
// Web counterparts: frontend/src/lib/backend/real.ts (history), frontend/src/lib/history-prompt.ts,
// frontend/src/lib/pages/ChatsPage.tsx (HistoryBanner, HistorySetup), frontend/src/lib/demo-history.ts
import Foundation
import SocialHubKit
import os

private let historyLog = Logger(subsystem: "dev.socialhub.app", category: "chat-history")

extension AppModel {
    /// Backups and transfers: accounts on the live core, the demo's stand-in in the fixture demo,
    /// nothing for guests ("Backups and transfers are for accounts.").
    var history: (any HistoryService)? {
        if let live = guest.live {
            guard live.isSignedIn, live.status?.anonymous != true else { return nil }
            if let cached = liveHistory, cached.session === live { return cached }
            let made = LiveHistory(session: live, media: mediaStore)
            liveHistory = made
            return made
        }
        return historyDemo
    }

    /// After a log in, passkey, device link or recovery on this device (not after sign-up).
    func markHistorySetupDue() {
        HistoryLogic.setPromptDue(true)
        historyBannerDue = true
    }

    /// The banner's "Choose": the dialog opens and the banner is done.
    func chooseHistorySource() {
        historySetupDone()
        historySetupOpen = true
    }

    /// The banner's ×, or a source was chosen.
    func historySetupDone() {
        HistoryLogic.setPromptDue(false)
        historyBannerDue = false
    }

    /// Writes the encrypted backup file to a temporary file and hands it to the system (share
    /// sheet on iPhone and iPad, Finder on the Mac; the web downloads it). The temporary copy is
    /// removed after a while; the file itself is sealed by the core.
    func saveHistoryBackupFile(_ data: Data) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubBackup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(HistoryCopy.fileName())
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        PrivacyShare.present(url, removing: folder)
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(600))
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: Media cap (native only)

    /// Free space on this device for important data (nil when unknown).
    nonisolated static func freeSpace() -> Int64? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        #if os(iOS) || os(macOS)
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let free = values.volumeAvailableCapacityForImportantUsage {
            return free
        }
        #endif
        let available = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
        return available.map(Int64.init)
    }

    func setMediaCap(_ gb: Int) {
        MediaCacheCap.save(gb)
        mediaCapGB = MediaCacheCap.load()
        Task { await enforceMediaCap() }
    }

    /// Removes the oldest media from this device until the rest fits under the cap. Removed items
    /// show "Not available on this device" with "Request from your other device".
    func enforceMediaCap() async {
        let store = mediaStore
        let chosen = mediaCapGB
        let evicted = await Task.detached(priority: .utility) { () -> [MediaCacheCap.Item] in
            let items = MediaCacheCap.items(store.allEntries())
            let used = items.reduce(0) { $0 + $1.size }
            let cap = MediaCacheCap.effective(chosenGB: chosen, used: used, free: AppModel.freeSpace())
            let out = MediaCacheCap.evictions(items, cap: cap)
            for item in out { store.remove(item.chat, item.message, item.index) }
            return out
        }.value
        guard !evicted.isEmpty else { return }
        for item in evicted { ChatMediaCache.shared.removed(item.key) }
        mediaSync.storeRevision += 1
        historyLog.info("media cap: removed \(evicted.count, privacy: .public) old items") // i18n-ignore: OSLog diagnostic
    }
}
