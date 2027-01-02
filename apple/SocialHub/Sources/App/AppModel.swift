// App state and navigation. Presentation state lives here; domain data comes from a
// `SocialRepository` (local fixtures now, the shared Rust core later). Feature folders add
// their actions in `AppModel+<Feature>.swift` extensions.
//
// Web counterparts: frontend/src/lib/demo.ts (demo state, notify, save),
// frontend/src/lib/navigation.ts + router.ts (sections, panels), frontend/src/App.tsx,
// frontend/src/lib/demo-filler.ts (asDemoFiller), frontend/src/lib/population-state.ts,
// frontend/src/lib/mutual.ts, frontend/src/lib/section-items.ts,
// frontend/src/lib/chat-filter.ts (chatFilter), frontend/src/lib/interests.ts (filter state)
import SwiftUI
import Observation
import SocialHubKit

/// Detail pages that slide in over a section (phone) or open in the context pane (large screens).
enum Route: Hashable {
    case person(String)
    case chat(String)
    case event(String)
    case space(String)
    case post(String)
    case ownPost(OwnPostDestination)
    case project(String)
    case shareProfile
    case contact(String)

    var isOwnProfile: Bool {
        switch self {
        case .person("me"), .ownPost: true
        default: false
        }
    }

    var keepsTopBarFromOwnProfile: Bool {
        switch self {
        case .person, .event, .space, .post, .ownPost, .project: true
        case .chat, .shareProfile, .contact: false
        }
    }

    /// An open chat never hides its bars while scrolling (Marco, 29 Nov 2026: the header, the field
    /// and the tab bar stay); the other screens keep the scroll-hide.
    var allowsScrollChrome: Bool {
        if case .chat = self { return false }
        return self != .shareProfile
    }

    var hasProfileControls: Bool {
        switch self {
        case .person, .ownPost: true
        default: false
        }
    }
}

/// A toast's action button (web `notify(message, { label, run })`).
struct ToastAction {
    let title: String
    let run: @MainActor () -> Void
}

/// Overlays owned by the shell.
enum ShellOverlay: Equatable {
    case none, menu, filter, share
}

@MainActor
@Observable
final class AppModel: DemoStateHolder {
    var schedulePanel: SchedulePresentation?
    var demoScheduledItems = (try? JSONDecoder().decode([ScheduledItem].self, from:
        UserDefaults.standard.data(forKey: "socialhub.demo.schedules") ?? Data())) ?? []
    @ObservationIgnored var outgoingMessageAnimations: [String: Date] = [:]
    let repository: SocialRepository
    var fixtures: DemoFixtures { repository.fixtures }

    var state: DemoState { didSet { scheduleSave(); scheduleWidgetRefresh() } }
    /// Privacy → "Show SocialHub in Spotlight" (SpotlightSearch.swift), iPhone, iPad and Mac.
    var spotlightEnabled = !AppLockController.testing
        ? UserDefaults.standard.object(forKey: SpotlightSearch.preferenceKey) as? Bool ?? true
        : true {
        didSet {
            if !AppLockController.testing { UserDefaults.standard.set(spotlightEnabled, forKey: SpotlightSearch.preferenceKey) }
            _ = updateSpotlightIndex()
        }
    }
    /// Privacy → Last active, demo mode (docs/specs/last-seen.md; LastSeen.swift): on by default,
    /// kept on this device. Live accounts use the core's synced switch (`LiveSession.lastSeenEnabled`).
    /// UI tests always start with it on.
    var demoLastSeenEnabled = AppLockController.testing ? true : LastSeenLogic.demoEnabled() {
        didSet { if !AppLockController.testing { LastSeenLogic.setDemoEnabled(demoLastSeenEnabled) } }
    }
    var settings: DemoSettings {
        didSet {
            try? repository.save(settings)
            if settings.palette != oldValue.palette { scheduleWidgetRefresh() }
        }
    }
    let postMedia: LocalPostMediaStore
    /// The unfinished post and its prepared media (Application Support on a live device; a
    /// temporary folder for the fixture demo and UI tests). Posts/PostComposerModel.swift.
    let postDraft: PostDraftStore
    /// The voice message being recorded, kept at app level so it runs on while you move around
    /// (Features/Chats/VoiceSession.swift; web voice-session.ts).
    let voice: VoiceSession
    /// Chat media kept on this device and the media sync state (docs/specs/media-sync.md;
    /// Features/Chats/ChatMediaStore.swift, AppModel+MediaSync.swift).
    let mediaStore: ChatMediaStore
    let mediaSync = MediaSyncState()
    /// Bumped when the draft was discarded elsewhere (signed out): open composers clear.
    var postDraftDiscarded = 0
    /// Bumped when a live post's feed size, full photo or video arrived (images reload).
    var liveMediaRevision = 0
    var publishedPostID: String?
    /// Local profile, consent, requests and banners: the live core session or the fixture guest
    /// mode (see GuestSession.swift and Core/LiveCore.swift).
    let guest: GuestSession

    /// Calls (Features/Calls): the live engine or the demo's simulation; set at launch.
    var calls: (any CallSurface)?
    /// Settings → Privacy and security: "Always relay calls to hide my IP address".
    var alwaysRelayCalls = false
    /// Settings → Privacy and security (iPhone and iPad): calls in the Phone app's Recents (off).
    var callsInRecents = false
    /// "Leave a message" on unanswered calls (LeaveMessage.swift): when each call started ringing.
    @ObservationIgnored let leaveMessages = LeaveMessage()
    /// The compact "Leave a voice/video message" prompt shown in a chat after an unanswered or
    /// cancelled outgoing call: the call screen is already gone (AppModel+Calls `callEnded`).
    var leaveOffer: LeaveOffer?
    struct LeaveOffer: Equatable { var chatId: String; var kind: LeaveMessageKind }
    /// A chat whose composer opens the camera for a video message (MessageComposer).
    var pendingVideoMessage: String?

