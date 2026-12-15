// Chats opens instantly from this device's encrypted chat list cache, then syncs in the
// background (docs/specs/chat-list.md; web frontend/src/lib/backend/real.ts `restoreChatList`,
// `startChatListSaver`; kit ChatListCache.swift; vault Core/ChatListVault.swift).
import Foundation
import os
import SocialHubKit

extension AppModel {
    private static let chatListLog = Logger(subsystem: "dev.socialhub.app", category: "chat-list")

    /// UI tests start from nothing (and never touch the real Keychain item).
    static let chatListVault: ChatListVault = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        ? MemoryChatListVault() : SealedChatListVault.standard()

    /// While the core opens: the list of the last visit (rows, previews, row state) on screen.
    func restoreChatListCache() async {
        guard DataMode.live, let live = guest.live, state.conversations.allSatisfy({ $0.request != nil }) else { return }
        let vault = Self.chatListVault
        let cached = await Task.detached(priority: .userInitiated) {
            guard let data = vault.load() else { return nil as ChatListSnapshot? }
            let snapshot = ChatListSnapshot.decoded(data)
            if snapshot == nil { vault.clear() }
            return snapshot
        }.value
        guard !Task.isCancelled, let snapshot = cached,
              let rows = live.restoreChatList(snapshot, expectedAccount: live.chatListAccount) else { return }
        cachedChatAccount = snapshot.account
        chatListSaved = snapshot
        // The rows' own state (unread, pinned, archived, muted) for the mirror to keep.
        state.conversations = state.conversations.filter { $0.request != nil } + rows
        mirrorLive()
        Self.chatListLog.info("chat list from cache: \(snapshot.chats.count) chats in \(self.msSinceLaunch) ms") // i18n-ignore: OSLog diagnostic
    }

    /// The core opened the device: cached rows of another account, or of none, go at once.
    func checkChatListAccount() {
        guard let live = guest.live, let cached = cachedChatAccount else { return }
        if live.chatListAccount != cached && (live.phase != .starting) {
            live.dropCachedChats()
            Self.chatListVault.clear()
            cachedChatAccount = nil
            chatListSaved = nil
        }
    }

    /// After every change of a confirmed list, sealed again about a second later (only when it changed).
    func scheduleChatListSave() {
        guard DataMode.live, let live = guest.live else { return }
        // Timing (os log, Console "dev.socialhub.app"): when the first sync arrived.
        if !loggedFirstChatSync, let synced = live.chatsSyncedAt {
            loggedFirstChatSync = true
            Self.chatListLog.info("chat list first sync: \(live.chats.count) chats at \(Int(synced.timeIntervalSince(self.launchedAt) * 1000)) ms, cache shown before: \(self.cachedChatAccount != nil)") // i18n-ignore: OSLog diagnostic
        }
        guard live.chatsSynced, !live.chatsFromCache else { return }
        chatListSaveTask?.cancel()
        chatListSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, let live = self.guest.live,
                  var snapshot = live.chatListSnapshot(conversations: self.state.conversations, transcript: { id, index in
                      TranscriptStore.shared.saved[TranscriptionLogic.key(message: id, index: index)]
                  }) else { return }
            // Unchanged apart from the time: nothing to write.
            snapshot.savedAt = self.chatListSaved?.savedAt ?? snapshot.savedAt
            guard snapshot != self.chatListSaved else { return }
            do {
                try Self.chatListVault.save(snapshot.encoded())
                self.chatListSaved = snapshot
                self.cachedChatAccount = snapshot.account
            } catch {
                Diagnostics.record(.console, [2])
                Self.chatListLog.error("chat list cache not saved: \(String(describing: error), privacy: .public)") // i18n-ignore: OSLog diagnostic
            }
        }
    }

    /// Sign-out, account deletion, "Remove this device's data": no list stays on this device.
    func clearChatListCache() {
        chatListSaveTask?.cancel()
        chatListSaveTask = nil
        chatListSaved = nil
        cachedChatAccount = nil
        Self.chatListVault.clear()
    }

    /// Skeleton rows instead of "No matching conversations": the list may still arrive.
    var chatListLoading: Bool {
        guard DataMode.live, let live = guest.live else { return false }
        return live.chatListLoading && state.conversations.allSatisfy { $0.request != nil }
    }

    private var msSinceLaunch: Int { Int(Date().timeIntervalSince(launchedAt) * 1000) }
}
