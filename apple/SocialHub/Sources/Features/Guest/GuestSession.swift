// Using SocialHub without an account: the local username and Terms/Privacy consent
// (`LocalProfileStore`, UserDefaults), the gate that asks for them before a device identity
// exists, incoming connection requests, the in-app banner queue and the legal page being read.
//
// Two sources behind one presentation object:
// - live mode (default): `LiveSession` (SocialHubKit) on the shared Rust core. Profile, consent,
//   prompt, requests and banners are read from it; the gate creates the core's guest identity.
// - fixture mode (`-SHFixtures`, with `-SHGuestPreview` for the guest screens): local stand-ins.
//
// Launch arguments (UI tests and previews):
//   -SHLocalProfile <name>  start with an accepted local profile
//   -SHStaleConsent         start with "mika_42" and an outdated consent ("Updated terms")
//   -SHKeepLocalProfile     keep the stored profile between UI test launches
//   -SHGuestRequests        three fixture connection requests (fixture mode)
//   -SHGuestBanners request|accepted|message|stack   banners shown after launch (fixture mode)
//
// Web counterparts: frontend/src/lib/local-profile.ts, frontend/src/lib/social.ts,
// frontend/src/lib/notifications.ts, frontend/src/lib/backend/real.ts (ensureIdentity)
import SwiftUI
import Observation
import SocialHubKit

@MainActor
@Observable
final class GuestSession {
    /// The live core session (nil in fixture mode).
    @ObservationIgnored let live: LiveSession?
    /// Fixture guest mode (`-SHGuestPreview`).
    @ObservationIgnored private let fixtureGuest: Bool
    @ObservationIgnored let store: LocalProfileStore
    private var fixtureUsername: String
    private var fixtureConsent: LocalConsent?
    /// When the fixture device identity was created (only after the consent sheet's Continue).
    private(set) var identityCreatedAt: Date?
    private var fixturePrompt: ProfilePrompt?
    @ObservationIgnored private var waiting: [@MainActor () -> Void] = []

    private var fixtureRequests: [PendingRequest] = []
    var requestsOpen = false
    private var fixtureBanners = BannerQueue()
    /// The Terms of Use or Privacy Policy shown over the app (menu or consent sheet).
    var legalDoc: LegalDoc?
    /// The Community Guidelines section to open at (a category such as "harassment", from a
    /// statement of reasons; web LegalDialog `section`).
    var legalSection: String?

    func openLegal(_ doc: LegalDoc, section: String? = nil) {
        legalSection = section
        legalDoc = doc
    }

    func closeLegal() {
        legalDoc = nil
        legalSection = nil
    }
    /// "Export my data" or "Delete account" from the settings menu (Features/Privacy).
    var privacySheet: PrivacySheetKind?
    /// The compact account sheet (signup) opened from a guest-only action.
    var signupOpen = false
    /// The tab the account sheet opens on (Settings → Account and profile → Log in opens "Log in").
    var signupTab = "Sign up"
    /// The guest's "Edit profile" username sheet.
    var renameOpen = false
    /// An account's "Edit profile" sheet with the private and public photo.
    var profileImagesOpen = false
    @ObservationIgnored var pendingBannerSeed: String?
    /// Shows a live error as a toast (set by AppModel).
    @ObservationIgnored var onError: (@MainActor (String) -> Void)?

    /// No account: guest screens, the local profile and the attach lock.
    var active: Bool { live.map { !$0.isSignedIn } ?? fixtureGuest }
    var isLive: Bool { live != nil }
    var username: String { live?.username ?? fixtureUsername }
    var consent: LocalConsent? { live?.consent ?? fixtureConsent }
    /// Set while the username and consent sheet is open.
    var prompt: ProfilePrompt? { live?.prompt ?? fixturePrompt }
    var requests: [PendingRequest] { live?.incoming ?? fixtureRequests }
    var banners: BannerQueue { live?.banners ?? fixtureBanners }

    var hasProfile: Bool { !username.isEmpty && consent?.isCurrent == true }

    /// The defaults the local profile lives in (a cleared suite in UI tests).
    static func profileStore(arguments: [String] = ProcessInfo.processInfo.arguments) -> LocalProfileStore {
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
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
        return store
    }

