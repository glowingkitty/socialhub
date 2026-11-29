// "Hide AI-generated media" (owner request, 29 Nov 2026): remembered on this device (UserDefaults,
// the web's localStorage key) and, for accounts, in the private settings record through the
// shared Rust core (`preferences` / `preference_set`, end-to-end encrypted, synced to the account's
// other devices). After signing in the account's synced value wins. Rules: SocialHubKit
// AiMediaFilter.swift; views: AiMediaFilterViews.swift.
//
// Web counterparts: frontend/src/lib/ai-filter.ts (setHideAiMedia, syncAiFilter),
// frontend/src/lib/backend/real.ts (`preferences`).
import Foundation
import SocialHubKit

extension AppModel {
    /// Turn the filter on or off: this device at once, the account's other devices through the sync.
    func setHideAiMedia(_ hide: Bool) {
        hideAiMedia = hide
        rememberHideAiMedia(hide)
        guard let live = guest.live, live.isSignedIn else { return }
        Task { try? await live.setPreference(AiMediaFilter.preferenceKey, .bool(hide)) }
    }

    /// After signing in: the account's synced choice wins over this device's.
    func syncAiFilter() async {
        guard let live = guest.live, live.isSignedIn,
              let preferences = try? await live.loadPreferences(),
              let hide = AiMediaFilter.synced(preferences) else { return }
        if hideAiMedia != hide { hideAiMedia = hide }
        rememberHideAiMedia(hide)
    }

    private func rememberHideAiMedia(_ hide: Bool) {
        if hide { UserDefaults.standard.set(true, forKey: AiMediaFilter.storageKey) }
        else { UserDefaults.standard.removeObject(forKey: AiMediaFilter.storageKey) }
    }
}
