// Offline (docs/specs/offline.md): the offline banner, the refresh when the network comes back,
// and the newest posts, events and spaces kept sealed on this device for offline viewing
// (kit FeedCache.swift; vault Core/ChatListVault.swift `feed()`). Chats render their history
// from the encrypted core journal (kit LiveSession `readChat`).
//
// Web counterparts: frontend/src/lib/offline.ts, frontend/src/lib/backend/feed-cache.ts,
// frontend/src/lib/components/OfflineBanner.tsx
import Foundation
import Network
import Observation
import os
import SocialHubKit

/// Whether this device has a network path (NWPathMonitor). `-SHOffline` (UI tests, screenshots)
/// starts offline.
@MainActor
@Observable
final class Connectivity {
    private(set) var offline = ProcessInfo.processInfo.arguments.contains("-SHOffline")
    @ObservationIgnored var onReconnect: (@MainActor () -> Void)?
    @ObservationIgnored private var monitor: NWPathMonitor?

    func start() {
        guard monitor == nil, !ProcessInfo.processInfo.arguments.contains("-SHOffline") else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in self?.update(offline: offline) }
        }
        monitor.start(queue: DispatchQueue(label: "dev.socialhub.connectivity", qos: .utility))
    }

    func update(offline next: Bool) {
        guard next != offline else { return }
        offline = next
        if !next { onReconnect?() }
    }
}

extension AppModel {
    private static let offlineLog = Logger(subsystem: "dev.socialhub.app", category: "offline")

    /// UI tests start from nothing (and never touch the real Keychain item).
    static let feedVault: ChatListVault = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        ? MemoryChatListVault() : SealedChatListVault.feed()

    func startConnectivity() {
        guest.live?.networkAvailable = { [weak self] in self?.connectivity.offline != true }
        connectivity.onReconnect = { [weak self] in self?.refreshAfterReconnect() }
        connectivity.start()
    }

    /// Back online: the open chat, the feed, events and spaces refresh by themselves; the newest
    /// set then replaces the sealed one (older items leave the device).
    func refreshAfterReconnect() {
        guard DataMode.live, let live = guest.live else { return }
        NotificationActionDelivery.shared.retry()
        liveMediaFailed.removeAll()
        Task {
            if case let .chat(id)? = topRoute { try? await live.readChat(id) }
            if live.isSignedIn { await refreshLivePosts() }
            refreshSpaces()
        }
    }

    /// The chat banner while offline: when its history last came from the server (else the cached
    /// list's time); nil online.
    func offlineChatNotice(_ chatId: String) -> String? {
        guard connectivity.offline else { return nil }
        return OfflineNotice.chat(asOf: guest.live?.chatReadAt[chatId] ?? chatListSaved?.savedAt)
    }

    /// Posts, Events and Spaces while offline; nil online.
    var offlineFeedNotice: String? { connectivity.offline ? OfflineNotice.feed : nil }

    /// Before the network answers (or offline): the feed of the last visit, once per launch.
    func restoreFeedCache() {
        // Locked (started in the background): the sealed record and the media files can't be read
        // or written yet; the next refresh after unlocking restores it.
        guard DataMode.live, !feedCacheRestored, ProtectedData.available, let live = guest.live, live.isSignedIn else { return }
        feedCacheRestored = true
        guard let plain = Self.feedVault.load(), let snapshot = FeedSnapshot.decoded(plain) else { return }
        guard snapshot.account == live.status?.accountId else {
            Self.feedVault.clear()
            return
        }
        feedCacheSaved = snapshot
        if eventHistory.isEmpty, let history = snapshot.history { eventHistory = history }
        let applied = live.restoreFeed(snapshot)
        if liveSpaces.isEmpty { liveSpaces = snapshot.spaces }
        guard applied else { return }
        // The card media decrypted on the last visit, into this launch's media folder.
        let store = postMedia
        for (id, items) in snapshot.mediaItems where liveMedia[id] == nil {
            var stored: [PostAttachment] = []
            for item in items.sorted(by: { $0.index < $1.index }) {
                let parts = LivePostMediaPlan.card(item)
                guard let data = snapshot.media[FeedSnapshot.mediaKey(id, item.index, parts[0])],
                      let attachment = try? store.storeLiveFirst(item, part: parts[0], data: data) else { break }
                stored.append(attachment)
            }
            guard stored.count == items.count else {
                store.remove(stored)
                continue
            }
            liveMedia[id] = stored
            for (position, item) in items.sorted(by: { $0.index < $1.index }).enumerated() {
                for part in LivePostMediaPlan.card(item).dropFirst() {
                    guard let data = snapshot.media[FeedSnapshot.mediaKey(id, item.index, part)] else { continue }
                    let attachment = stored[position]
                    Task { _ = try? await store.storeLive(attachment, part: part, data: data); self.liveMediaRevision += 1 }
                }
            }
        }
        liveMediaRevision += 1
        mirrorLive()
        Self.offlineLog.info("feed from cache: \(snapshot.posts.count) posts, \(snapshot.events.count) events, \(snapshot.spaces.count) spaces") // i18n-ignore: log
    }

    /// After the feed, events, spaces or their media changed: sealed again a moment later (only
    /// when something changed). Each save replaces the record, so older items leave the device.
    func scheduleFeedCacheSave() {
        guard DataMode.live, let live = guest.live, live.isSignedIn, !connectivity.offline,
              let account = live.status?.accountId, live.posts != nil else { return }
        feedCacheSaveTask?.cancel()
        feedCacheSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, !Task.isCancelled, let live = self.guest.live, live.isSignedIn else { return }
            let store = self.postMedia
            let media = self.liveMedia
            let items = live.postMediaItems
            var snapshot = FeedSnapshot.make(account: account, posts: live.posts ?? [], events: live.events ?? [],
                                             spaces: self.liveSpaces, mediaItems: items, people: live.people,
                                             picture: { live.profileImageStore.data($0.picture) },
                                             pictureKey: { live.profileThumbnailKey($0) }) { id, index, part in
                guard let sorted = items[id]?.sorted(by: { $0.index < $1.index }),
                      let position = sorted.firstIndex(where: { $0.index == index }),
                      let attachments = media[id], attachments.indices.contains(position) else { return nil }
                let local: LocalMediaPart = switch part {
                case .thumb: .thumb
                case .feed: .feed
                case .poster: .poster
                case .full: .full
                case .document: .document
                }
                return try? Data(contentsOf: store.url(attachments[position], local))
            }
            // Answered and own events stay on this device after they end ("Past").
            self.rememberEvents(self.catalogEvents)
            snapshot.history = self.eventHistory
            snapshot.savedAt = self.feedCacheSaved?.savedAt ?? snapshot.savedAt
            guard snapshot != self.feedCacheSaved else { return }
            snapshot.savedAt = Date()
            do {
                try Self.feedVault.save(snapshot.encoded())
                self.feedCacheSaved = snapshot
            } catch {
                Diagnostics.record(.console, [2])
                Self.offlineLog.error("feed cache not saved: \(String(describing: error), privacy: .public)") // i18n-ignore: log
            }
        }
    }

    /// Sign-out, account deletion, "Remove this device's data": no feed stays on this device.
    func clearFeedCache() {
        feedCacheSaveTask?.cancel()
        feedCacheSaveTask = nil
        feedCacheSaved = nil
        feedCacheRestored = false
        eventHistory = []
        Self.feedVault.clear()
    }
}