    /// The visible bottom-bar section or full-screen route (add contact, own profile).
    private(set) var section: AppSection = .start
    /// +1 when the last switch moved right in the bottom bar, -1 when left (slide direction).
    private(set) var sectionDirection: Int = 1
    /// Per-section stacks of detail pages.
    var routes: [AppSection: [Route]] = [:]
    private var tabPane = TabPaneSelection()
    private var paneOwner: AppSection { tabPane.owner(in: section) }
    var notificationChat: NotificationChatPresentation?
    var chatDrafts: [String: String] = [:]
    var chatDraftMentions: [String: [ChatMention]] = [:]
    @ObservationIgnored var chatScrolls: [String: (top: CGFloat, atBottom: Bool, message: String?)] = [:]
    private(set) var returningToTab = false
    var overlay: ShellOverlay = .none {
        didSet { if overlay != .menu { settingsGroup = nil; settingsModeration = false; settingsAccountPage = nil } }
    }
    /// The Settings page that is open (Shell/DemoMenu.swift). Kept here, not in the view, so the
    /// menu stays on its page when a language change rebuilds the views (LanguageRoot); closing
    /// the menu clears it.
    var settingsGroup: SettingsGroup?
    /// Settings → Account and profile → Moderation status is open.
    var settingsModeration = false
    /// The open page inside Settings → Account (refined design); kept here like `settingsGroup`.
    var settingsAccountPage: AccountPage?
    /// A new email address that waits for its code (Features/Settings/AppModel+Account.swift).
    var emailChange: EmailChange?
    var demoEmail = "you@example.org" // i18n-ignore: sample address
    var demoUsername: String?
    /// Map instead of list, per section (the map/list FAB).
    var mapMode: Set<AppSection> = []
    /// Where you are shown to people you've met, on this device (AppModel+Location.swift).
    var ownLocation = ProcessInfo.processInfo.arguments.contains("-SHResetOwnLocation")
        ? OwnLocation.Stored() : OwnLocation.Stored.load(PrivatePrefs.shared.data(forKey: OwnLocation.storageKey))
    /// What Home shows and what was picked there (Features/Home).
    let home = HomeStore()
    /// Check-ins: settings, own check-ins, "At 40C3 now" (Features/Checkins).
    var checkins = CheckinState()
    var postsGrid = false
    var postsLoudMode = false
    var profileViews: [String: ProfileViews] = [:]
    var toast: String?
    /// The toast's action button ("Undo", "Open"), if any.
    var toastAction: ToastAction?
    /// A section shows a dialog (add event/space, new chat): its section rises above the top bar
    /// and bottom bar so the dialog's backdrop covers them, like the web modal.
    /// One entry per open dialog (`holdsSectionModal`): a dialog that closes while its successor
    /// opens (chooser → New group) must not drop the successor behind the bars.
    var sectionModals: Set<UUID> = []
    var sectionModalOpen: Bool { !sectionModals.isEmpty }
    var chromeHolds: Set<UUID> = []
    /// Non-default sort per section (filter panel).
    var sorts: [AppSection: ListSort] = [:]
    /// Search text per section (filter panel).
    var searches: [AppSection: String] = [:]
    /// The Chats filter (who, unread only; web `chatFilter` in lib/chat-filter.ts): kept while
    /// the app runs, back to All on every launch. Evaluated on this device only.
    var chatFilter = ChatFilter()
    /// People's relationship tab, the selected interests per section (People, Events, Spaces)
    /// and Going/Saved only (Events/Spaces): the filter panels' state, kept for the app session
    /// like the web page state; the filter button counts them (AppModel+Interests.swift).
    var peopleFilterPreferences = AppLockController.testing ? PeopleFilterPreferences() : PeopleFilterPreferences.load() {
        didSet { if !AppLockController.testing { peopleFilterPreferences.save() } }
    }
    var peopleFilter: CircleFilter {
        get { peopleFilterPreferences.relation }
        set { peopleFilterPreferences.relation = newValue }
    }
    var peopleSetupField: PeopleProfileField?
    /// The map "Where are you" of the refined design (PeopleWhereView).
    var peopleWhereOpen = false
    var sectionInterests: [AppSection: [String]] = [:]
    var onlyMine: Set<AppSection> = []
    /// The refined design's further filters of Events and Spaces (RefinedGatheringFilters.swift).
    var narrowing = GatheringNarrowing()
    /// The fixture demo's optional interests step (web ProfilePage demo signup, "Optional");
    /// opened in UI tests with `-SHSignupInterests`. Live signups get it as step 3 of 3.
    var signupImportOpen = false
    var signupInterestsOpen = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        && ProcessInfo.processInfo.arguments.contains("-SHSignupInterests")
    /// Per-visit shuffle seed for people order (web `circleVisitSeed`); fixed in UI tests.
    let circleSeed: String
    /// The post whose options menu is open (PostActions.swift).
    var postMenu: String?
    /// The report or delete dialog of a post.
    var postDialog: PostDialog?
    /// A post opened by share link, pinned on its author's profile for this visit
    /// (Features/Posts/SharedVisitPost.swift, SocialHubKit `SharedVisit`). The link's key is held
    /// in memory only: never saved, logged or put into state that is written to disk.
    var sharedVisit = SharedVisit()
    /// Authors of a post opened by share link this device doesn't know, by person id: known by
    /// their username for this visit only, never saved (web demo.ts `visitPeople`).
    var visitPeople: [String: Person] = [:]
    /// Share links made this session, by post (in memory only; AppModel+PostSharing.swift).
    @ObservationIgnored var shareLinks = ShareLinkCache()
    /// The post whose place was tapped: the map of the list it was tapped in (the Posts feed or a
    /// profile's Posts tab) shows it close up (AppModel+PostPlaces.swift).
    var postMapFocus: PostMapFocus?
    /// "Hide AI-generated media" in the Posts filters (feed and every profile's Posts tab):
    /// remembered on this device, synced for accounts (Features/Posts/AppModel+AiFilter.swift).
    var hideAiMedia = UserDefaults.standard.bool(forKey: AiMediaFilter.storageKey)
    /// The account's Buffer connection for cross-posting, once loaded (nil: unknown or not
    /// available; Features/Posts/AppModel+Crosspost.swift). Never holds the key.
    var buffer: BufferConnection? {
        didSet { noteBufferConnection() }
    }
    /// Whether the Posts connect card was closed (nil: unknown; Features/Posts/ConnectAccountsCardView.swift).
    var connectCardDismissed: Bool?
    /// Cross-post results that arrived since a post was loaded (the composer's send, a retry), by post.
    var crosspostResults: [String: [CrosspostRow]] = [:]
    @ObservationIgnored var lastCrosspostResume = Date.distantPast
    /// Covers showing post cards (they host post menus, dialogs and legal pages themselves).
    var postActionCovers = 0
    /// People blocked from a report sheet: their posts and comments are left out on this device
    /// (synced for accounts; Features/Posts/AppModel+Moderation.swift, Kit `BlockedPeople`).
    var blockedPeople: [String] = AppModel.storedBlockedPeople()
    /// The comment whose options menu is open (Report / Delete; PostComments in PostCard.swift).
    var commentMenu: CommentMenuTarget?
    /// Comments hidden, removed after a report or deleted this launch (live lists drop them too).
    var goneComments: Set<String> = []
    /// Bumped when a strike or appeal may have changed the account's standing (the composer reloads it).
    var standingRevision = 0
    /// Settings should open at Account and profile → Moderation status (`?moderation=status`, a
    /// hidden comment's notice; Shell/DemoMenu.swift takes it, Features/Posts/ModerationStatusView.swift).
    var moderationStatusPending = false
    var deviceApprovalCode: String?
    /// Settings should open at Security (a security alert was tapped; Shell/DemoMenu.swift takes it).
    var securitySettingsPending = false
    /// Settings → Security dialogs (Features/Security/SecuritySheets.swift).
    var securitySheet: SecuritySheetKind?
    /// Fixture demo: the sample devices of Settings → Security (signing one out acts locally).
    var demoSecurityDevices = SecurityCopy.demoDevices()
    var demoRecoveryKey = false
    var demoBackupCodeCount = 0
    /// Fixture demo account protection (web demo-security.ts): passkeys added, the second step,
    /// and an authenticator set up (pending between "start" and "confirm").
    var demoPasskeys: [SecurityPasskey] = []
    var demoSecondFactor: SecondFactor = .email
    var demoAuthenticator = false
    var demoAuthenticatorPending = false
    var protectAsk = false
    var recoveryPromptOwner: String?
    var recoveryPromptClaimed = false
    var recoveryPromptChecking = false
    /// The fixture demo asks "Confirm it’s you" once, like the web demo; then 10 minutes without.
    var demoReauthUntil = Date.distantPast
    /// Bumped after a security change so Settings → Security reloads.
    var securityRevision = 0
    /// "Bring your chat history" (docs/specs/chat-history.md "New device"): the chat list banner is
    /// due after signing in to an existing account here, kept until chosen or closed
    /// (Features/Settings/AppModel+History.swift).
    var historyBannerDue = HistoryLogic.promptDue()
    /// The "Bring your chat history" dialog is open over the chat list.
    var historySetupOpen = false
    /// Fixture demo: backups, restores and transfers that only change this object.
    @ObservationIgnored lazy var historyDemo = DemoHistory()
    @ObservationIgnored var liveHistory: LiveHistory?
    /// How much chat media this device keeps (GB; Settings → Storage & data, MediaCacheCap).
    var mediaCapGB = MediaCacheCap.load()
    /// The app lock (Features/Security/AppLock.swift): off by default, this device only.
    let appLock = AppLockController()
    /// Lockdown mode (Features/Privacy/Lockdown.swift). Choosing the lockdown code (Features/Security/AppCodeLock.swift).
    var codeSetupOpen = false
    /// Why something isn't possible in lockdown, shown by the topmost of the hosts (`showsLockdownNotice`).
    var lockdownNotice: LockdownRefusal?
    var lockdownNoticeHosts: [UUID] = []
    /// Some settings of a lockdown switch haven't been changed yet (Settings > Privacy says so).
    var lockdownOpen = false
    /// The ordinary settings still being sent one by one after a lockdown switch.
    @ObservationIgnored var lockdownPlanTask: Task<Void, Never>?
    /// Hidden-post notices announced this launch (each once; AppModel+Moderation.swift).
    var announcedNotices: Set<String> = []
    /// Live guests without an account: public profiles and posts from the server (web
    /// GuestBrowse `/public/preview`); nil until loaded. `publicPreviewFailed`: the last load failed.
    var publicPreview: PublicPreview?
    var referencedPosts: [String: Post] = [:]
    /// Shared posts in chats, as the core last answered (docs/specs/chat-shared-items.md).
    var sharedPostStates: [String: SharedPostState] = [:]
    var publicPostMedia: [String: [LivePostMedia]] = [:]
    var publicEvents: [EventItem] = []
    /// Conference programmes from the server by parent event id, the sessions the last server
    /// search found, and the state of marked sessions last announced (AppModel+Conference.swift).
    var conferenceProgrammes: [String: ConferenceProgramme] = [:]
    var searchedSessions: [EventItem] = []
    var conferenceSeen: [String: ConferenceSeen] = ConferenceChanges.load()
    /// Joined community listings: the account's synced list, mirrored from the live session
    /// (the demo keeps its own in the sealed private settings).
    var joinedListings = Set(PrivatePrefs.shared.stringArray(forKey: "joinedListings") ?? []) // i18n-ignore: defaults key
    /// Interested events (private, synced) and the marks of people met: mirrored from the live
    /// session; the demo keeps its own in the sealed private settings.
    var interestedEvents = Set(PrivatePrefs.shared.stringArray(forKey: "interestedEvents") ?? []) // i18n-ignore: defaults key
    var peerEventMarks: [String: [EventMarks.Mark]] = [:]
    var liveSpaces: [SpaceItem] = []
    var spaceCatalogRevision = 0
    var publicPreviewFailed = false
    var connectionScan: ConnectionQR.Code?
    /// Scanned without a guest profile and not connected yet, by person id (AppModel+ScanChats.swift).
    var waitingScans: [String: WaitingScan] = [:]
    var contactMedia: ContactMediaSelection?
    var visibleProfileMedia: VisibleProfileMedia?
    var profilePictureOrigin: CGRect?
    /// A reply to someone's profile picture waiting above the composer of the one-to-one chat with
    /// them (docs/specs/profile-picture-history.md; AppModel+ProfilePictures.swift).
    var pictureReplyDraft: PictureReplyDraft?
    /// The demo's profile pictures (generated past pictures, likes, your own history), kept in
    /// this session only (web profile-pictures.ts `fixtureProfilePictures`).
    var demoProfilePictures = DemoProfilePictures()
    /// A contact invite link the app opened (docs/specs/invite-links.md): kept in memory only,
    /// never logged; the invite sheet shows while it is set (Features/Guest/InviteSheet.swift).
    var inviteLink: InviteLink?
    var contactInvitePreview: String?
    /// A profile link the app opened (docs/specs/profile-links.md): its code stays in memory only,
    /// never logged; the profile opens and Message starts a chat at once
    /// (Features/Profile/AppModel+ProfileLinks.swift).
    var profileLink: ProfileLink?
    /// The name sheet for Message on that profile without an identity on this device (person id).
    var profileLinkSheet: String?
    /// Fixture met requests are local. Live requests come from the server.
    var profileLinkMetChat: String?
    var fixtureMetAsked: Set<String> = []
    /// A group invite link the app opened (docs/specs/group-invite-links.md): kept in memory only,
    /// never logged; the join sheet shows over Chats while it is set
    /// (Features/Chats/GroupJoinSheet.swift).
    var groupInvite: GroupInvite?
    /// UI tests: a fixed join-sheet state (`-SHGroupJoinPreview signedIn|waiting|expired`;
    /// web GroupJoinPanel preview variants).
    var groupJoinPreview: String?
    /// The fixture demo's profile link version and email setting (web fixtures.ts `profileLinks`).
    var demoInviteVersion = 1
    var demoEmailRequests = true
    /// The public People directory (docs/specs/message-requests.md; Features/People/AppModel+Directory.swift):
    /// the pages shown, for which viewer and city (`directoryKey`), and the account's own public profile.
    var directory = PublicDirectoryState()
    @ObservationIgnored var directoryKey = ""
    var ownPublicProfile: OwnPublicProfile?
    /// Directory people opened from elsewhere (a request card, a link) that are not on the loaded pages.
    var directoryVisited: [String: DirectoryPerson] = [:]
    /// Own profile: the header's name was tapped; About me starts editing the private name
    /// (Features/Profile/OwnAboutView.swift).
    var ownNameEditPending = false
    /// The fixture demo's message requests you sent and its settings
    /// (Features/People/AppModel+MessageRequests.swift).
    var demoMessageOutgoing: [MessageRequest] = []
    var demoDiscovery = DiscoverySettings()
    /// Live mode: one person's posts page (web ProfilePage `authorPosts`), by person id.
    var authorPosts: [String: [Post]] = [:]
    /// Events and projects (Features/Events/AppModel+Items.swift): covers and photos of items
    /// composed in the fixture demo (this launch only, like the web's object URLs), live
    /// projects per person id, the in-app notices not yet dismissed, and the open composer or
    /// report dialog.
    var itemMedia: [String: [PostAttachment]] = [:]
    var itemProjects: [String: [Project]] = [:]
    var itemNotices: [ItemNotice] = []
    var itemSheet: ItemSheet?
    /// "Create event here" on a space page: the event composer opens with this space chosen.
    var eventPresetSpace: SpaceItem?
    /// Calendar entries saved in this run, and what the editor was last given (UI tests).
    var calendarAddedNow: Set<String> = []
    var calendarEntry = ""
    /// Live post media decrypted on this device for this launch, by post id.
    @ObservationIgnored var liveMedia: [String: [PostAttachment]] = [:]
    @ObservationIgnored var liveMediaLoading: Set<String> = []
    @ObservationIgnored var liveMediaFailed: Set<String> = []
    /// Failed attempts per post since its last success (LiveMediaRetry: two retries, then the
    /// card says "not available").
    @ObservationIgnored var liveMediaAttempts: [String: Int] = [:]
    /// Posts whose media the server no longer has (gone, expired, damaged): not tried again
    /// until the feed is refreshed or Try again is tapped.
    @ObservationIgnored var liveMediaGone: Set<String> = []
    /// Live posts whose media could not be loaded: the card says so with Try again instead of a
    /// silent placeholder (Marco, 12 Dec 2026; web `mediaUnavailable`).
    var liveMediaUnavailable: Set<String> = []
    /// Live posts whose full photos or video the viewer loaded (or is loading).
    @ObservationIgnored var liveMediaFull: Set<String> = []
    /// Keeps posting and uploads going for a while when the app leaves the foreground.
    @ObservationIgnored lazy var postingBackground = PostingBackground()

