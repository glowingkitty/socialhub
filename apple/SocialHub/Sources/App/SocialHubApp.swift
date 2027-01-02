// App entry. Loads the demo fixtures through the repository seam and applies appearance,
// palette and reduced motion for the whole view tree. Shared by iOS and the native macOS build
// (1180×820 default window, wide layout).
//
// Launch arguments (UI tests and screenshots):
//   -SHUITest            keep edits in memory only (fresh fixtures every launch)
//   -SHSeed <seed>       fixed people order (the web reference uses the same seed)
//   -SHAppearance light|dark, -SHPalette terracotta|lagoon|orchid
//   -SHReduceMotion      finish motion at once
//   -SHLook refined|current   the refined design (Design/Refined/README.md) is the default; tests ask for it
//   -SHKeepMapLayers     keep the People map legend's saved switches (else reset per UI-test launch)
//   -SHSection people|posts|events|spaces|chats|add_contact|profile
//   -SHOpenEvent <id> / -SHOpenSpace <id>   open an event or space page by id (chat mentions)
//   -SHOpenURL <URL>     test a cold launch into an own post, a share link (/s/<token>#k=<key>)
//                        or a profile link (/u/<id>#c=<code>; demo: a sample user's id)
//                        or a contact invite (/i#f=<fingerprint>&a=1&t=<token>)
//                        or a group invite link (/g/<token>#k=<secret>)
//   -SHGroupJoinPreview guest|signedIn|waiting|expired  a fixed group join sheet state (screenshots)
//   -SHShareLinkWarned   the one-time share-link warning counts as seen (UI tests start without it)
//   -SHPostPersistence <UUID>  isolate a test repository that survives relaunch
//   -SHLinkChatReceived <chat id>  that demo chat started through your profile link (LinkChatTop)
//   -SHPublicStranger <id>  a fixture person shown as a stranger's public profile (request chats)
//   -SHConnectCardPreview  the Posts connect card in the fixture demo
//   -SHFixtures          fixture data instead of the live core (UI tests asserting fixture content)
//   -SHGuestPreview      fixture guest mode (no account); its arguments are listed in GuestSession.swift
//   -SHMediaSyncPreview  media sync demo states: a photo of Lena's not on this device, a profile-link
//                        chat from someone not met with a blurred photo ("Tap to download")
//   -SHMediaTransferPreview  the new device's transfer banner at 34 %
//   -SHKeepVerification  keep the hidden verification card and the demo verification (UI tests
//                        otherwise start without either, so screenshots don't depend on test order)
//   -SHFakeFace          profile verification with a synthetic head instead of the camera
//                        (follows the prompts); -SHFakeFaceMatch match|no_match|inconsistent,
//                        -SHFakeFaceWrong (turns the wrong way first), -SHFakeFaceCamera denied
//
// Web counterparts: frontend/src/main.tsx, frontend/src/App.tsx, frontend/src/lib/appearance.ts
import SwiftUI
#if os(iOS)
import Intents
#endif
import SocialHubKit
import CoreSpotlight

@main
struct SocialHubApp: App {
    @State private var model: AppModel
    // The APNs device token for request pushes arrives through the app delegate (AlertPushes.swift).
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(SocialHubAppDelegate.self) private var appDelegate
    #elseif canImport(AppKit)
    @NSApplicationDelegateAdaptor(SocialHubAppDelegate.self) private var appDelegate
    #endif

