// Live or fixture data, and the live core's setup.
//
// - LIVE (default): guest profile, connection codes, requests, connections, chats, accounts and
//   (signed in) posts run on the shared Rust core against `SocialHubAPIURL` (Info.plist, falls
//   back to the production API). Guests' posts, events, spaces, contacts and the example
//   population stay local fixtures, shown with the "Dummy" label like the web's guest preview.
// - FIXTURES: launch with `-SHFixtures` (UI tests that assert fixture content). Also used when
//   the app was built without the SocialHubCore framework.
//
// UI test launches (`-SHUITest`) in live mode keep the journal in a temporary folder and the
// master key in memory, so a test never touches this device's real identity. `SH_LIVE_UI_TESTS`
// in the environment is read by the UI tests only.
//
// Web counterparts: frontend/src/lib/backend/mode.ts (REAL_BACKEND, API_URL),
// frontend/src/lib/backend/real.ts (startRealBackend)
import Foundation
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

enum DataMode {
    static let productionAPI = "https://socialhub-api.glowingkitty.com/api"

    static var fixturesRequested: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-SHFixtures")
        #else
        return false
        #endif
    }

    /// The app talks to the live core (decided once per launch).
    static let live: Bool = {
        #if canImport(SocialHubCore)
        return !fixturesRequested
        #else
        return false
        #endif
    }()

    static var apiURL: String {
        let value = (Bundle.main.object(forInfoDictionaryKey: "SocialHubAPIURL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // An unexpanded build setting ("$(SOCIALHUB_API_URL)") or an empty value: production.
        guard value.hasPrefix("https://") || value.hasPrefix("http://") else { return productionAPI }
        return value
    }
}

enum LiveCore {
    /// iPhone, iPad or Mac for the account's device list.
    @MainActor
    static var currentPlatform: DevicePlatform {
        #if os(macOS)
        return .mac
        #elseif canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .pad ? .ipad : .iphone
        #else
        return .iphone
        #endif
    }

    /// The live session for this launch, nil in fixture mode or when the core cannot start.
    @MainActor
    static func makeSession(profileStore: LocalProfileStore, postFiles: PostDraftFiles,
                            arguments: [String] = ProcessInfo.processInfo.arguments) -> LiveSession? {
        guard DataMode.live else { return nil }
        #if DEBUG
        if SignupTestCore.active { return SignupTestCore.session(profileStore: profileStore, postFiles: postFiles) }
        #endif
        #if canImport(SocialHubCore)
        let url = DataMode.apiURL
        guard let bridge = try? FFICore(apiURL: url) else { return nil }
        let testing = arguments.contains("-SHUITest")
        let journal: JournalStore
        let keys: MasterKeyStore
        if testing {
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("SocialHubLiveTest-" + UUID().uuidString, isDirectory: true)
            journal = FileJournalStore(directory: folder)
            keys = MemoryMasterKeyStore()
        } else {
            journal = FileJournalStore.standard()
            keys = KeychainMasterKeyStore()
        }
        let client = CoreClient(apiURL: url, bridge: bridge, journal: journal, masterStore: keys,
                                makeLocalReader: { try FFICore(apiURL: url) })
        let session = LiveSession(client: client, profileStore: profileStore, postFiles: postFiles,
                                  ownPhotoVault: testing ? nil : SealedChatListVault.ownProfilePhoto())
        // How this device is named in Settings → Security (docs/specs/account-security.md).
        session.devicePlatform = currentPlatform
        session.onDiagnosticEvent = { Diagnostics.record($0, $1) }
        return session
        #else
        return nil
        #endif
    }
}
