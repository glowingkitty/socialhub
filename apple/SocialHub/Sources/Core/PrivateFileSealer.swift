// The app's sealer for the kit's private files (SocialHubKit PrivateFiles.swift): AES-GCM under a
// Keychain key per purpose (`dev.socialhub.<purpose>[.<container>]`, this device only), bound to
// the file name. Installed at launch before any kit store opens (SocialHubApp.init,
// SocialHubWatchApp.init). docs/legal/data-inventory.md section 1.
import CryptoKit
import Foundation
import SocialHubKit

struct KeychainFileSealer: PrivateFileSealer {
    var seals: Bool { true }

    #if DEBUG
    /// Whether this build can create a Keychain item (false in an unsigned simulator build).
    static var keychainAvailable: Bool {
        let probe = KeychainKey(service: SecureStore.service("keychain-probe", container: nil))
        defer { probe.delete() }
        return probe.get(create: true) != nil
    }
    #endif

    private func context(_ purpose: String, _ name: String) -> Data { Data("socialhub-\(purpose):\(name)".utf8) }

    func seal(_ plain: Data, purpose: String, name: String, container: String?) throws -> Data {
        guard let key = KeychainKey(service: SecureStore.service(purpose, container: container)).get(create: true) else {
            throw CoreError("keychain_write_failed")
        }
        guard let combined = try AES.GCM.seal(plain, using: key, authenticating: context(purpose, name)).combined else {
            throw CoreError("secure_store_seal_failed")
        }
        return combined
    }

    func open(_ sealed: Data, purpose: String, name: String, container: String?) -> Data? {
        guard let key = KeychainKey(service: SecureStore.service(purpose, container: container)).get(create: false),
              let box = try? AES.GCM.SealedBox(combined: sealed) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: context(purpose, name))
    }

    func forget(purpose: String, container: String?) {
        KeychainKey(service: SecureStore.service(purpose, container: container)).delete()
    }

    /// Installs the sealer and reads the private settings once (launch).
    static func install() {
        PrivateFiles.sealer = KeychainFileSealer()
        PrivatePrefs.shared.load()
    }
}

/// Decrypted or private temporary files the app and the watch make for system APIs that need a
/// file (players, the share sheet, uploads). Each use removes its file when done; this sweep at
/// launch and in the sign-out wipe removes what a crash or a cancelled sheet left behind.
enum PrivateTemporaryFiles {
    /// Name prefixes in the temporary folder (`SealedFolder.temporaryFolder` is removed whole).
    static let prefixes = [
        "SocialHubExport-", "SocialHubKey-", "SocialHubBackup-", "ChatMediaExport-", "sending-", "share-",
        "voice-", "chat-inline-", "chat-video-", "post-audio-", "call-transcripts", "call-pieces",
        "watch-chat-video-", "watch-chat-media", "watch-voice-", "watch-people-", "SocialHubLiveMedia",
        "event-reminder-",
    ]

    static func sweep() {
        SealedFolder.purgeTemporary()
        let manager = FileManager.default
        let folder = manager.temporaryDirectory
        for name in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? [] where prefixes.contains(where: name.hasPrefix) {
            try? manager.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Writes private bytes to a temporary file with complete file protection (iOS/watchOS),
    /// for an API that needs a file URL. The caller removes it when done. `untilFirstUnlock`: for
    /// a file the system shows on the locked screen (a reminder's picture).
    static func write(_ data: Data, to url: URL, untilFirstUnlock: Bool = false) throws {
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(watchOS)
        options.insert(untilFirstUnlock ? .completeFileProtectionUntilFirstUserAuthentication : .completeFileProtection)
        #endif
        try data.write(to: url, options: options)
    }
}