    /// The data boundary (web `backend/types.ts`): fixtures today, the Rust core via UniFFI later.
    @ObservationIgnored lazy var backend: any Backend = FixtureBackend(holder: self)
    /// The private sticker library (Features/Chats/Stickers): the core's packs for a live
    /// session, packs in files on this device for the fixture demo.
    @ObservationIgnored lazy var stickerLibrary = StickerLibraryModel.make(
        live: guest.live, guestActive: { [weak self] in self?.guest.active ?? true })
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// The encrypted chat list cache (Features/Chats/AppModel+ChatListCache.swift).
    @ObservationIgnored var chatListSaveTask: Task<Void, Never>?
    @ObservationIgnored var chatListSaved: ChatListSnapshot?
    /// Offline (App/AppModel+Offline.swift): the network state and the sealed feed.
    let connectivity = Connectivity()
    /// Fresh faces and the one-time filter tip on People (Features/People/PeopleDiscoveryStore.swift).
    let peopleDiscovery = PeopleDiscoveryStore()
    @ObservationIgnored var feedCacheSaveTask: Task<Void, Never>?
    @ObservationIgnored var feedCacheSaved: FeedSnapshot?
    @ObservationIgnored var feedCacheRestored = false
    /// Widgets (Features/Widgets/AppModel+Widgets.swift): the last sealed record and its pictures.
    @ObservationIgnored var widgetRefreshTask: Task<Void, Never>?
    @ObservationIgnored var widgetSaved: WidgetSnapshot?
    @ObservationIgnored var widgetPictures: [String: Data] = [:]
    @ObservationIgnored var cachedChatAccount: String?
    @ObservationIgnored let launchedAt = Date()
    @ObservationIgnored var loggedFirstChatSync = false
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var publishedPostTask: Task<Void, Never>?

