// The sealed chat list on this device (docs/specs/chat-list.md; kit ChatListCache.swift; web
// frontend/src/lib/backend/chat-list-cache.ts). One file, AES-GCM (CryptoKit) under a random 256-bit
// key that only this device's Keychain holds (after first unlock, this device only: never in
// backups or iCloud Keychain). The file itself has Data Protection "complete until first user
// authentication" and is excluded from backups. Nothing new leaves the device: the list holds only
// what the app already decrypted here. Sign-out, account deletion and another account clear it.
import Foundation
import SocialHubKit

struct SealedChatListVault: ChatListVault {
    let sealed: SealedFile
    var file: URL { sealed.file }

    /// One sealed record (SecureStore.swift); `service` is its Keychain item.
    init(file: URL, service: String = "dev.socialhub.chatlist", context: Data = Data("socialhub-chat-list:1".utf8)) {
        sealed = SealedFile(file: file, service: service, context: context)
    }

    /// `container`: the account's local container (multi-account); nil = the single-account paths.
    static func standard(container: String? = nil) -> SealedChatListVault {
        SealedChatListVault(file: SecureStore.folder(container: container).appendingPathComponent("chat-list.sealed"),
                            service: SecureStore.service("chatlist", container: container))
    }

    /// The offline feed (newest posts, events and spaces; kit FeedCache.swift, docs/specs/offline.md):
    /// the same sealing under its own key.
    static func feed(container: String? = nil) -> SealedChatListVault {
        SealedChatListVault(file: SecureStore.folder(container: container).appendingPathComponent("feed.sealed"),
                            service: SecureStore.service("feed", container: container),
                            context: Data("socialhub-feed:1".utf8))
    }

    /// What People has shown this device (impressions, visit count, the one-time filter tip;
    /// kit PeopleDiscovery.swift): the same sealing under its own key. Never leaves the device.
    static func discovery(container: String? = nil) -> SealedChatListVault {
        SealedChatListVault(file: SecureStore.folder(container: container).appendingPathComponent("people-discovery.sealed"),
                            service: SecureStore.service("people-discovery", container: container),
                            context: Data("socialhub-discovery:1".utf8))
    }

    static func ownProfilePhoto(container: String? = nil) -> SealedChatListVault {
        SealedChatListVault(file: SecureStore.folder(container: container).appendingPathComponent("own-profile-photo.sealed"),
                            service: SecureStore.service("own-profile-photo", container: container),
                            context: Data("socialhub-own-profile-photo:1".utf8))
    }

    func load() -> Data? { sealed.load() }
    func save(_ plain: Data) throws { try sealed.save(plain) }
    func clear() { sealed.clear() }
}
