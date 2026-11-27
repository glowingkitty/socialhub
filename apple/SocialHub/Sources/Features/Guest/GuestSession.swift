// Using SocialHub without an account (fixture guest mode, `-SHGuestPreview`): the local
// username and Terms/Privacy consent (`LocalProfileStore`, UserDefaults), the gate that asks for
// them before a device identity exists, incoming connection requests, the in-app banner queue
// and the legal page being read. The identity is a fixture until the shared Rust core binding
// arrives (docs/specs/guest-device-sharing.md); this type keeps presentation state only.
//
// Launch arguments (UI tests and previews):
//   -SHLocalProfile <name>  start with an accepted local profile
//   -SHStaleConsent         start with "mika_42" and an outdated consent ("Updated terms")
//   -SHKeepLocalProfile     keep the stored profile between UI test launches
//   -SHGuestRequests        three fixture connection requests
//   -SHGuestBanners request|accepted|message|stack   banners shown after launch
//
// Web counterparts: frontend/src/lib/local-profile.ts, frontend/src/lib/social.ts,
// frontend/src/lib/notifications.ts, frontend/src/lib/backend/real.ts (ensureIdentity)
import SwiftUI
import Observation
import SocialHubKit

struct ProfilePrompt: Hashable {
    var reason: ProfileReason
    var renewal: Bool
}

@MainActor
@Observable
final class GuestSession {
    /// The fixture guest mode is on (no account).
    let active: Bool
    @ObservationIgnored let store: LocalProfileStore
    private(set) var username: String
    private(set) var consent: LocalConsent?
    /// When the fixture device identity was created (only after the consent sheet's Continue).
    private(set) var identityCreatedAt: Date?
    /// Set while the username and consent sheet is open.
    var prompt: ProfilePrompt?
    @ObservationIgnored private var waiting: [@MainActor () -> Void] = []

    var requests: [PendingRequest] = []
    var requestsOpen = false
    var banners = BannerQueue()
    /// The Terms of Use or Privacy Policy shown over the app (menu or consent sheet).
    var legalDoc: LegalDoc?
    /// The compact account sheet (signup) opened from a guest-only action.
    var signupOpen = false
    /// The guest's "Edit profile" username sheet.
    var renameOpen = false
    @ObservationIgnored var pendingBannerSeed: String?

    var hasProfile: Bool { !username.isEmpty && consent?.isCurrent == true }

    init(active: Bool, arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.active = active
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        // Seeded banners wait for the shell (`seedBanners` from AppShell's first appearance).
        pendingBannerSeed = active && arguments.contains("-SHUITest") ? value("-SHGuestBanners") : nil
        let testing = arguments.contains("-SHUITest")
        let defaults: UserDefaults
        if testing, let suite = UserDefaults(suiteName: "SocialHubUITestLocalProfile") {
            if !arguments.contains("-SHKeepLocalProfile") { suite.removePersistentDomain(forName: "SocialHubUITestLocalProfile") }
            defaults = suite
        } else {
            defaults = .standard
        }
        let store = LocalProfileStore(defaults: defaults)
        if testing, let name = value("-SHLocalProfile") { store.accept(username: LocalUsername.normalize(name)) }
        if testing, arguments.contains("-SHStaleConsent") {
            store.setUsername("mika_42")
            store.storeConsent(LocalConsent(acceptedAt: "2026-11-01T09:00:00.000Z", terms: "2026-11-01-draft", privacy: "2026-11-01-draft"))
        }
        self.store = store
        username = store.username
        consent = store.consent
        identityCreatedAt = store.hasProfile ? Date() : nil
        if active, testing, arguments.contains("-SHGuestRequests") {
            requests = [
                PendingRequest(id: "r1", personId: "acct:a1", name: "river_jo"),
                PendingRequest(id: "r2", personId: "acct:a2", name: "mika_42"),
                PendingRequest(id: "r3", personId: "acct:a3", name: "sam"),
            ]
        }
    }

    // MARK: Local profile gate

    /// Runs `action` once a username exists and the current documents are accepted; otherwise
    /// opens the sheet first ("Not now" drops the action, like the web's `profile_required`).
    func require(_ reason: ProfileReason, then action: @escaping @MainActor () -> Void) {
        guard active, !hasProfile else { action(); return }
        if prompt == nil { prompt = ProfilePrompt(reason: reason, renewal: !username.isEmpty && consent != nil) }
        waiting.append(action)
    }

    func accept(username name: String) {
        consent = store.accept(username: name)
        username = name
        prompt = nil
        // The fixture stand-in for the core's device key: created only now.
        if identityCreatedAt == nil { identityCreatedAt = Date() }
        let done = waiting
        waiting = []
        for action in done { action() }
    }

    func dismissPrompt() {
        prompt = nil
        waiting = []
    }

    func rename(_ name: String) {
        store.setUsername(name)
        username = name
    }

    /// Fixture connection QR text: a token in the server's format, then `#u=<username>` (web
    /// `connectionQrText`). The live code rotates and is signed by the server.
    var connectionQRText: String {
        let token = "v1.fixture.0." + String(repeating: "0", count: 64) + "." + String(repeating: "A", count: 43)
        return username.isEmpty ? token : "\(token)#u=\(username)"
    }

    /// Names a signup check treats as taken (fixture people and the reserved app name).
    func takenUsernames(_ people: [Person]) -> Set<String> {
        Set(people.map { $0.handle.lowercased().replacingOccurrences(of: "@", with: "") } + ["socialhub", "admin"])
    }

    // MARK: Requests and banners

    func acceptRequest(_ id: String) -> String? {
        guard let request = requests.first(where: { $0.id == id }) else { return nil }
        requests.removeAll { $0.id == id }
        return "Connected with \(request.name)."
    }

    func declineRequest(_ id: String) -> String? {
        guard let request = requests.first(where: { $0.id == id }) else { return nil }
        requests.removeAll { $0.id == id }
        return "Declined \(request.name)."
    }

    /// Shows a banner once and announces it politely to VoiceOver.
    func push(_ banner: InAppBanner) {
        guard banners.push(banner) else { return }
        // Default priority: queued behind current speech, like the web's polite live region.
        AccessibilityNotification.Announcement(banner.spokenLabel).post()
        if banner.kind == .accepted { Haptics.success() } else { Haptics.tap() }
    }

    func dismissBanner(_ id: String) { banners.dismiss(id) }

    /// Fixture banners for UI tests and previews (same copy as the web previews).
    func seedBanners(_ variant: String) {
        let request = InAppBanner.request(PendingRequest(id: "preview", personId: "acct:a1", name: "river_jo"))
        let message = InAppBanner.message(id: "preview", sender: "mika_42", text: "See you at the repair café tomorrow?", conversationId: "")
        let accepted = InAppBanner.accepted(id: "preview", name: "river_jo", personId: "acct:a1")
        switch variant {
        case "accepted": push(accepted)
        case "message": push(message)
        case "stack":
            push(request)
            push(message)
            push(InAppBanner(id: "accepted-preview-sam", kind: .accepted, title: "sam accepted your request", target: .person("acct:a3")))
        default: push(request)
        }
    }
}