    init(repository: SocialRepository, seed: String? = nil, postMediaDirectory: URL? = nil) {
        self.repository = repository
        var initialState = repository.loadState()
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest"), arguments.contains("-SHDiscoveryClusterFixture"),
           var event = initialState.events.first(where: { $0.id == "crafting" }) {
            initialState.events = initialState.events.filter { $0.id == "zine-fair" }
            event.id = "evening"
            event.title = "Evening repair" // i18n-ignore: synthetic UI test fixture
            event.date = "Fri, Jan 8" // i18n-ignore: synthetic UI test fixture
            event.time = "18:00"
            event.startsAt = "2027-01-08T17:00:00Z"
            initialState.events.append(event)
            event.id = "morning"
            event.title = "Morning repair" // i18n-ignore: synthetic UI test fixture
            event.time = "10:00"
            event.startsAt = "2027-01-08T09:00:00Z"
            initialState.events.append(event)
        }
        self.state = initialState
        self.settings = repository.loadSettings()
        self.circleSeed = seed ?? UUID().uuidString
        let directory = postMediaDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("SocialHubPostMedia-" + UUID().uuidString, isDirectory: true)
        self.postMedia = LocalPostMediaStore(directory: directory)
        // Decrypted media from earlier launches goes in the background (F5): never delays
        // People or Posts.
        let current = postMedia.liveDirectory
        Task.detached(priority: .background) { LocalPostMediaStore.sweepEarlierLaunches(keeping: current) }
        // Own post media an older build kept in plaintext: sealed and shredded, in the background.
        let ownMedia = postMedia
        Task.detached(priority: .background) { ownMedia.migrate() }
        let profileStore = GuestSession.profileStore()
        let testing = ProcessInfo.processInfo.arguments.contains("-SHUITest")
        let draft = testing ? PostDraftStore.temporary() : DataMode.live ? PostDraftStore.standard()
            : PostDraftStore(directory: directory.deletingLastPathComponent().appendingPathComponent("DemoPostDraft", isDirectory: true))
        draft.pruneOrphans()
        self.postDraft = draft
        self.mediaStore = ChatMediaStore.standard(live: DataMode.live && !testing)
        // Voice drafts: sealed (VoiceSession.swift); the recorder's working files in the temporary folder.
        if DataMode.live && !testing {
            self.voice = VoiceSession(folder: FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubVoiceWork", isDirectory: true),
                                      drafts: SealedFolder(purpose: "voice-drafts"),
                                      legacy: Self.applicationSupport?.appendingPathComponent("VoiceDrafts", isDirectory: true))
        } else {
            let id = UUID().uuidString
            self.voice = VoiceSession(folder: FileManager.default.temporaryDirectory.appendingPathComponent("SocialHubVoiceWork-" + id, isDirectory: true),
                                      drafts: SealedFolder(directory: FileManager.default.temporaryDirectory
                                          .appendingPathComponent("SocialHubVoiceDrafts-" + id, isDirectory: true),
                                                           service: "dev.socialhub.voice-drafts-test", tag: "socialhub-voice-drafts-test"))
        }
        let live = LiveCore.makeSession(profileStore: profileStore, postFiles: draft.files)
        self.guest = GuestSession(active: GuestPreviewLabel.fixtureGuest, store: profileStore, live: live)
        guest.onError = { [weak self] message in self?.notify(message) }
        live?.onChange = { [weak self] in self?.mirrorLive() }
        #if os(iOS)
        if !testing {
            live?.onPeerProfileImage = { [weak self, weak live] sender, path in
                guard let self, let live, live.isSignedIn else { return }
                self.notificationAvatars.update(sender: sender, path: path, store: live.profileImageStore)
            }
        }
        #endif
        live?.pickedMeetingPlace = { [weak self] in self?.pickedMeetingPlace(at: $0) }
        live?.onContactsChanged = { [weak self] in Task { await self?.loadLiveContacts() } }
        live?.privatePhotoEvidence = { [weak live] photo in
            guard let live else { throw CoreError("403: account_required") }
            #if DEBUG
            if SignupTestCore.active { return nil }
            #endif
            try await PrivatePhotoChecks.shared.check(photo.large)
            do {
                return try await PrivatePhotoAttest.evidence(for: photo, live: live)
            } catch {
                throw CoreError("503: image_check_unavailable")
            }
        }
        live?.privateBackgroundEvidence = { [weak live] picture in
            guard let live else { throw CoreError("403: account_required") }
            // Nudity only: a background needs no face.
            if try await PrivatePhotoChecks.shared.isSensitive(picture.header) {
                throw CoreError("422: image_explicit")
            }
            do {
                return try await PrivatePhotoAttest.evidence(for: picture, live: live)
            } catch {
                throw CoreError("503: image_check_unavailable")
            }
        }
        live?.groupPhotoEvidence = { [weak live] photo in
            guard let live else { throw CoreError("403: account_required") }
            if try await PrivatePhotoChecks.shared.isSensitive(photo.large) {
                throw CoreError("422: image_explicit")
            }
            do {
                return try await PrivatePhotoAttest.evidence(for: photo, live: live)
            } catch {
                throw CoreError("503: image_check_unavailable")
            }
        }
        live?.isChatMuted = { [weak self] id in
            guard let chat = self?.state.conversations.first(where: { $0.id == id }) else { return false }
            return ChatActions.isMuted(chat, now: Date())
        }
        // Deleted on another device: clear this one too (Features/Privacy/AppModel+Privacy.swift).
        live?.onAccountDeleted = { [weak self] in Task { await self?.wipeDeletedElsewhere() } }
        // Signed out from another device (Settings → Security): clear this one too.
        live?.onDeviceSignedOut = { [weak self] in Task { await self?.wipeSignedOutElsewhere() } }
        // Signed in to an existing account here: offer to bring the chat history.
        live?.onHistorySetupDue = { [weak self] in self?.markHistorySetupDue() }
        if testing && ProcessInfo.processInfo.arguments.contains("-SHTestCommunityChannels") {
            let community = ChatCommunity(id: "workshop-collective", title: "Workshop Collective") // i18n-ignore: UI test fixture name
            for (index, title) in ["Woodworking", "Sewing"].enumerated().reversed() {
                guard (try? state.createGroup(name: title, personIds: [])) != nil else { continue }
                state.conversations[0].id = "workshop-\(index)"
                state.conversations[0].community = community
                state.conversations[0].messages = []
                state.conversations[0].unread = index
            }
        }
        // Offline banner and the refresh when the network comes back (docs/specs/offline.md).
        startConnectivity()
        voice.notify = { [weak self] message in self?.notify(message) }
        if Self.stickerFixtureRequested { Task { await self.seedStickerFixture() } }
        // On-device voice transcripts: the model (downloaded automatically) and the sender's
        // transcription after Stop (Features/Chats/AppModel+Transcripts.swift).
        startTranscription()
        seedChatMessageState()
    }

