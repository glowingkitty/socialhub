// Using SocialHub without an account: the private name (no username since 30 Nov 2026) and Terms/Privacy consent
// (`LocalProfileStore`, UserDefaults), the gate that asks for them before a device identity
// exists, incoming connection requests, the in-app banner queue and the legal page being read.
//
// Two sources behind one presentation object:
// - live mode (default): `LiveSession` (SocialHubKit) on the shared Rust core. Profile, consent,
//   prompt, requests and banners are read from it; the gate creates the core's guest identity.
// - fixture mode (`-SHFixtures`, with `-SHGuestPreview` for the guest screens): local stand-ins.
//
// Launch arguments (UI tests and previews):
//   -SHLocalProfile <name>  start with an accepted local profile (that private name)
//   -SHLegacyUsername <u>   start with a pre-30-Nov-2026 record: username only (migration)
//   -SHStaleConsent         start with "Mika" and an outdated consent ("Updated terms")
//   -SHKeepLocalProfile     keep the stored profile between UI test launches
//   -SHGuestRequests        three fixture connection requests (fixture mode; the People request
//                           cards and badge use them instead of the demo's requesters)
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
    private var fixtureName: String
    private var fixtureConsent: LocalConsent?
    /// When the fixture device identity was created (only after the consent sheet's Continue).
    private(set) var identityCreatedAt: Date?
    private var fixturePrompt: ProfilePrompt?
    @ObservationIgnored private var waiting: [@MainActor () -> Void] = []
    @ObservationIgnored private var introducing: CheckedContinuation<Void, Error>?

    private var fixtureRequests: [PendingRequest] = []
    /// Fixture stand-ins rejected on the request cards (Settings lists them to undo).
    private(set) var fixtureRejected: [PendingRequest] = []
    /// `-SHGuestRequests`: the fixture guest's requests stand in for live incoming ones.
    @ObservationIgnored private var fixtureIncoming = false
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
    var signupOpen = false {
        didSet { if !signupOpen { signupReason = nil; signupForPlus = false } }
    }
    /// The sign-up leads on to Plus: payment follows (`PlanStore.startSignup`).
    private(set) var signupForPlus = false

    func openPlusSignup() {
        signupTab = "Sign up" // i18n-ignore: tab id
        signupForPlus = true
        signupOpen = true
    }
    var signupReason: String?

    func signupForChatFiles() {
        signupTab = "Sign up" // i18n-ignore: tab id
        signupReason = L10n.Chats.attachLockedGuest
        signupOpen = true
    }
    /// The account login route presented over the local profile draft.
    var profileLoginOpen = false

    func closeProfileLogin() {
        if !active { dismissPrompt() }
        profileLoginOpen = false
    }
    /// The tab the account sheet opens on (Settings → Account and profile → Log in opens "Log in").
    var signupTab = "Sign up" // i18n-ignore
    /// Own profile: the Profile pictures or Backgrounds sheet opened by tapping them.
    var profileMediaSheet: ProfileMediaKind?
    @ObservationIgnored var pendingBannerSeed: String?
    /// Shows a live error as a toast (set by AppModel).
    @ObservationIgnored var onError: (@MainActor (String) -> Void)?

    /// No account: guest screens, the local profile and the attach lock.
    var active: Bool { live.map { !$0.isSignedIn } ?? fixtureGuest }
    var isLive: Bool { live != nil }
    /// The private name (how the guest introduces themselves).
    var name: String { live?.name ?? fixtureName }
    /// The account username (empty for guests).
    var username: String { live?.username ?? "" }
    var consent: LocalConsent? { live?.consent ?? fixtureConsent }
    /// Set while the name and consent sheet is open.
    var prompt: ProfilePrompt? { live?.prompt ?? fixturePrompt }
    var requests: [PendingRequest] { live?.incoming ?? fixtureRequests }
    /// Requests come from the core (or the fixture guest's stand-ins), not the demo's requesters.
    var simulatesIncoming: Bool { live != nil || fixtureIncoming }
    var banners: BannerQueue { live?.banners ?? fixtureBanners }

    var hasProfile: Bool { live?.hasProfile ?? (!name.isEmpty && consent?.isCurrent == true) }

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
        if testing, let name = value("-SHLocalProfile") { store.accept(name: name) }
        if testing, let legacy = value("-SHLegacyUsername") {
            // The record a guest had before private names (web localStorage `{"username"}`).
            defaults.set("{\"username\":\"\(legacy)\"}", forKey: LocalProfileStore.profileKey)
            store.storeConsent(LocalConsent(acceptedAt: "2026-11-29T09:00:00.000Z", terms: LegalVersions.terms, privacy: LegalVersions.privacy))
        }
        if testing, arguments.contains("-SHStaleConsent") {
            store.setName("Mika")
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
        fixtureName = store.name
        fixtureConsent = store.consent
        identityCreatedAt = store.hasProfile ? Date() : nil
        if live == nil, active, testing, arguments.contains("-SHGuestRequests") {
            fixtureIncoming = true
            fixtureRequests = [
                PendingRequest(id: "r1", personId: "acct:a1", name: "river_jo"),
                PendingRequest(id: "r2", personId: "acct:a2", name: "mika_42"),
                PendingRequest(id: "r3", personId: "acct:a3", name: "sam"),
            ]
        }
    }

    // MARK: Local profile gate

    /// Runs `action` once a name exists and the current documents are accepted; otherwise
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
        if fixturePrompt == nil { fixturePrompt = ProfilePrompt(reason: reason, renewal: !name.isEmpty && consent != nil) }
        waiting.append(action)
    }

    /// A live error as a friendly toast ("Not now" on the sheet stays silent).
    func report(_ error: Error, fallback: String = CoreErrors.fallback) {
        guard CoreErrors.code(error) != CoreError.profileRequired.code else { return }
        onError?(CoreErrors.message(error, fallback: fallback))
    }

    /// After "Delete account": no local name, consent record or fixture identity remain.
    func forgetLocalProfile() {
        store.forget()
        fixtureName = ""
        fixtureConsent = nil
        identityCreatedAt = nil
        fixtureRequests = []
        fixtureRejected = []
        privacySheet = nil
        legalDoc = nil
    }

    func accept(name: String, picture: Data? = nil) {
        if let live { live.acceptProfile(name: name, picture: picture); return }
        fixtureConsent = store.accept(name: name)
        fixtureName = store.name
        fixturePrompt = nil
        // The fixture stand-in for the core's device key: created only now.
        if identityCreatedAt == nil { identityCreatedAt = Date() }
        let done = waiting
        waiting = []
        for action in done { action() }
        let introduced = introducing
        introducing = nil
        introduced?.resume()
    }

    func dismissPrompt() {
        if let live { live.dismissPrompt(); return }
        fixturePrompt = nil
        waiting = []
        let closed = introducing
        introducing = nil
        closed?.resume(throwing: CoreError.profileRequired)
    }

    /// Fixture mode: "Introduce yourself" before the first message or call to someone just scanned
    /// (live: `LiveSession.connectScanned`).
    func introduce(_ action: ProfileAction) async throws {
        guard active, !hasProfile, introducing == nil else { return }
        fixturePrompt = ProfilePrompt(reason: .connect, renewal: false, to: action)
        try await withCheckedThrowingContinuation { introducing = $0 }
    }

    func rename(_ name: String) {
        if let live {
            Task {
                do { try await live.rename(name) } catch { report(error) }
            }
            return
        }
        store.setName(name)
        fixtureName = store.name
    }

    /// Connection QR text: the live, server-signed rotating code (empty until the first one
    /// arrives), or in fixture mode a token in the server's format. A guest's QR carries no
    /// username and never the name (web `connectionQrText`).
    var connectionQRText: String {
        if let live { return live.connectionQRText ?? "" }
        return "v1.fixture.0." + String(repeating: "0", count: 64) + "." + String(repeating: "A", count: 43)
    }

    /// Names a signup check treats as taken (fixture people and the reserved app name).
    func takenUsernames(_ people: [Person]) -> Set<String> {
        Set(people.map { $0.handle.lowercased().replacingOccurrences(of: "@", with: "") } + ["socialhub", "admin"])
    }

    // MARK: Requests and banners

    /// Fixture stand-ins (`-SHGuestRequests`): accept removes the request; reject moves it to
    /// the rejected list (live requests go through the core, AppModel+Requests.swift).
    func answerFixture(_ id: String, reject: Bool) {
        guard let request = fixtureRequests.first(where: { $0.id == id }) else { return }
        fixtureRequests.removeAll { $0.id == id }
        if reject { fixtureRejected.append(request) }
    }

    func restoreFixture(_ id: String) {
        guard let request = fixtureRejected.first(where: { $0.id == id }) else { return }
        fixtureRejected.removeAll { $0.id == id }
        fixtureRequests.append(request)
    }

    /// Adds a banner to the stack.
    func push(_ banner: InAppBanner) {
        if let live {
            live.showBanner(banner)
            return
        }
        fixtureBanners.push(banner)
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
            push(InAppBanner(id: "accepted-preview-sam", kind: .accepted, title: "sam accepted your request", target: .person("acct:a3"))) // i18n-ignore
        default: push(request)
        }
    }
}
