// The model side of "Export my data" and "Delete account": gathers this device's data for the
// archive (DataExport in SocialHubKit), runs the live core's export and deletion, and wipes the
// device (DeviceWipe, the Keychain key through the core client, contact photos, post media).
//
// Web counterparts: frontend/src/lib/privacy/export.ts, device-data.ts, backend/real.ts (privacy)
import Foundation
import SocialHubKit

extension AppModel {
    static var applicationSupport: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }

    /// Builds the archive in a temporary folder and returns its URL.
    func exportData(progress: @escaping @MainActor (Double, String) -> Void) async throws -> URL {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        progress(0.05, L10n.Privacy.progressDevice)
        // Contact photos (files, or memory in UI tests) as files for the archive.
        var photos: [(id: String, url: URL)] = []
        for contact in state.contacts {
            guard let id = contact.photoId, let data = ContactPhotoStore.shared.data(id) else { continue }
            let url = work.appendingPathComponent("photo-\(id).jpg")
            try PrivateTemporaryFiles.write(data, to: url)
            photos.append((id: id, url: url))
        }
        let own = state.posts.filter { $0.authorId == state.me.id || $0.authorId == "me" }
        // Own post media are sealed (LocalPostMedia.swift): decrypted into the export folder only.
        let media = own.map { post in (post: post.id, urls: (post.attachments ?? []).compactMap { postMedia.exportCopy($0, into: work) }) }
        var server: JSONValue?
        var serverMedia: [(post: String, index: Int, url: URL)] = []
        if let live = guest.live, await live.checkServerIdentity() {
            progress(0.15, L10n.Privacy.progressServer)
            let fetched = try await live.exportServer()
            server = fetched
            let posts = fetched["decrypted"]["posts"].array ?? []
            let items = posts.flatMap { post in (post["media"].array ?? []).map { (post["id"].string ?? "", $0["index"].int ?? 0, $0["mime"].string ?? "") } }
            for (n, item) in items.enumerated() {
                progress(0.2 + 0.4 * Double(n) / Double(max(items.count, 1)), L10n.Privacy.progressMedia(current: n + 1, total: items.count))
                let data = try await live.exportPostMedia(post: item.0, index: item.1)
                let ext = item.2.hasPrefix("video/") ? "mp4" : item.2 == "image/png" ? "png" : "jpg"
                let url = work.appendingPathComponent("server-\(item.0)-\(item.1).\(ext)")
                try PrivateTemporaryFiles.write(data, to: url)
                serverMedia.append((post: item.0, index: item.1, url: url))
            }
        }
        let journal = Self.applicationSupport.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("SocialHub/core-journal.json").path) } ?? false
        let input = DataExport.Input(state: state, settings: settings, localUsername: guest.store.username, consent: guest.consent,
                                     defaults: DeviceWipe.defaultsSnapshot(privatePrefs: .shared), contactPhotos: photos, postMedia: media,
                                     hasDeviceJournal: journal, server: server, serverMedia: serverMedia, localName: guest.name)
        progress(0.6, L10n.Privacy.progressArchive)
        let url = try await Task.detached {
            let archive = try DataExport.write(input, to: work) { _ in }
            // Only the archive stays (removed when the share sheet closes, PrivacySheets.swift);
            // the decrypted pieces it was built from go now.
            for item in (try? FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)) ?? []
            where item.lastPathComponent != archive.lastPathComponent {
                try? FileManager.default.removeItem(at: item)
            }
            return archive
        }.value
        progress(1, L10n.Privacy.progressReady)
        return url
    }

    func deleteOptions() async throws -> DeleteOptions {
        guard let live = guest.live else { return .guestOnly }
        return try await live.deleteOptions()
    }

    func sendDeleteCode() async throws -> String {
        guard let live = guest.live else { throw CoreError("no_server_identity") }
        return try await live.sendDeleteCode()
    }

    /// Deletes the identity on the server (if any), then wipes this device.
    func deleteAccount(_ reauth: DeleteReauth?) async throws {
        if let live = guest.live { try await live.deleteAccount(reauth) }
        await wipeDevice()
    }

    /// Confirms the deletion with a passkey (the OS passkey sheet), then wipes this device.
    func deleteAccount(passkey options: DeleteOptions) async throws {
        guard let live = guest.live else { throw CoreError("no_server_identity") }
        try await live.deleteAccount(passkey: options, authorizer: SystemPasskeys())
        await wipeDevice()
    }

    /// Every SocialHub file, setting and key on this device; the app shows sample data again.
    func wipeDevice() async {
        SpotlightSearch.shared.update(.init(account: nil))
        ContactDonations.removeAll()
        voice.discardAll()
        VoicePlaybackModel.shared.stopAll()
        ReadAloudPlayer.shared.stop()
        // Left by the receiver-side pause skipping of 13 Dec 2026 (removed): its sealed cut ranges and key.
        SealedChatListVault(file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SocialHubVoicePauses", isDirectory: true), service: "dev.socialhub.voice-pause-map").clear()
        MessageSummaryStore.shared.clear()
        TranscriptStore.shared.clearNotices()
        NameCorrections.shared.clear()
        clearChatListCache()
        peopleDiscovery.forget()
        home.forget()
        // The People list in memory; its files and the remembered city go with DeviceWipe below.
        resetDirectory()
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guest.live?.clearOwnPhotoCache()
        for contact in state.contacts { if let id = contact.photoId { ContactPhotoStore.shared.delete(id) } }
        ContactPhotoStore.shared.clearMemory()
        Task { await LiveContactPhotoCache.shared.clear() }
        try? postMedia.reset()
        try? repository.reset()
        // Chat media kept on this device (docs/specs/media-sync.md): files, index and states.
        mediaStore.removeAll()
        // Sealed post drafts, prepared chat media, the catch-up queue and stickers, with their
        // Keychain keys (the folders also go with DeviceWipe below).
        postDraft.clear()
        chatMediaDrafts.clear()
        CatchUpScheduler.shared.clearQueue()
        for purpose in ["stickers", "demo-state", "contact-photos", "catch-up", "transcript-corrections"] {
            PrivateFiles.sealer.forget(purpose: purpose, container: nil)
        }
        mediaSync.transfer = nil
        ChatMediaCache.shared.forgetAll()
        PrivateTemporaryFiles.sweep()
        if let support = Self.applicationSupport {
            DeviceWipe.wipe(applicationSupport: support, caches: caches, temporary: FileManager.default.temporaryDirectory)
        } else {
            DeviceWipe.wipe(applicationSupport: FileManager.default.temporaryDirectory.appendingPathComponent("none"), caches: caches)
        }
        // The keychain item: removed by the core client on `delete_account` / `sign_out`;
        // removed here too for a guest whose core never started.
        if !ProcessInfo.processInfo.arguments.contains("-SHUITest") { try? KeychainMasterKeyStore().clear() }
        // This device's notification key (previews sealed to it stop opening; a new one is made
        // and registered at the next sign-in) and the demo's notification switches.
        if !ProcessInfo.processInfo.arguments.contains("-SHUITest") {
            NotificationActionDelivery.shared.clear()
            NotificationSync.shared.reset()
            NotificationKeychain.delete()
            // Sharing into SocialHub: the share key, the extension's chat list and unfinished shares.
            clearShares()
            // Widgets: the sealed record, its key, and the widgets redrawn empty.
            clearWidgets()
            #if os(iOS)
            notificationAvatars.clear()
            if let previews = NotificationPreviewCache.sharedDirectory {
                try? FileManager.default.removeItem(at: previews)
            }
            #endif
        }
        UserDefaults.standard.removeObject(forKey: AppModel.demoNotificationSwitchesKey)
        URLCache.shared.removeAllCachedResponses()
        shareLinks.forgetAll()
        ChatReminders.shared.withdrawAll()
        EventReminders.shared.forget()
        joinedListings = []
        GuestJoins.forget()
        interestedEvents = []
        peerEventMarks = [:]
        // Check-ins belong to the account: forget them and stop the Lock Screen nudge and geofences.
        checkins = CheckinState()
        #if os(iOS)
        CheckinActivity.shared.endAll()
        CheckinRegions.shared.stop()
        #endif
        UserDefaults.standard.removeObject(forKey: "interestedEvents") // i18n-ignore: defaults key
        UserDefaults.standard.removeObject(forKey: "joinedListings") // i18n-ignore: defaults key
        UserDefaults.standard.removeObject(forKey: KeepSafe.askedKey)
        forgetLivePosts()
        guest.forgetLocalProfile()
        state = repository.loadState()
        settings = DemoSettings()
        routes = [:]
        clearChatPresentation()
        profileViews = [:]
        searches = [:]
        sorts = [:]
        hideAiMedia = false
        UserDefaults.standard.removeObject(forKey: AiMediaFilter.storageKey)
        // The app lock belongs to this device's identity: off again after a wipe.
        appLock.reset()
        securitySheet = nil
        demoSecurityDevices = SecurityCopy.demoDevices()
        demoRecoveryKey = false
        try? await Diagnostics.shared.log.reset()
    }

    /// "Start over" after a deletion.
    func finishDeletion() {
        guest.privacySheet = nil
        select(.people)
    }

    /// The identity was deleted on another device (410 `account_deleted`).
    func wipeDeletedElsewhere() async {
        await wipeDevice()
        notify(L10n.Privacy.accountDeletedNotice)
    }

    /// Signed out from another device (Settings → Security, docs/specs/account-security.md).
    func wipeSignedOutElsewhere() async {
        await wipeDevice()
        notify(L10n.Privacy.signedOutRemotelyNotice)
    }
}