    #if os(iOS)
    let notificationAvatars = NotificationAvatars()
    #endif
    var spotlightContactsAccount: String?
    var spotlightImportedContacts: [String: SavedContact] = [:]
    @ObservationIgnored var liveContactsRevision = 0
    var contactPhotoRevision = 0
    @ObservationIgnored var loadingContactPhotos: Set<String> = []

    // MARK: Live core

    /// Starts (or reopens) the live session once the UI shows.
    func startLive() async {
        guard let live = guest.live else { return }
        loadWaitingScans()
        await restoreChatListCache()
        await live.start()
        // Lockdown is in the encrypted preferences (docs/specs/lockdown.md): this device follows it.
        Task { await loadLockdown() }
        checkChatListAccount()
        if let notice = live.notice {
            live.notice = nil
            notify(notice)
        }
        await loadLiveContacts()
        mirrorLive()
        _ = updateSpotlightIndex()
        // Media sync: register this device, keep media on arrival, serve the other devices.
        startMediaSync()
    }

    /// Adds a passkey to the account through the OS passkey sheet (web AccountGate "Add a passkey").
    func addPasskey() {
        guard let live = guest.live, live.isSignedIn else { return }
        // A passkey change needs a recent "Confirm it’s you" (docs/specs/account-security.md):
        // runSecurity asks for it and retries (Features/Security/AppModel+Security.swift).
        Task {
            if let message = await runSecurity(.addPasskey) { notify(message) }
        }
    }