    init() {
        // Private files are sealed from the first write (Core/PrivateFileSealer.swift).
        KeychainFileSealer.install()
        // UI tests on CI run an unsigned simulator build (CODE_SIGNING_ALLOWED=NO), which has no
        // Keychain (errSecMissingEntitlement): every sealed save failed, so a published post was
        // rolled back with "Couldn't save this post on this device" (23 Dec 2026). Only in UI-test
        // runs, and only when no Keychain item can be made, their temporary synthetic fixture
        // files stay unsealed. Signed builds (TestFlight, App Store, Xcode) always seal.
        // Debug only: release builds (TestFlight, App Store) do not contain this fallback, so a broken
        // Keychain there fails visibly instead of writing unsealed files.
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHUITest"), !KeychainFileSealer.keychainAvailable {
            PrivateFiles.sealer = UnsealedFiles()
        }
        #endif
        // Decrypted temporary copies an earlier launch left behind.
        PrivateTemporaryFiles.sweep()
        AudioSessionGate.configureAtLaunch()
        if ProcessInfo.processInfo.arguments.contains("-SHResetVoiceTapHint") {
            UserDefaults.standard.removeObject(forKey: "voice-tap-hint-seen")
        }
        if ProcessInfo.processInfo.arguments.contains("-SHResetScheduleTip") {
            UserDefaults.standard.removeObject(forKey: "socialhub.schedule-hint-seen")
        }
        // The first date formatter loads ICU data: do that off the main thread.
        Task.detached(priority: .userInitiated) { SharedFormatters.prewarm() }
        HangMonitor.startIfRequested()
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        let testing = arguments.contains("-SHUITest")
        if testing, !arguments.contains("-SHKeepLanguage") { L10n.setPreference(nil) }
        // UI tests: the one-time share-link warning shows again unless a test says it was seen.
        if testing {
            if arguments.contains("-SHShareLinkWarned") { ShareLinkWarning().remember() } else { ShareLinkWarning().reset() }
            // The People map legend's switches start shown unless a test checks they are remembered.
            if !arguments.contains("-SHKeepMapLayers") { UserDefaults.standard.removeObject(forKey: PeopleMapLayers.storageKey) }
        }
        // UI tests: the AI media filter starts off unless a test turns it on (`-SHHideAiMedia`).
        if testing {
            if arguments.contains("-SHHideAiMedia") { UserDefaults.standard.set(true, forKey: AiMediaFilter.storageKey) }
            else { UserDefaults.standard.removeObject(forKey: AiMediaFilter.storageKey) }
        }
        // UI tests: the demo's report answers, strikes and blocked people start empty unless a test
        // relaunches to check they were kept (`-SHKeepModeration`; ModerationPreviewStates.swift).
        if testing, !arguments.contains("-SHKeepModeration") {
            UserDefaults.standard.removeObject(forKey: DemoModeration.storageKey)
            PrivatePrefs.shared.removeObject(forKey: BlockedPeople.storageKey)
        }
        // UI tests: the app lock starts off unless a test relaunches to see it lock (`-SHKeepAppLock`).
        if testing, !arguments.contains("-SHKeepAppLock") {
            UserDefaults.standard.removeObject(forKey: AppLockSettings.storageKey)
        }
        // UI tests: lockdown starts off unless a test starts with it on (`-SHLockdownOn`).
        if testing {
            if arguments.contains("-SHLockdownOn") { PrivatePrefs.shared.set(true, forKey: AppLockController.quietKey) }
            else { PrivatePrefs.shared.removeObject(forKey: AppLockController.quietKey) }
            PrivatePrefs.shared.removeObject(forKey: LockdownLogic.demoKey)
        }
        // Lockdown (docs/specs/lockdown.md LD-11): local reminders say only "New message".
        QuietNotifications.isOn = { AppLockController.quietStored }
        let fixtures: DemoFixtures
        do {
            fixtures = try DemoFixtures.load(from: .main)
        } catch {
            fatalError("Fixtures/demo.json is missing from the app bundle: \(error)")
        }
        let directory: URL?
        if testing {
            directory = value("-SHPostPersistence").flatMap(UUID.init(uuidString:)).map {
                FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubPostTest-" + $0.uuidString, isDirectory: true)
            }
        } else {
            // Live mode keeps its local fixture edits apart from the fixture demo's.
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent(DataMode.live ? "SocialHubLive" : "SocialHubDemo", isDirectory: true)
        }
        // Live mode starts without sample people, posts, events or spaces (real accounts only).
        let base = LocalFixtureRepository(fixtures: DataMode.live ? fixtures.withoutSampleContent() : fixtures, directory: directory)
        // Live mode: live people and chats never reach the demo JSON (Core/LiveCore.swift).
        let repository: SocialRepository = DataMode.live ? LiveStateRepository(base: base) : base
        let model = AppModel(repository: repository, seed: value("-SHSeed"),
                             postMediaDirectory: directory?.appendingPathComponent("post-media", isDirectory: true))
        if testing && arguments.contains("-SHLongChatBenchmark") { LongChatBenchmark.shared.install(in: model) }
        // A guest has no posts of their own yet (the fixture person's posts are not theirs).
        if DataMode.live || (testing && (arguments.contains("-SHNoOwnPosts") || arguments.contains("-SHGuestPreview"))) {
            let userID = model.state.me.id
            model.state.posts.removeAll { $0.authorId == userID }
        }
        // UI tests: a long text on a post with a photo (PostTextUITests).
        if testing, arguments.contains("-SHLongPostText"),
           let index = model.state.posts.firstIndex(where: { $0.id == "repair-cafe-update" }) {
            model.state.posts[index].text = (1...120).map { "w\($0)" }.joined(separator: " ")
                + " https://example.org/a/rather/long/path/to/the/repair-notes #repaircafe #berlin #lastword"
        }
        if let appearance = value("-SHAppearance").flatMap(DemoSettings.Appearance.init(rawValue:)) { model.settings.appearance = appearance }
        if let palette = value("-SHPalette") { model.settings.palette = palette }
        if let section = value("-SHSection").flatMap(AppSection.init(rawValue:)) { model.select(section) }
        // Calls: the engine, and on iOS CallKit and VoIP pushes (a push may have launched the app).
        model.setUpCalls()
        if testing, let url = value("-SHOpenURL").flatMap(URL.init(string:)) { model.openPostURL(url) }
        // UI tests: the group join sheet's waiting and expired states (GroupJoinSheet.swift).
        if testing, let variant = value("-SHContactInvitePreview") { model.contactInvitePreview = variant; model.select(.people) }
        if testing, let variant = value("-SHGroupJoinPreview") { model.groupJoinPreview = variant; model.select(.chats) }
        // UI tests: a fixture person as a stranger's public People profile, so Message opens a
        // request chat (RequestChats.swift; the fixture demo has no public directory).
        if testing, let id = value("-SHPublicStranger"), let index = model.state.people.firstIndex(where: { $0.id == id }) {
            model.state.people[index].publicDirectory = true
            model.state.people[index].connected = false
        }
        // UI tests: a demo chat that started through your profile link (LinkChatTop.swift).
        if testing, let id = value("-SHLinkChatReceived"), let index = model.state.conversations.firstIndex(where: { $0.id == id }) {
            model.state.conversations[index].link = "received"
            if let peer = model.state.conversations[index].personIds.first,
               let person = model.state.people.firstIndex(where: { $0.id == peer }) {
                model.state.people[person].connected = false
            }
        }
        // UI tests: open a person's profile in People (web `/people?person=<id>`).
        if testing, let id = value("-SHOpenPerson") { model.show(.person(id)) }
        // A space or event by id, as a chat mention opens it (docs/specs/chat-mentions.md).
        if testing, let id = value("-SHOpenEvent") { model.show(.event(id)) }
        if testing, let id = value("-SHOpenSpace") { model.show(.space(id)) }
        if testing, let id = value("-SHOpenScannedPerson") { model.openScannedProfile(id) }
        // Someone just scanned without a guest profile, not connected yet (AppModel+ScanChats.swift).
        if testing, let name = value("-SHJustScanned") { model.seedScan(name: name) }
        // UI tests: the latest own post as a public post the check blocked (web PostCard preview
        // `ownBlocked`), so the moderation note shows without the live core.
        if testing, arguments.contains("-SHTestBlockedPost"),
           let latest = PostCircles.latestOwnPost(in: model.state.posts, userID: model.state.me.id),
           let index = model.state.posts.firstIndex(where: { $0.id == latest.id }) {
            model.state.posts[index].audience = "public"
            model.state.posts[index].status = PostStatus.blocked.rawValue
            model.state.posts[index].moderationReason = "It looks like a threat of violence." // i18n-ignore: UI test fixture
        }
        // UI tests: the web preview posts with AI labels (PostsPreviewStates.swift).
        if testing, arguments.contains("-SHPublicPostsPreview") {
            let json = /* i18n-ignore: UI test fixture JSON */ #"""
            {"posts":[{"id":"guest-1","username":"harbourlight","text":"Evening light over the stalls.","created_at":"2026-11-29T18:59:00Z",
            "location":{"precision":"city","label":"Berlin","lat_e6":52520000,"lon_e6":13405000},
            "media":[{"index":0,"mime":"image/png","size":68,"preview":false}],
            "crosspost_links":[{"service":"mastodon","url":"https://example.com/post/1"}]}]}
            """#
            model.publicPreview = try? PublicPreviewAPI.decodePreview(Data(json.utf8))
        }
        if testing, let variant = value("-SHPostsPreview") { model.applyPostsPreview(variant) }
        // UI tests: the moderation flows' seeded posts, strikes and card states (ModerationPreviewStates.swift).
        if testing, let variant = value("-SHModerationPreview") { model.applyModerationPreview(variant) }
        if testing, arguments.contains("-SHCommunityListings") { model.applyCommunityListingPreview() }
        // Media sync (docs/specs/media-sync.md): the background refresh's model; UI tests' demo
        // states (a photo not on this device, an unknown sender's blurred photo, the transfer banner).
        MediaSyncBackground.shared.model = model
        // Siri, Shortcuts and Spotlight's contact actions (ContactIntents.swift), also when the
        // system starts the app in the background before a window exists.
        ContactActions.shared.attach(model)
        // The voice recording's Live Activity and its Send and Cancel buttons.
        #if os(iOS)
        VoiceRecordingActivity.shared.attach(model)
        #endif
        if testing, arguments.contains(MediaSyncDemo.previewArgument) { model.applyMediaSyncPreview() }
        if testing, arguments.contains(MediaSyncDemo.transferArgument) {
            model.mediaSync.transfer = MediaTransferStatus(active: true, total: 49, received: 16, history: "transfer")
        }
        // UI tests: the chat list offers "Bring your chat history" as after a log in on a new device.
        if testing, arguments.contains("-SHHistorySetupDue") { model.historyBannerDue = true }
        if !testing { NotificationActionDelivery.shared.live = model.guest.live }
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            LanguageRoot {
                RootView()
            }
            .environment(model)
            #if os(macOS)
            // Links and Spotlight results go to the open window instead of opening a new one.
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 820)
        #endif
    }
}

/// Resolves theme + motion environment and hosts the shell.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var spotlightResult: String?
    @State private var showsDesign = ProcessInfo.processInfo.arguments.contains("-SHDesign")

    private var dark: Bool {
        switch model.settings.appearance {
        case .system: systemScheme == .dark
        case .light: false
        case .dark: true
        }
    }

    // The app's modifiers, in this order from the inside out. In parts, because one chain of all of them is more than
    // the compiler checks in time (Xcode 26.6). The order of the overlays decides what covers what.
    var body: some View {
        let theme = Theme.resolve(palette: model.settings.palette, dark: dark)
        links(activity(start(privacy(sheets(search(content, spotlight: model.spotlightSnapshot))))))
            .environment(\.theme, theme)
            .environment(\.reducedMotion, systemReduceMotion || Motion.forcedReduced)
            .font(TextRole.body)
            .foregroundStyle(theme.ink)
            .tint(theme.accent)
            .preferredColorScheme(model.settings.appearance == .system ? nil : (dark ? .dark : .light))
            #if os(macOS)
            // Text fields render like iOS (no bezel); the shell's wide layout (>= 900pt) fits the
            // default window and narrows to the phone layout when the window is made small.
            .textFieldStyle(.plain)
            .frame(minWidth: 402, minHeight: 600)
            #endif
    }

    private var content: some View {
        Group {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-SHUITest") && arguments.contains("-SHContactDiscoveryPreview") {
                ContactDiscoveryPreview(match: arguments.contains("-SHContactDiscoveryMatch"))
            } else if arguments.contains("-SHUITest") && arguments.contains("-SHCommunityReviewPreview") {
                CommunityReviewFixture()
            } else if arguments.contains("-SHUITest") && arguments.contains("-SHPhotoEditorPreview"),
                      let photo = try? PhotoEditorPreview.standIn() {
                PhotoEditorView(source: photo, initial: nil, onCancel: {}, onDone: { _ in })
            } else if arguments.contains("-SHUITest") && arguments.contains("-SHCommunityCreatePreview") {
                CommunityCreatePreview(fromSpace: arguments.contains("-SHCommunityFromSpace"),
                                       long: arguments.contains("-SHCommunityLongList"))
            } else {
                AppShell()
            }
        }
    }

    /// System search and what the system hands over.
    private func search(_ content: some View, spotlight: SpotlightSearch.Snapshot) -> some View {
        content
            // App lock or lockdown on or off: the widgets show nothing personal while it is on.
            .onChange(of: model.appLock.hidesContent) { _, _ in
                model.scheduleWidgetRefresh(immediately: true)
                _ = model.updateSpotlightIndex()
            }
            // Private system search (SpotlightSearch.swift), iPhone, iPad and Mac.
            .onChange(of: spotlight, initial: true) { _, snapshot in
                _ = model.updateSpotlightIndex()
                if !model.spotlightEnabled || model.appLock.hidesContent { spotlightResult = nil }
                if let result = spotlightResult, model.openSpotlightResult(result, snapshot: snapshot) {
                    spotlightResult = nil
                }
            }
            .task(id: spotlightResult) {
                guard let identifier = spotlightResult, let live = model.guest.live else { return }
                await live.start()
                guard !Task.isCancelled, live.isSignedIn, model.spotlightEnabled, !model.appLock.hidesContent else { return }
                model.restoreFeedCache()
                if model.openSpotlightResult(identifier, snapshot: model.spotlightSnapshot) {
                    spotlightResult = nil
                    return
                }
                if await model.loadSpotlightDestination(identifier, live: live) { spotlightResult = nil }
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard model.spotlightEnabled, !model.appLock.hidesContent,
                      let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
                if !model.openSpotlightResult(identifier, snapshot: spotlight) { spotlightResult = identifier }
            }
            #if os(iOS)
            // A message suggestion for a contact (ContactDonations.swift) opens that chat.
            .onContinueUserActivity("INSendMessageIntent") { activity in
                guard model.spotlightEnabled, !model.appLock.hidesContent,
                      let intent = activity.interaction?.intent as? INSendMessageIntent,
                      let chatId = intent.conversationIdentifier else { return }
                model.openSuggestedChat(chatId)
            }
            // Calling back a SocialHub call from Recents (Settings: "Show calls in iPhone Recents").
            .onContinueUserActivity("INStartCallIntent") { activity in
                guard let intent = activity.interaction?.intent as? INStartCallIntent else { return }
                if let identifier = activity.userInfo?[SocialHubStartCallHandler.activityContactKey] as? String {
                    Task { try? await ContactEntities.perform(identifier, call: true) }
                } else if let recipient = intent.contacts?.first, let handle = recipient.personHandle?.value {
                    if recipient.customIdentifier != nil && (!model.spotlightEnabled || model.appLock.hidesContent) { return }
                    CallKitController.shared.startFromRecents(handle: handle, video: intent.callCapability == .videoCall)
                }
            }
            #endif
            #if os(macOS)
            .modifier(PostViewerOverlayHost())
            #endif
    }

    /// Sheets over the whole app.
    private func sheets(_ content: some View) -> some View {
        content
            // "Share to SocialHub" inside the app (UI tests: -SHShareFixture).
            .overlay {
                if let incoming = model.inAppShare {
                    let compact = ProcessInfo.processInfo.arguments.contains("-SHShareExtensionSheet")
                    ShareSheetView(share: incoming.share, targets: model.shareTargets, suggestedChat: incoming.suggestedChat,
                                   voiceFolder: compact ? nil : incoming.folder, fileFolder: incoming.folder,
                                   guest: model.guest.live.map { !$0.isSignedIn } ?? false, guestSendsFiles: !model.filesLocked, compactComposers: compact,
                                   publishingAllowed: compact && ProcessInfo.processInfo.arguments.contains("-SHShareFreePlan") ? false : nil,
                                   finish: { model.completeInAppShare($0) }, close: { model.inAppShare = nil })
                        .id(incoming.id)
                        .transition(.opacity)
                }
            }
            .task { model.openShareFixtureIfRequested() }
            .overlay {
                if let code = model.deviceApprovalCode {
                    AccountDialogOverlay(label: L10n.Settings.linkDevice, close: { model.deviceApprovalCode = nil }) {
                        DeviceApprovalView(code: code) { model.deviceApprovalCode = nil }
                    }
                    .transition(.opacity)
                } else if let chatId = model.profileLinkMetChat, let chat = model.conversation(chatId) {
                    LinkChatMetSheet(conversation: chat).id(chatId)
                } else if model.guest.profileLoginOpen {
                    GuestSignupPreview(initialTab: "Log in", fromProfile: true, onClose: model.guest.closeProfileLogin) // i18n-ignore: tab id
                        .transition(.opacity)
                } else if model.guest.signupOpen {
                    GuestSignupPreview(initialTab: model.guest.signupTab, plus: model.guest.signupForPlus) { model.guest.signupOpen = false }
                        .transition(.opacity)
                }
            }
            .animation(Motion.fade, value: model.guest.signupOpen)
            .animation(Motion.fade, value: model.guest.profileLoginOpen)
            .animation(Motion.fade, value: model.deviceApprovalCode)
            .overlay {
                if showsDesign {
                    DesignCatalogView(dark: dark) { showsDesign = false }
                }
            }
            .modifier(DiagnosticTriggers())
    }

    /// Plans, lockdown and the app lock: the lock and the lockdown cover lie over everything before them.
    private func privacy(_ content: some View) -> some View {
        content
            .modifier(KeepSafeHost())
            .modifier(FileLimitHost())
            .modifier(PlusEndedHost())
            .modifier(PlusSignupHost())
            // Paid plans (Features/Plans): the upgrade sheet and the launch promo's welcome note
            // over the whole app; StoreKit's transaction listener from launch.
            // Lockdown mode's code setup (Features/Privacy/Lockdown.swift).
            .overlay { LockdownHost() }
            .showsLockdownNotice()
            #if os(macOS)
            // The notice's sheet lies over the whole window: outside the host in search(_:spotlight:), so it needs its own.
            // Without one the Mac app stopped at start (2 Jan 2027). The app lock below still covers it.
            .modifier(PostViewerOverlayHost())
            #endif
            .overlay {
                let live = model.guest.live
                PlanSheetsLayer(
                    signupInProgress: PlanStore.shared.signup != nil || live?.signupPhotoStep != nil || live?.signupBackgroundStep == true
                        || live?.signupInterestsStep == true || live?.signupPeopleStep == true
                )
            }
            .task(id: "\(model.livePostsActive)\(model.guest.live?.isSignedIn == true)") {
                PlanStore.shared.start(model)
                await PlanStore.shared.refreshQuietly()
            }
            // App lock (Features/Security/AppLock.swift): over everything, off by default.
            .overlay {
                if model.appLock.locked {
                    AppLockOverlay().transition(.opacity)
                }
            }
            .animation(Motion.fade, value: model.appLock.locked)
            // Lockdown: the app switcher shows no content (iPhone and iPad).
            .overlay { LockdownSnapshotCover() }
            .onAppear { model.appLock.launch() }
    }

    /// What starts with the app.
    private func start(_ content: some View) -> some View {
        content
            // Chat reminders fire wherever you are in the app (web AppShell startChatReminders).
            .task { ChatReminders.shared.start(model); CatchUpScheduler.shared.start(model) }
            // Reminders for joined events, on this device.
            .task {
                #if os(iOS)
                LockScreenProof.install(model)
                #endif
                EventReminders.shared.start(model)
            }
            // The live core: reopen this device, then poll every 3 s while the app is active.
            .task { await model.startLive() }
            // The share screen's QR draws at once (CoreImage is set up off the main thread).
            .task { ProfileQRCode.warmUp() }
            #if os(iOS)
            .task {
                if DataMode.live && !ProcessInfo.processInfo.arguments.contains("-SHUITest") { WatchCompanion.shared.start(model) }
            }
            #endif
            // Request pushes: the device token, sent again whenever an account signs in.
            .task { AlertPushes.shared.start(model) }
            .overlay(alignment: .top) {
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("-SHUITest") && arguments.contains("-SHWarmNotificationTap") {
                    Button(action: AlertPushes.shared.tapNotificationFixture) {
                        Image(systemName: "bell")
                    }
                    .accessibilityIdentifier("test-notification-tap")
                }
            }
            .task(id: model.guest.live?.isSignedIn == true) {
                await AlertPushes.shared.sync()
                #if os(iOS)
                // The VoIP token too: the first upload at launch fails before a new install signs in.
                if model.guest.live?.isSignedIn == true { await CallKitController.shared.syncToken() }
                #endif
            }
            // The UI language for emails and pushes (LanguageSync.swift), again after sign-in.
            .task(id: "\(model.guest.live != nil)\(model.guest.live?.isSignedIn == true)") { await LanguageSync.shared.sync(model) }
    }

    /// What follows the app coming and going.
    private func activity(_ content: some View) -> some View {
        content
            // Hidden-post notices (a confirmed report): an in-app banner once per notice, a local
            // notification when one is found while the app goes to the background (web
            // moderation-notices.ts and the service worker's push; AppModel+Moderation.swift).
            .task {
                await model.checkModerationNotices()
            }
            .onChange(of: model.livePostsActive) { _, active in
                if active { Task { await model.checkModerationNotices() } }
            }
            .onChange(of: model.appLock.locked) { _, locked in
                if !locked { NotificationSync.shared.run(model) }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                NotificationActionDelivery.shared.retry()
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(Crosspost.resumeInterval)) } catch { break }
                    model.resumeCrosspostsSoon()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                model.appLock.scenePhase(phase)
                model.guest.live?.setAppActive(phase == .active)
                (model.calls as? CallEngine)?.setAppActive(phase == .active)
                if phase == .active { Task { await model.checkModerationNotices() } }
                if phase == .active { NotificationSync.shared.run(model) }
                // Check-ins: own state and the Live Activity, which iOS lets start only in the foreground.
                if phase == .active {
                    #if os(iOS)
                    // Right away from the local state; loadCheckins follows with the server's.
                    CheckinActivity.shared.update(model)
                    #endif
                    Task { await model.loadCheckins() }
                }
                // Cross-posts whose post was published meanwhile (web `visibilitychange` → resumeSoon).
                if phase == .active { model.resumeCrosspostsSoon() }
                if phase == .active, let live = model.guest.live {
                    Task { _ = try? await live.refreshScheduledMessages() }
                }
                // Back from the system's notification settings: no card or banner once granted.
                if phase == .active { Task { await NotificationAskFlow.shared.refreshPermission() } }
                if phase == .background { Task { await model.checkModerationNotices(background: true) } }
                // Media sync: the next background refresh (new media kept while the app is closed).
                if phase == .background {
                    MediaSyncBackground.shared.schedule()
                    MessageSummaryStore.shared.interruptForBackground()
                }
                if phase == .active { MessageSummaryStore.shared.resumeFromBackground() }
                if phase == .active { model.scheduleMediaPass() }
                // Post media that failed while the device was locked (a call or a push started
                // the app in the background) or for a passing reason loads again.
                if phase == .active { model.retryLiveMediaAfterUnlock() }
                if phase == .active { _ = model.updateSpotlightIndex() }
                // Sharing into SocialHub: finish handed-over shares; keep the extension's chats current.
                if phase == .active { model.takePendingShares() }
                if phase == .active || phase == .background { model.refreshShareTargets() }
                // Widgets (docs/specs/widgets.md): the newest record when the app comes and goes.
                if phase == .active || phase == .background { model.scheduleWidgetRefresh(immediately: true) }
            }
    }

    /// Handed-over shares and links.
    private func links(_ content: some View) -> some View {
        content
            #if os(macOS)
            .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name(ShareContainer.deliveryIdentifier))) { _ in
                model.takePendingShares()
            }
            #endif
            #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                model.retryLiveMediaAfterUnlock()
                Task { _ = await model.refreshSpotlightIndex() }
            }
            #endif
            // Own post links, `/p/<id>`, share links `/s/<token>#k=<key>` (they open the
            // author's profile with the post pinned) and invite links `/i/<token>#f=…&n=…` (the
            // invite sheet over People); universal links arrive as a browsing activity whose
            // webpageURL keeps the fragment.
            .onOpenURL { url in
                // `socialhub://contact/<id>[/message]`: a contact's profile or chat (never a call).
                if ShareRequest.id(from: url) != nil {
                    // `socialhub://share/<id>`: the Share Extension handed a share over.
                    model.takePendingShares()
                } else if let link = WidgetLink(url: url) {
                    // `socialhub://widget/…`: a widget's chat, Message, post, event or section.
                    model.openWidgetLink(link)
                } else if let action = ContactShortcuts.action(from: url) {
                    model.performContactAction(action)
                } else if url.scheme == "socialhub", url.host == "models" {
                    // The model download's Live Activity: Settings → the summary models.
                    model.settingsGroup = .ai
                    model.overlay = .menu
                } else if url.scheme == "socialhub", url.host == "design", url.path.isEmpty || url.path == "/" {
                    showsDesign = true
                } else {
                    model.openPostURL(url)
                }
            }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { model.openPostURL(url) }
            }
    }
}