    init(active: Bool, store: LocalProfileStore, live: LiveSession? = nil,
         arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.fixtureGuest = active
        self.live = live
        self.store = store
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        let testing = arguments.contains("-SHUITest")
        // Seeded banners wait for the shell (`seedBanners` from AppShell's first appearance).
        pendingBannerSeed = live == nil && active && testing ? value("-SHGuestBanners") : nil
        fixtureUsername = store.username
        fixtureConsent = store.consent
        identityCreatedAt = store.hasProfile ? Date() : nil
        if live == nil, active, testing, arguments.contains("-SHGuestRequests") {
            fixtureRequests = [
                PendingRequest(id: "r1", personId: "acct:a1", name: "river_jo"),
                PendingRequest(id: "r2", personId: "acct:a2", name: "mika_42"),
                PendingRequest(id: "r3", personId: "acct:a3", name: "sam"),
            ]
        }
        live?.onBanner = { banner in Self.announce(banner) }
    }

    // MARK: Local profile gate

    /// Runs `action` once a username exists and the current documents are accepted; otherwise
    /// opens the sheet first ("Not now" drops the action, like the web's `profile_required`).
    func require(_ reason: ProfileReason, then action: @escaping @MainActor () -> Void) {
        if let live {
            // Live: the core's guest identity is created right after the sheet (web ensureIdentity).
            if live.isSignedIn || (live.phase == .guest && hasProfile) { action(); return }
            Task {
                do {
                    try await live.ensureGuestIdentity(reason)
                    action()
                } catch {
                    report(error)
                }
            }
            return
        }
        guard active, !hasProfile else { action(); return }
        if fixturePrompt == nil { fixturePrompt = ProfilePrompt(reason: reason, renewal: !username.isEmpty && consent != nil) }
        waiting.append(action)
    }

    /// A live error as a friendly toast ("Not now" on the sheet stays silent).
    func report(_ error: Error, fallback: String = CoreErrors.fallback) {
        guard CoreErrors.code(error) != CoreError.profileRequired.code else { return }
        onError?(CoreErrors.message(error, fallback: fallback))
    }

    /// After "Delete account": no local username, consent record or fixture identity remain.
    func forgetLocalProfile() {
        store.forget()
        fixtureUsername = ""
        fixtureConsent = nil
        identityCreatedAt = nil
        fixtureRequests = []
        privacySheet = nil
        legalDoc = nil
    }

    func accept(username name: String) {
        if let live { live.acceptProfile(username: name); return }
        fixtureConsent = store.accept(username: name)
        fixtureUsername = name
        fixturePrompt = nil
        // The fixture stand-in for the core's device key: created only now.
        if identityCreatedAt == nil { identityCreatedAt = Date() }
        let done = waiting
        waiting = []
        for action in done { action() }
    }

    func dismissPrompt() {
        if let live { live.dismissPrompt(); return }
        fixturePrompt = nil
        waiting = []
    }

    func rename(_ name: String) {
        if let live {
            Task {
                do { try await live.rename(name) } catch { report(error) }
            }
            return
        }
        store.setUsername(name)
        fixtureUsername = name
    }

    /// Connection QR text: the live, server-signed rotating code (empty until the first one
    /// arrives), or in fixture mode a token in the server's format, then `#u=<username>` (web
    /// `connectionQrText`).
    var connectionQRText: String {
        if let live { return live.connectionQRText ?? "" }
        let token = "v1.fixture.0." + String(repeating: "0", count: 64) + "." + String(repeating: "A", count: 43)
        return username.isEmpty ? token : "\(token)#u=\(username)"
    }

    /// Names a signup check treats as taken (fixture people and the reserved app name).
    func takenUsernames(_ people: [Person]) -> Set<String> {
        Set(people.map { $0.handle.lowercased().replacingOccurrences(of: "@", with: "") } + ["socialhub", "admin"])
    }

    // MARK: Requests and banners

    /// Accepts or declines a request; `done` gets the status line ("Connected with …").
    func answer(_ id: String, accept: Bool, done: @escaping @MainActor (String) -> Void) {
        guard let request = requests.first(where: { $0.id == id }) else { return }
        let status = accept ? "Connected with \(request.name)." : "Declined \(request.name)."
        if let live {
            Task {
                do {
                    if accept { try await live.acceptRequest(id) } else { try await live.declineRequest(id) }
                    done(status)
                } catch {
                    done(CoreErrors.message(error))
                }
            }
            return
        }
        fixtureRequests.removeAll { $0.id == id }
        done(status)
    }

    /// Shows a banner once and announces it politely to VoiceOver.
    func push(_ banner: InAppBanner) {
        guard fixtureBanners.push(banner) else { return }
        Self.announce(banner)
    }

    static func announce(_ banner: InAppBanner) {
        // Default priority: queued behind current speech, like the web's polite live region.
        AccessibilityNotification.Announcement(banner.spokenLabel).post()
        if banner.kind == .accepted { Haptics.success() } else { Haptics.tap() }
    }

    func dismissBanner(_ id: String) {
        if let live { live.dismissBanner(id) } else { fixtureBanners.dismiss(id) }
    }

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