    /// Log out of the account on this device (web real.ts signOut).
    func signOutLive() {
        guard let live = guest.live else { return }
        Task {
            do {
                try await live.signOut()
                _ = updateSpotlightIndex()
                // Signing out clears this device completely (owner decision 28 Nov 2026, web
                // real.ts signOut): keys, journal, contacts, local profile, files and settings.
                await wipeDevice()
                mirrorLive()
                notify(L10n.Settings.loggedOutCleared)
            } catch {
                notify(CoreErrors.message(error))
            }
        }
    }

    /// Live people, chats and (signed in) the feed into `state`, so the existing screens show
    /// them (web real.ts). Guests keep the sample posts.
    func mirrorLive() {
        guard let live = guest.live else { return }
        if let notice = live.notice {
            live.notice = nil
            notify(notice)
        }
        var next = state
        let unreadBefore = Set(state.conversations.filter { $0.unread > 0 }.map(\.id))
        defer {
            // Read on another device: take the chat's delivered notifications away too.
            for chat in state.conversations where chat.unread == 0 && unreadBefore.contains(chat.id) {
                NotificationSync.shared.read(chat.id)
            }
        }
        LiveMirror.apply(people: live.people, chats: live.chats, openChatId: live.openChatId,
                         reminders: live.isSignedIn ? live.reminders.mapValues(\.at) : nil, to: &next)
        let me = state.me.id
        LiveMirror.apply(posts: live.isSignedIn ? (live.posts ?? []) : nil,
                         fixtures: repository.loadState().posts.filter { $0.authorId != me },
                         media: liveMedia, to: &next)
        LiveMirror.apply(events: live.isSignedIn ? (live.events ?? []) : nil,
                         fixtures: repository.loadState().events, to: &next)
        if live.isSignedIn, joinedListings != live.joinedListings { joinedListings = live.joinedListings }
        if live.isSignedIn, interestedEvents != live.interestedEvents { interestedEvents = live.interestedEvents }
        if live.isSignedIn, peerEventMarks != live.peerEventMarks { peerEventMarks = live.peerEventMarks }
        // Received space check-ins (peer cards) feed "At <space> now"; nothing to copy, the
        // People views read `live.peerSpaceCheckins` directly (AppModel+Checkins.swift).
        let added = state.conversations.filter { $0.enrolling == true }.map(\.id)
            .filter { id in next.conversations.first(where: { $0.id == id })?.enrolling != true }
        let profileImagesChanged = next.people.map(\.avatar) != state.people.map(\.avatar)
        let spotlightRecordsChanged = next.people != state.people || next.posts != state.posts || next.events != state.events
        if next != state { state = next }
        if spotlightRecordsChanged { _ = updateSpotlightIndex() }
        if profileImagesChanged { scheduleFeedCacheSave() }
        #if os(iOS)
        // The paired watch gets the real People list with thumbnails (WatchCompanion.sendPeople).
        WatchCompanion.shared.peopleChanged()
        #endif
        ChatMediaCache.shared.prune(state.conversations)
        scheduleChatListSave()
        NotificationSync.shared.run(self)
        // This device was just added to a chat: what failed while it waited is sent now.
        for id in added { retryAfterEnrollment(in: id) }
        syncRequestChats()
        loadLiveMedia()
        // New messages may carry media: download what the settings allow (docs/specs/media-sync.md).
        scheduleMediaPass()
    }

    func markPostPublished(_ id: String) {
        publishedPostID = id
        publishedPostTask?.cancel()
        publishedPostTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled { self?.publishedPostID = nil }
        }
    }

    // MARK: Navigation

    var currentRoutes: [Route] { routes[paneOwner] ?? [] }
    func hasSectionItems(_ section: AppSection) -> Bool {
        switch section {
        case .home: true
        case .people: !allPeople.isEmpty || !PrivateMessengers.ownContacts(state.contacts, people: allPeople).isEmpty
        case .posts: !visiblePosts(filter: .all, audience: .all, searchOverride: "").isEmpty || (showsPublicPreview && publicPreview?.posts.isEmpty == false)
        case .events: !state.events.isEmpty
        case .spaces: !state.spaces.isEmpty
        case .chats: !state.conversations.isEmpty
        default: false
        }
    }

    var topRoute: Route? { currentRoutes.last }

    var showsOwnPostComposer: Bool {
        if case .ownPost? = topRoute { return true }
        let ownsProfile = topRoute?.isOwnProfile == true || (section == .profile && topRoute == nil)
        return ownsProfile && (profileViews["me"]?.tab ?? .posts) == .posts
    }

    /// The add button of a section that handles it itself (compose post, new event/space, new chat).
    var pendingAdd: AppSection?
    /// The chat whose composer takes the focus once it shows (the widgets' Message button).
    var widgetComposeChat: String?
    /// Sharing into SocialHub (Features/Share): the post or event composer's start from a share,
    /// and the share sheet shown inside the app.
    var sharedPostDraft: SharedPostDraft?
    var sharedEventDraft: SharedEventDraft?
    var inAppShare: InAppShare?

    func requestAdd(in section: AppSection) {
        if section == .events || section == .spaces {
            guard mayComposeGathering() else { return }
        }
        // Creating events needs a subscription, any plan (docs/specs/subscriptions.md); spaces stay free.
        if section == .events, !mayPublish(.event) { return }
        pendingAdd = section
    }

    /// Set the slide direction before the animated switch so the leaving page slides the right way.
    func prepareSwitch(to next: AppSection) {
        let direction = section.direction(to: next)
        if direction != 0 { sectionDirection = direction }
    }

    func select(_ next: AppSection, retainPane: Bool = false) {
        guard next != section else { return }
        tabPane.switchTab(from: section, to: next, keepVisible: retainPane) { routes[$0]?.isEmpty == false }
        returningToTab = next.isOverview
        let direction = section.direction(to: next)
        if direction != 0 { sectionDirection = direction }
        overlay = .none
        section = next
    }

    var sectionTopRequests: [AppSection: Int] = [:]

    func reselectTab() {
        guard section.isOverview else { return }
        if topRoute != nil {
            // The wide pane may belong to another tab. Reset only this tab's stack.
            routes[section] = []
            tabPane.useOwnPane()
            returningToTab = false
        } else {
            mapMode.remove(section)
            sectionTopRequests[section, default: 0] += 1
        }
    }

    func push(_ route: Route) {
        if route == .shareProfile { QRTiming.shared.opened() }
        tabPane.useOwnPane()
        returningToTab = false
        overlay = .none
        routes[section, default: []].append(route)
    }

    /// Replace the detail pane content (large screens keep one context page per section).
    func show(_ route: Route) {
        if route == .shareProfile { QRTiming.shared.opened() }
        tabPane.useOwnPane()
        returningToTab = false
        overlay = .none
        routes[section] = [route]
    }

    func openOwnProfile() {
        guard topRoute?.isOwnProfile != true else { return }
        push(.person("me"))
    }

    func openOwnPost(_ destination: OwnPostDestination) {
        let route = Route.ownPost(destination)
        guard topRoute != route else { return }
        push(route)
    }

    func openConnectionScan(_ code: ConnectionQR.Code) {
        select(.people)
        withAnimation(Motion.fade) { connectionScan = code }
    }

    func openScannedProfile(_ personId: String) {
        if section != .people { select(.people) }
        profileViews[personId, default: ProfileViews()].tab = .aboutMe
        show(.person(personId))
    }

    func openPostURL(_ url: URL) {
        if guest.isLive, let code = ConnectionQR.parse(url.absoluteString) {
            openConnectionScan(code)
            return
        }
        // `/g/<token>#k=<secret>`: a group invite link (docs/specs/group-invite-links.md); the join
        // sheet opens over Chats with the group's chat blurred behind it (web captureGroupInvite).
        if let invite = GroupInvites.parse(url) {
            groupInvite = invite
            if section != .chats { select(.chats) }
            return
        }
        // `/u/<id>#c=<code>&f=<fingerprint>` (and old `/i/<code>` links): someone's profile link
        // (docs/specs/profile-links.md); their public profile opens in People, no sign-up wall
        // (web captureProfileLink + startProfileVisit).
        if let link = ProfileLinks.parse(url) {
            openProfileLinkURL(link)
            return
        }
        // `/i#f=<fingerprint>&a=1&t=<token>`: a contact invite (docs/specs/invite-links.md);
        // the invite sheet opens over People (web captureInviteLink → `/#people`).
        if let link = InviteLinks.parse(url) {
            inviteLink = link
            if section != .people { select(.people) }
            return
        }
        // `/?moderation=status`: Settings → Account and profile → Moderation status.
        if ModerationLink.opensStatus(url) {
            openModerationStatus()
            return
        }
        // `/s/<code>` (3-15 characters): a short link for a space, event, post or profile; the
        // server (demo: this device) says what it names. Long `?panel=` / `/u/` links still work.
        if let code = ShortLinks.code(url) {
            openShortLink(code)
            return
        }
        // `/s/<token>#k=<key>`: a post shared by link (the key stays in memory only).
        if let target = ShareLinks.target(url) {
            openSharedLink(target)
            return
        }
        // `/u/<account id>` (demo `/u/~<id>`): a shared public profile (ProfileShareSheet.swift).
        if let id = PublicProfileShare.personId(url) {
            openProfileLink(id)
            return
        }
        if let item = SharedPostLink.gathering(from: url) {
            switch item.kind {
            case "event": openEvent(item.id)
            case "space": select(.spaces); push(.space(item.id))
            case "project": push(.project(item.id))
            default: break
            }
            return
        }
        if let id = SharedPostLink.postID(from: url) {
            if section != .posts { select(.posts) }
            if topRoute != .post(id) { push(.post(id)) }
            return
        }
        if url.fragment == "chats",
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "community" })?.value,
           !id.isEmpty, id.utf8.count <= 80,
           id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }) {
            select(.chats)
            communitySheet = .detail(id)
            return
        }
        guard let destination = OwnPostDestination(url: url) else { return }
        if let fragment = url.fragment, let origin = AppSection(rawValue: fragment), origin.isOverview {
            select(origin)
        } else if !section.isOverview || (section == .start && topRoute == nil) {
            select(.posts)
        }
        openOwnPost(destination)
    }

    enum CommunitySheet: Equatable {
        case create(space: String?)
        case detail(String)
    }

    var communitySheet: CommunitySheet?
    /// "Invite people" for this group chat, over the whole shell.
    var groupInviteSheet: String?
    /// Bumped to close dialogs that screens keep in their own state (`showGroupChat`).
    var dismissRequests = 0
    var communityRevision = 0

    func clearOwnPostTarget() {
        guard case .ownPost? = topRoute, var stack = routes[paneOwner] else { return }
        stack[stack.count - 1] = .person("me")
        routes[paneOwner] = stack
    }

    func pop() {
        guard var stack = routes[paneOwner], !stack.isEmpty else { return }
        stack.removeLast()
        routes[paneOwner] = stack
        if stack.isEmpty { tabPane.useOwnPane() }
    }

    func popToRoot() {
        routes[paneOwner] = []
        tabPane.useOwnPane()
    }

    /// Title for the "‹ Section" breadcrumb of a detail page.
    /// Back returns to the screen behind (the route stack is the real navigation history; web
    /// lib/panels.ts `screenLabel`): your profile is "Profile", a person their name, other screens
    /// by kind; nothing behind, the section.
    var breadcrumbTitle: String {
        if let parent = currentRoutes.dropLast().last {
            switch parent {
            case .person("me"), .ownPost: return L10n.Common.profile
            case .person(let id): return person(id)?.name ?? L10n.Common.profile
            case .project: return L10n.Shell.kindProjects
            case .event: return L10n.Shell.kindEvent
            case .space: return L10n.Shell.kindSpace
            case .post: return L10n.Shell.kindPost
            case .chat: return L10n.Shell.kindChat
            case .contact: return L10n.Shell.kindContact
            case .shareProfile: return L10n.Common.share
            }
        }
        if paneOwner == .profile {
            switch topRoute {
            case .event?, .post?: return L10n.Common.profile
            default: break
            }
        }
        return paneOwner == .profile ? AppSection.people.title : paneOwner.title
    }

    func clearChatPresentation() {
        notificationChat = nil
        tabPane.useOwnPane()
        chatDrafts.removeAll()
        chatDraftMentions.removeAll()
        chatScrolls.removeAll()
    }

    // MARK: People lookup

    /// Fixture people are demo filler wherever fixture content carries the "Dummy" label (the
    /// guest preview and live mode; web `asDemoFiller(samplePeople)`): never shown as connections.
    var fixturePeopleAreFiller: Bool { GuestPreviewLabel.enabled }

    /// A person as the screens see them: fixture people marked as filler when they are (live
    /// accounts, "acct:…", never are).
    func shown(_ person: Person) -> Person {
        guard fixturePeopleAreFiller, !person.id.hasPrefix(LiveMirror.personPrefix), person.dummy != true else { return person }
        var copy = person
        copy.dummy = true
        return copy
    }

    /// Saved people as the screens see them (`shown`).
    var shownPeople: [Person] { state.people.map(shown) }

    /// Everyone the People section can show: saved people plus the first N example people
    /// (demo filler, left out when `DemoFiller.enabled` is off).
    var allPeople: [Person] {
        let saved = shownPeople
        let ids = Set(saved.map(\.id))
        let edits = Dictionary(state.populationEdits.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let pool = (DemoFiller.enabled ? fixtures.population.prefix(settings.nearbyPeople) : [])
            .filter { !ids.contains($0.id) }
            .map { edits[$0.id] ?? $0 }
        return saved + pool
    }

    func person(_ id: String) -> Person? {
        if id == "me" { return guest.active || guest.isLive ? guestMe : state.me }
        // A saved contact's card id ("contact:<id>"): its person-shaped card, photo included.
        if let contactId = ContactBook.contactId(fromCard: id) {
            return state.contacts.first { $0.id == contactId }.map(ContactBook.person)
        }
        if let person = state.people.first(where: { $0.id == id }) { return shown(person) }
        if let visitor = visitPeople[id] { return visitor }
        // The public People directory (signed in: `acct:<id>`; guests: `public-preview:<id>`).
        if let listed = directoryCard(id) { return listed }
        if id.hasPrefix(PublicPreviewAPI.personPrefix) {
            return publicPreview?.people.map { PublicPreviewAPI.person($0, api: publicAPI) }.first { $0.id == id }
        }
        if id.hasPrefix(PublicPreviewAPI.authorPrefix) {
            let key = String(id.dropFirst(PublicPreviewAPI.authorPrefix.count))
            guard let item = publicPreview?.posts.first(where: { ($0.authorId ?? $0.username) == key }) else {
                return PublicPreviewAPI.author(username: key)
            }
            var author = PublicPreviewAPI.author(username: item.username, accountId: item.authorId)
            author.avatar = PublicPreviewAPI.photoURL(api: publicAPI, author: item.authorId, version: item.photoVersion)
            return author
        }
        if let edited = state.populationEdits.first(where: { $0.id == id }) { return edited }
        return fixtures.population.first { $0.id == id }
    }

    /// "We both have met": real shared connections only (fixture pairs or the core's matches).
    func mutualConnections(of person: Person) -> [Person] {
        MutualConnections.of(person, people: shownPeople, pairs: fixtures.fixtureConnections ?? [])
    }

    /// Update a person wherever they live (saved people, example population, or me).
    func updatePerson(_ id: String, _ change: (inout Person) -> Void) {
        if id == "me" { change(&state.me); return }
        if let index = state.people.firstIndex(where: { $0.id == id }) { change(&state.people[index]); return }
        if let index = state.populationEdits.firstIndex(where: { $0.id == id }) { change(&state.populationEdits[index]); return }
        if var person = fixtures.population.first(where: { $0.id == id }) {
            change(&person)
            state.populationEdits.append(person)
        }
    }

    /// A guest's own profile (and in live mode an account's): a guest's private name (guests have
    /// no username since 30 Nov 2026) or the account username, and no photo (the generated avatar
    /// once the device has an identity, else the person glyph; an account its own profile
    /// picture), never the
    /// fixture person's picture or details (web real.ts `applyGuestMe` / `signedIn` /
    /// `applyOwnAvatar` set the same fields).
    var guestMe: Person {
        var me = state.me
        let signedIn = guest.live?.isSignedIn == true
        let shown = signedIn ? guest.username : guest.name
        me.name = shown.isEmpty ? "You" : shown
        me.handle = signedIn ? guest.username : ""
        // An account's own profile picture: private, else public (AI label); "" shows the
        // generated avatar (GeneratedAvatars.shows).
        let avatar = guest.live?.ownAvatar
        me.avatar = avatar?.path ?? ""
        me.avatarAi = avatar?.ai == true ? true : nil
        me.cover = ""
        // Never the fixture cover: an account's own background (private, else public; web
        // real.ts `applyOwn`), none for guests.
        me.background = guest.live?.ownBackground
        me.tagline = ""
        me.about = ""
        me.location = ""
        // Live: your interests from the account and your private profile; the fixture guest none.
        me.interests = guest.live?.ownInterests ?? []
        me.privateInterests = guest.live?.ownPrivateInterests
        me.filterProfile = ownPublicProfile?.filterProfile
        me.privateFilterProfile = guest.live?.ownPrivateFilterProfile
        // An account's private name (shown large on the own profile, @username below; on own met
        // and close-friends posts; web real.ts `demo.me.privateName`).
        me.privateName = signedIn ? guest.live?.ownPrivateName : (guest.name.isEmpty ? nil : guest.name)
        // About me for people you've met (your private profile) and for everyone (public profile).
        me.privateAbout = guest.live?.ownPrivateAbout
        me.privateHomeCity = guest.live?.ownPrivateHomeCity
        // An account's home address and who sees it (its own encrypted record); never the fixture's.
        me.homeAddress = signedIn ? guest.live?.ownHomeAddress : nil
        me.homeAddressVisibility = me.homeAddress == nil ? nil : guest.live?.ownHomeVisibility
        me.publicAbout = signedIn ? ownPublicProfile?.about : nil
        me.publicLinks = signedIn ? ownPublicProfile?.links : nil
        me.currentCity = nil
        me.homeCity = nil
        me.country = nil
        me.connected = false
        return me
    }

    var grouper: ListGrouper { ListGrouper(knownCities: fixtures.knownCities) }
    var here: String { ownLocation.current?.city ?? state.me.currentCity ?? "Berlin" } // i18n-ignore: demo city (content)

    // MARK: Feedback

    func notify(_ message: String) {
        notify(message, action: nil)
    }

    /// A toast with an optional action button ("Chat archived · Undo"); with an action it stays
    /// a little longer (5 s instead of 3.2 s), like the web.
    func notify(_ message: String, action: ToastAction?) {
        toast = message
        toastAction = action
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(action == nil ? 3.2 : 5))
            guard !Task.isCancelled else { return }
            self?.toast = nil
            self?.toastAction = nil
        }
    }

    /// Runs the toast's action once and closes the toast.
    func runToastAction() {
        let run = toastAction?.run
        toastAction = nil
        toast = nil
        toastTask?.cancel()
        run?()
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            do { try self.repository.save(self.state) } catch { self.notify(L10n.Settings.saveFailed) }
        }
    }

    func resetDemo() {
        do {
            try repository.reset()
            try postMedia.reset()
        } catch {
            notify(L10n.Settings.resetFailed)
            return
        }
        state = repository.loadState()
        publishedPostID = nil
        routes = [:]
        clearChatPresentation()
        mapMode = []
        postsGrid = false
        postsLoudMode = false
        profileViews = [:]
        searches = [:]
        sorts = [:]
        peopleFilterPreferences = PeopleFilterPreferences()
        sectionInterests = [:]
        onlyMine = []
        narrowing = GatheringNarrowing()
        notify(L10n.Settings.resetDone)
    }
}
