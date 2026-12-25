// The live session of the app against the shared Rust core: who is signed in on this device,
// the local profile gate (username + Terms/Privacy consent BEFORE any device identity), live
// connections and their end-to-end exchanged usernames, pending requests (People row and tab
// badge), the chat list and messages, and the poll loop (3 s while the app is active) that turns
// changes into in-app banners. All protocol work happens in the core; this only orders ops and
// maps results into presentation state, exactly like the web's real backend.
//
// Web counterparts: frontend/src/lib/backend/real.ts (session, ensureGuestIdentity,
// connectDevice, socialSource, connection codes, chats; posts in LivePosts.swift), frontend/src/lib/social.ts (pollSocial,
// displayName), frontend/src/lib/local-profile.ts (requireLocalProfile),
// frontend/src/lib/backend/AccountGate.tsx (SignUp, LogIn, username check)
import Foundation
import Observation

public enum LivePhase: String, Sendable {
    case starting, signedOut, guest, signedIn, lockedElsewhere, failed
}

/// `status` from the core: who is signed in on this device.
public struct CoreStatus: Equatable, Sendable {
    public var signedIn: Bool
    public var anonymous: Bool
    public var guestOnline: Bool
    public var accountId: String?
    public var accountUsername: String?
    /// The identity's public signing key: the source of its generated avatar (GeneratedAvatar.swift).
    public var signingPublicKey: String?
    public var email: String?
    public var deviceId: String?

    public init(_ json: JSONValue) {
        signedIn = json["signed_in"].bool ?? false
        anonymous = json["anonymous"].bool ?? false
        guestOnline = json["guest_online"].bool ?? false
        accountId = json["account"]["id"].text
        accountUsername = json["account"]["username"].text
        signingPublicKey = json["account"]["signing_public_key"].text
        email = json["email"].text
        deviceId = json["device_id"].text
    }
}

/// Why and how the username and consent sheet is open.
public struct ProfilePrompt: Hashable, Sendable {
    public var reason: ProfileReason
    public var renewal: Bool
    public init(reason: ProfileReason, renewal: Bool) { self.reason = reason; self.renewal = renewal }
}

/// Someone known from the core (connection, request, chat member). `id` is "acct:<core id>".
public struct LivePerson: Identifiable, Equatable, Sendable {
    public var id: String
    public var coreId: String
    public var username: String
    /// Username received end-to-end encrypted from this person (peer card), if any.
    public var cardName: String?
    /// What the app shows: the E2E name, else the account username, else "Someone xxxx".
    public var name: String
    public var connected: Bool
    public var closeFriend: Bool
    /// "You've both met": app ids of your connections this person is also connected with
    /// (`peer_cards_sync` → `mutuals`); nil until the core sends any.
    public var mutualIds: [String]? = nil
    /// Their shown profile picture (`ProfileImageStore` path): the private one for a connection,
    /// else the public one; nil shows initials (LiveProfileImages.swift).
    public var picture: String? = nil
    /// The shown picture is their public one and it is labelled AI generated.
    public var pictureAi = false
    public var meetingPlace: MeetingPlace? = nil
    /// Their home address, when their peer card carries it: they let this account see it
    /// (`peer_cards_sync` → `home_addresses`, docs/specs/people-map.md).
    public var homeAddress: HomeAddress? = nil
    /// Public interests from their public profile (`connections` rows; LiveInterests.swift).
    public var interests: [String] = []
    /// A connection's private interests, from their end-to-end encrypted private profile
    /// (`private_profile_refresh`); nil until read.
    public var privateInterests: [String]? = nil
    public var filterProfile: PeopleFilterProfile? = nil
    public var privateFilterProfile: PeopleFilterProfile? = nil
    /// A connection's "about me" and home city from the same private profile (About me).
    public var privateAbout: String? = nil
    public var privateHomeCity: String? = nil
    /// Where they are now, when they share it with people they've met (LiveLocation.swift).
    public var sharedCity: String? = nil
    /// …and their About me story's private items (AboutStory.swift).
    public var privateStory: [StoryItem]? = nil
    /// Profile verification of the private photo shown (LiveVerification.swift).
    public var verified: VerifiedBadge? = nil
    /// The background this viewer sees: a connection's private one, else their public one; nil
    /// for none (LiveProfileBackgrounds.swift).
    public var background: ProfileBackground? = nil
    /// When you connected (`connections` row `connected_at`, ISO); nil when not connected or unknown.
    public var connectedAt: String? = nil
    /// A guest: joined a group by link without an account (the core's person `anonymous`).
    public var anonymous = false
    /// Rough last seen (`last_seen`; LastSeen.swift): people met in person only, nil while hidden.
    public var lastSeen: LastSeen? = nil
}

public struct LiveMessage: Identifiable, Equatable, Sendable {
    public var id: String
    /// "me" or "acct:<core id>".
    public var authorId: String
    public var sender: String
    public var text: String
    public var createdAt: String
    public var attachment: String?
    /// A group event (joined, left, renamed …): a system line (GroupChats.swift).
    public var system: GroupEvent? = nil
    /// Photos and videos: what the bubble needs at once (no keys; ChatMediaLogic.swift).
    public var media: [ChatMedia]? = nil
    /// A sticker from the app's packs, by id (StickerCatalog.swift).
    public var stickerId: String? = nil
    /// A sticker from the sender's own packs: drawn from the message (Stickers.swift).
    public var ownSticker: MessageSticker? = nil
    /// A call's history line (Calls.swift).
    public var call: CallRecord? = nil
    /// A call's transcript sections (CallTranscribe.swift).
    public var callTranscript: CallTranscriptRecord? = nil
    /// A call's AI summary (CallSummaries.swift).
    public var callSummary: CallSummaryRecord? = nil
    /// An AI summary of another message, shown there (MessageSummaries.swift).
    public var messageSummary: MessageSummaryRecord? = nil

    public var details: ChatMessageDetails? = nil
    /// Only on the sender's device until the server's copy is read back: sending, sent or failed
    /// (docs/specs/chat-sending.md).
    public var upload: MessageUpload? = nil
    /// Disappearing messages: when it vanishes (core history `expires_at`, RFC 3339;
    /// docs/specs/disappearing-messages.md).
    public var expiresAt: String? = nil

    /// Bubble text: the message and, for a file, its name.
    public var displayText: String {
        guard let attachment else { return text }
        return text.isEmpty ? L10n.Misc.fileLine(name: attachment) : L10n.Misc.textWithFile(text: text, name: attachment)
    }
}

public struct LiveChat: Identifiable, Equatable, Sendable {
    public var id: String
    public var personIds: [String]
    public var title: String
    public var messages: [LiveMessage]
    /// Since when the chat waits for this account's reply (server `waiting_since`; nil when the
    /// account wrote last). Reply reminders and the unanswered mark (ReplyReminders.swift).
    public var waitingSince: String? = nil
    /// Group chats: decrypted name, photo (thumb), admins and creator (GroupChats.swift).
    public var group: GroupMeta? = nil
    public var community: ChatCommunity? = nil
    /// Direct chats: this device waits to be added (`chat_live_state`; Conversation.enrolling).
    public var enrolling: Bool? = nil
    /// The chat runs on the hybrid post-quantum suite for every member (core `post_quantum` in
    /// the chat list, from this device's MLS group; EncryptionLabel.swift). False: classical.
    public var postQuantum: Bool = false
    /// The server sequence the shown last message belongs to, and whether that message is still
    /// loading (the row shows a placeholder line, not "Say hello"; docs/specs/chat-list.md).
    public var listSequence: Int? = nil
    /// How far this account has read the chat, on any of its devices (ChatReceipts.swift).
    public var readThrough: Int? = nil
    /// When one of the account's devices last wrote its receipt, as the chat list reports it.
    public var ownReceiptAt: String? = nil
    public var previewPending: Bool? = nil
    /// `messages` is only the last message from this device's chat list cache (not read yet):
    /// reading the chat replaces it, and it never counts as new (unread) messages.
    public var previewOnly: Bool? = nil
    /// Delivered and read receipts (ChatReceipts.swift).
    public var receipts: ChatReceipts? = nil
    /// Direct chats started through a profile link: "received" or "sent" (Conversation.link).
    public var link: String? = nil
    /// Direct chats: the other person is marked as met, so you can call (Conversation.met).
    public var met: Bool? = nil
    /// The chat's mute, kept on the server for all devices and the push sender (`muted_until` in
    /// the list: an ISO time, "always" or null; docs/specs/push-notifications.md). `mutedSynced`:
    /// the server said (an older server sends nothing, and this device's choice stays).
    public var mutedUntil: String? = nil
    public var mutedSynced: Bool = false
    /// Disappearing messages (core `chat_disappearing`; docs/specs/disappearing-messages.md):
    /// the chat's setting in seconds (0: off) and whether this account may change it.
    public var disappearing: Int = 0
    public var disappearingCanChange: Bool? = nil
    /// The server's time of the last message this account can see (`last_activity_at`; the
    /// list's order, docs/specs/chat-list.md "Order").
    public var lastActivityAt: String? = nil

    /// The flag from one chat list row (missing or not `true`: classical, never overclaim).
    public static func postQuantum(from row: JSONValue) -> Bool { row["post_quantum"] == .bool(true) }
}

/// A manual chat reminder from the account's end-to-end encrypted `chat_reminders` record:
/// its time and the random id the server wakes browsers with (docs/specs/chat-reminders.md).
public struct LiveReminder: Equatable, Sendable {
    public var at: String
    public var wake: String
}

/// A scanned connection code: the request is sent (`pending`) or the two are connected.
public struct LiveScanResult: Equatable, Sendable {
    public var personId: String
    public var name: String
    public var pending: Bool
}

public typealias LiveSleep = @Sendable (Duration) async throws -> Void

@MainActor
@Observable
public final class LiveSession {
    /// Poll interval while the app is active (web `POLL_MS`).
    public static let pollInterval: Duration = .seconds(3)
    /// Largest chat attachment (web real.ts: 4 MiB).
    public static let attachmentLimit = 4 * 1024 * 1024
    public static var restoreFailedNotice: String { L10n.Errors.savedSessionUnavailable }

    @ObservationIgnored public let client: CoreClient
    @ObservationIgnored let profileStore: LocalProfileStore
    @ObservationIgnored let sleep: LiveSleep
    @ObservationIgnored let autoPoll: Bool
    @ObservationIgnored let clock: () -> Date

    public private(set) var phase: LivePhase = .starting
    public private(set) var status: CoreStatus? {
        // The own public key draws the own generated avatar (web real.ts `rememberOwnKey`).
        didSet {
            if let key = status?.signingPublicKey { IdentityKeys.shared.remember("me", key) } else { IdentityKeys.shared.forget("me") }
        }
    }
    public private(set) var error = ""
    /// A one-time message for the app to show (a journal that could not be reopened).
    public var notice: String?

    // Local profile (UserDefaults, the web's localStorage keys).
    /// The private name (guests have no username since 30 Nov 2026; web `localProfile.name`).
    public private(set) var name: String
    /// The account username (empty for a guest; a pre-30-Nov-2026 guest's local username).
    public private(set) var username: String
    public private(set) var consent: LocalConsent?
    /// Set while the name and consent sheet is open.
    public private(set) var prompt: ProfilePrompt?

    // Social state (web `social`).
    public internal(set) var incoming: [PendingRequest] = []
    public internal(set) var outgoing: [PendingRequest] = []
    /// Message requests (docs/specs/message-requests.md; LiveMessageRequests.swift): the pending
    /// incoming ones (the "Wants to message you" cards) and the ones you sent. Accounts only.
    public internal(set) var messageIncoming: [MessageRequest] = []
    public internal(set) var messageOutgoing: [MessageRequest] = []
    /// Core id → birthday that connection shared with you (their peer card; only the audience they chose).
    public internal(set) var peerBirthdays: [String: BirthdayDay] = [:]
    /// Core id → username received end-to-end from that person.
    public private(set) var names: [String: String] = [:]
    /// Peer core id → core ids of shared connections, matched on this device from the peer
    /// cards' salted hashes (only matches come back, no lists). nil while the core sends none.
    public private(set) var mutuals: [String: [String]]?
    public internal(set) var people: [LivePerson] = []
    public internal(set) var chats: [LiveChat] = []
    private struct ReactionIntent {
        let id = UUID()
        let message: String
        let emoji: String
        let active: Bool
    }
    private var pendingReactions: [String: [ReactionIntent]] = [:]
    @ObservationIgnored private var reactionWrites: [String: (id: UUID, task: Task<Void, Error>)] = [:]

    /// Overlay pending reactions for display without persisting an unacknowledged reaction.
    public func applyingPendingReactions(to source: Conversation) -> Conversation {
        guard let pending = pendingReactions[source.id] else { return source }
        var chat = source
        for intent in pending {
            guard let index = chat.messages.firstIndex(where: { $0.id == intent.message }),
                  chat.messages[index].details?.deleted != true else { continue }
            var detail = chat.messages[index].details ?? ChatMessageDetails()
            detail.reactions = ChatReaction.applying(intent.emoji, active: intent.active, to: detail.reactions)
            chat.messages[index].details = detail
        }
        return chat
    }

    /// A chat list from the server was applied since this session started (docs/specs/chat-list.md):
    /// until then "no chats" is never shown, only cached rows or skeleton rows.
    public internal(set) var chatsSynced = false
    /// The chats on screen came from this device's encrypted chat list cache (before the first sync).
    public internal(set) var chatsFromCache = false
    /// When the cache was applied and when the first sync finished (timing; nil: not yet).
    public internal(set) var chatsCachedAt: Date?
    public internal(set) var chatsSyncedAt: Date?
    /// Skeleton rows instead of an empty list: the list may still arrive.
    public var chatListLoading: Bool { !chatsSynced && (phase == .starting || online) }
    /// Admins: the open join requests per group chat (names opened on this device; LiveGroupLinks.swift).
    public internal(set) var joinRequests: [String: [GroupJoinRequest]] = [:]
    /// Last seen sequence per chat, to notice new messages.
    public private(set) var sequences: [String: Int] = [:]
    public private(set) var ready = false
    /// Manual reminders by chat id, synced end-to-end encrypted between the account's devices
    /// (accounts only; guests keep theirs on this device).
    public internal(set) var scheduledMessages: [ScheduledItem] = []
    @ObservationIgnored var schedulingRefresh = false
    public internal(set) var reminders: [String: LiveReminder] = [:]
    /// The account's reply reminder delay in minutes (nil: off), once loaded from the server.
    public private(set) var replyDelay: Int?? = nil
    @ObservationIgnored var lastReminderPull: Date = .distantPast
    public var banners = BannerQueue()
    /// The chat on screen: its messages do not raise banners.
    public var openChatId: String? {
        didSet {
            if oldValue != openChatId {
                openingReadThrough = nil
                if let oldValue, extraHistory.removeValue(forKey: oldValue) != nil,
                   let index = chats.firstIndex(where: { $0.id == oldValue }) {
                    chats[index].messages = Array(chats[index].messages.suffix(40))
                    onChange?()
                }
            }
        }
    }
    public internal(set) var openingReadThrough: Int?
    /// Supplied by the platform network path monitor. Journal queries work without a path.
    @ObservationIgnored public var networkAvailable: () -> Bool = { true }
    public private(set) var isAppActive = true
    /// Rough last seen (docs/specs/last-seen.md; LastSeen.swift): this account's switch, mutual,
    /// on by default, and when the app last reported use (at most every 5 minutes).
    public internal(set) var lastSeenEnabled = true
    @ObservationIgnored var lastSeenTick = Date.distantPast

    /// The account's feed (web real.ts `refreshFeed`): posts this device could decrypt, newest
    /// first; nil until loaded and for guests (they see the sample posts). See LivePosts.swift.
    public internal(set) var posts: [Post]?
    /// `feed_page` cursor for older posts (nil: no more).
    public internal(set) var feedCursor: Int?
    @ObservationIgnored var feedRevision = 0
    /// The category each reported post or comment was reported with (to hide it later with the
    /// same, stored answer; LiveModeration.swift).
    /// Media descriptors per post id (`{index, mime, size, preview, feed, poster}`; the keys stay in the core).
    public internal(set) var postMediaItems: [String: [LivePostMedia]] = [:]
    /// Upcoming events this account may see (LiveItems.swift); nil until loaded and for guests.
    public internal(set) var events: [EventItem]?
    /// Community listings this account joined (the private, synced list).
    public internal(set) var joinedListings: Set<String> = []
    /// Events this account is interested in (private; EventMarks.swift) and what the people it
    /// met are going to or interested in, by person id (their sealed cards).
    public internal(set) var interestedEvents: Set<String> = []
    public internal(set) var peerEventMarks: [String: [EventMarks.Mark]] = [:]
    /// Imported sessions the app loaded (not in `events`): marked like community listings, never signed up for.
    public var knownListingIds: Set<String> = []
    /// Running space check-ins received in sealed peer cards, by person id (LiveCheckins.swift);
    /// the app shows only the ones at spaces it saved (`Checkins.visible`).
    public internal(set) var peerSpaceCheckins: [String: Checkins.PeerSpaceCheckin] = [:]
    /// Projects per person id ("me" for one's own), loaded with the profile Projects tab.
    public internal(set) var projects: [String: [Project]] = [:]
    /// Composer attachments uploading in the background while the post is written (LivePosts.swift).
    @ObservationIgnored public let uploads: PostUploadQueue
    /// The account's drafts: end-to-end encrypted and synced between its devices (PostDrafts.swift).
    @ObservationIgnored public let drafts: SyncedPostDrafts

    /// Own profile images on this device (accounts only; LiveProfileImages.swift).
    public internal(set) var ownProfileImages: [ProfileImageKind: OwnProfileImage] = [:]
    /// The own profile verification (accounts only; LiveVerification.swift); nil until loaded.
    public internal(set) var verification: VerificationStatus?
    /// Set by the app: compares a replaced private picture with the verified one on this device
    /// (YuNet + SFace through the core); "same", "different" or "unsure". Nil: no comparison, so
    /// a verified person's badge is removed when they change the picture.
    @ObservationIgnored public var comparePictures: (@Sendable (Data, Data) async -> String)?
    @ObservationIgnored public var privatePhotoEvidence: ((PreparedProfilePicture) async throws -> JSONValue?)?
    /// Set by the app: the on-device nudity check of a private background, then its App Attest
    /// proof (nil where App Attest isn't available). Nil: private backgrounds can't be saved.
    @ObservationIgnored public var privateBackgroundEvidence: ((PreparedBackground) async throws -> JSONValue?)?
    /// Set by the app: the on-device nudity check of a group photo, then its App Attest proof (nil
    /// where App Attest isn't available). Nil: group photos can't be saved.
    @ObservationIgnored public var groupPhotoEvidence: ((PreparedProfilePhoto) async throws -> JSONValue?)?
    /// Called after a private picture upload with what happened to the badge.
    @ObservationIgnored public var onPictureReplaced: ((PictureVerification) -> Void)?
    /// After a new signup: the required private photo, then the optional public photo (nil: none open).
    public var signupPhotoStep: ProfileImageKind?
    /// After the photo steps of a new signup: the optional backgrounds step (step 3 of 4).
    public var signupBackgroundStep = false
    /// After the backgrounds step of a new signup: the optional interests step (step 4 of 4).
    public var signupInterestsStep = false
    public var signupPeopleStep = false
    /// Own profile backgrounds on this device (accounts only; LiveProfileBackgrounds.swift).
    public internal(set) var ownBackgrounds: [ProfileImageKind: ProfileBackground] = [:]
    /// The own private picture exists but is still on its way to this device (replaced on another
    /// own device): the own avatar shows as loading, never the public picture.
    public internal(set) var ownPrivateImagePending = false
    /// What the own pictures are and the pending retries (LiveProfileImages.swift "Own devices").
    @ObservationIgnored var ownMediaSync = OwnMediaSync()

    /// Your interests (LiveInterests.swift): public ones from the account, private ones from
    /// your end-to-end encrypted private profile.
    public internal(set) var ownInterests: [String] = []
    public internal(set) var ownPrivateInterests: [String] = []
    /// Your private name (`shared.name` of the `profile` op), read on sign-in and kept current
    /// when you change it; nil when none (the own profile shows it large, @username below;
    /// web real.ts `demo.me.privateName`).
    public internal(set) var ownPrivateName: String?
    /// Your home address and who sees it (its own encrypted record; `home_address`). Accounts only.
    public internal(set) var ownHomeAddress: HomeAddress?
    public internal(set) var ownHomeVisibility: HomeVisibility = .closeFriends
    /// Your "about me" and home city for people you've met (`shared.note` / `shared.home_city`;
    /// web real.ts `demo.me.privateAbout` / `privateHomeCity`); nil when none.
    public internal(set) var ownPrivateFilterProfile: PeopleFilterProfile?
    public internal(set) var ownPrivateAbout: String?
    public internal(set) var ownPrivateHomeCity: String?
    /// Check ids of custom tags that passed the public check in this session, by folded text.
    @ObservationIgnored var publicTagChecks: [String: String] = [:]
    /// When each connection's private interests were last read (core id → time).
    @ObservationIgnored var peerInterestsAt: [String: Date] = [:]
    /// Decoded-by-path thumbs of own and people's pictures.
    @ObservationIgnored public let profileImageStore: ProfileImageStore
    @ObservationIgnored let ownPhotoVault: (any ChatListVault)?
    @ObservationIgnored var ownPhotoWrite: Task<Void, Never>?
    @ObservationIgnored private let launchClock = ContinuousClock.now
    /// People's shown pictures by core id.
    @ObservationIgnored var peerImages: [String: PeerProfileImage] = [:]
    /// Medium and large profile picture sizes by "<person>|<small path>|<size>" (`profileImagePath`).
    @ObservationIgnored var sizedProfileImages: [String: String] = [:]
    @ObservationIgnored var sizedProfileImageLoads: [String: Task<String?, Never>] = [:]
    /// Public names from message requests by core account id: a stranger's chat keeps it.
    @ObservationIgnored var requestNames: [String: String] = [:]
    @ObservationIgnored var peerImageRefresh: Task<Void, Never>?
    @ObservationIgnored var peerImageAgain = false
    /// People's shown backgrounds by core id (LiveProfileBackgrounds.swift).
    @ObservationIgnored var peerBackgrounds: [String: PeerBackground] = [:]
    @ObservationIgnored var publicProfileBackgrounds: [String: PeerBackground] = [:]
    @ObservationIgnored var peerBackgroundRefresh: Task<Void, Never>?
    @ObservationIgnored var peerBackgroundAgain = false
    /// Bumped on sign out, so a late own-image load is dropped.
    @ObservationIgnored var imageGeneration = 0

    /// The rotating connection QR text (token + `#u=<username>`), nil until the first code.
    public private(set) var connectionQRText: String?
    /// The event or space the QR may name (`MetDefault.hintForOwnCode`, encoded): read each time a
    /// code is made, so it follows check-ins. Set by the app; nil: the code names nothing.
    @ObservationIgnored public var connectionMetHint: (@MainActor () -> String?)?
    public private(set) var connectionCodeError: String?

    /// A banner was added to the queue.
    @ObservationIgnored public var onBanner: (@MainActor (InAppBanner) -> Void)?
    /// People, chats or messages changed (the app mirrors them into its `DemoState`).
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?
    /// Whether the app muted a chat (a local chat list choice): muted chats get no banner.
    @ObservationIgnored public var isChatMuted: (@MainActor (String) -> Bool)?

    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Error>] = []
    @ObservationIgnored private var startup: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var polling = false
    @ObservationIgnored var loadedChats: Set<String> = []
    /// Chats whose history this launch already showed from the encrypted journal (offline.md).
    @ObservationIgnored private var extraHistory: [String: [String: LiveMessage]] = [:]
    @ObservationIgnored var locallyReadChats: Set<String> = []
    /// When each chat's history last came from the server (the offline banner's "as of").
    public internal(set) var chatReadAt: [String: Date] = [:]
    @ObservationIgnored var chatMaintenance: [String: Date] = [:]
    /// Texts sent while this device was still being added to the chat: sent by themselves once
    /// it was added (LiveEnrolment.swift).
    @ObservationIgnored var queuedSends: [String: [QueuedSend]] = [:]
    /// Texts and stickers on their way, in the order sent (LiveSending.swift).
    @ObservationIgnored var pendingSends: [PendingSend] = []
    @ObservationIgnored var sendTasks: [String: Task<Void, Error>] = [:]
    @ObservationIgnored var lastEnrolPass: Date = .distantPast
    @ObservationIgnored var enrolRunning = false
    /// The last join-request pass per group chat (LiveGroupLinks.swift `handleJoinRequests`).
    @ObservationIgnored var lastJoinPass: [String: Date] = [:]
    /// Group photos (decrypted thumbs) by chat, with the record version they belong to.
    @ObservationIgnored var groupPhotos: [String: (version: Int, data: Data)] = [:]
    /// Groups this device just left: no "you're no longer in" notice for them.
    @ObservationIgnored private var leavingGroups: Set<String> = []
    /// Chats deleted here a moment ago (id → when): a chat list fetched before the server took
    /// the deletion must not bring them back (web real.ts `deleting`).
    @ObservationIgnored private var deleting: [String: Date] = [:]
    /// Background uploads of chat photos and videos, one queue per chat (chat-scoped media).
    @ObservationIgnored private var chatUploads: [String: PostUploadQueue] = [:]
    /// This installation just signed in to an existing account (log in, passkey, device pairing),
    /// not reopened: the app starts the transfer from the account's other devices once
    /// (docs/specs/media-sync.md §3) and clears the flag.
    public var newDeviceSignIn = false

    /// `postFiles`: where the composer keeps prepared attachments (the app passes its post draft
    /// folder; tests a temporary one).
    public init(client: CoreClient, profileStore: LocalProfileStore, autoPoll: Bool = true,
                sleep: @escaping LiveSleep = { try await Task.sleep(for: $0) },
                clock: @escaping () -> Date = Date.init,
                postFiles: PostDraftFiles = PostDraftStore.temporary().files,
                profileImageStore: ProfileImageStore = .shared, ownPhotoVault: (any ChatListVault)? = nil) {
        self.client = client
        self.profileImageStore = profileImageStore
        self.ownPhotoVault = ownPhotoVault
        self.profileStore = profileStore
        self.autoPoll = autoPoll
        self.sleep = sleep
        self.clock = clock
        name = profileStore.name
        username = profileStore.username
        consent = profileStore.consent
        uploads = PostUploadQueue(files: postFiles, core: { [client] op, args, bytes in
            try await client.call(op, args, bytes: bytes)
        })
        drafts = SyncedPostDrafts(call: { [client] op, args in try await client.call(op, args) },
                                  part: { [client] handle, part in try await client.draftMedia(handle: handle, part: part) },
                                  uploads: uploads)
        uploads.canUpload = { [weak self] in self?.phase == .signedIn }
    }

    // MARK: Derived

    public var hasProfile: Bool { !name.isEmpty && consent?.isCurrent == true }
    public var isSignedIn: Bool { phase == .signedIn }
    /// Files are for accounts only (the server refuses guest uploads as well).
    public var canAttachFiles: Bool { phase == .signedIn }
    /// Online: requests, connections and chats can be read.
    var online: Bool { phase == .signedIn || status?.guestOnline == true }
    /// The People tab badge.
    public var badgeCount: Int { incoming.count }

    public func person(_ id: String) -> LivePerson? { people.first { $0.id == id } }
    public func chat(_ id: String) -> LiveChat? { chats.first { $0.id == id } }
    public var connections: [LivePerson] { people.filter(\.connected) }

    /// Display name: the E2E username, else the given fallback, else a short neutral label.
    public func displayName(_ coreId: String, fallback: String? = nil) -> String {
        if let name = names[coreId], !name.isEmpty { return name }
        if let fallback, !fallback.isEmpty { return fallback }
        let short = String(coreId.prefix(4))
        return L10n.Misc.someoneId(id: short)
    }

    func personId(_ coreId: String) -> String {
        coreId == status?.accountId ? "me" : "acct:" + coreId
    }

    // MARK: Startup

    /// Reopens this device if it has a journal, else reads the signed-out status.
    public func start() async {
        if startup == nil { startup = Task { await initialize() } }
        await startup?.value
    }

    private func initialize() async {
        do {
            // Configure the unopened handle before any restored credentials can be used
            // by other launch tasks. This operation is local and cannot flush relay acks.
            if let devicePlatform { await client.setInitialDevicePlatform(devicePlatform) }
            let opening = ContinuousClock.now
            var restored: JSONValue?
            do {
                restored = try await client.restoreIfPossible()
            } catch {
                notice = Self.restoreFailedNotice
            }
            recordStartup(.journal, started: opening)
            let json: JSONValue
            if let restored { json = restored } else { json = try await call("status") }
            let current = CoreStatus(json)
            if current.signedIn {
                let photoOpening = ContinuousClock.now
                let restoredPhoto: Bool
                if !current.anonymous, let account = current.accountId {
                    restoredPhoto = await restoreOwnPhotos(account: account)
                } else {
                    restoredPhoto = false
                }
                adopt(current)
                onChange?()
                if restoredPhoto { recordStartup(.cachedProfilePhoto, started: photoOpening) }
                if current.anonymous {
                    // Migration of a username-only guest, and the name read back from the core.
                    background {
                        try? await self.syncProfileName()
                        try? await self.refreshConnections(); _ = try? await self.refreshChats()
                    }
                }
            } else {
                phase = .signedOut
            }
        } catch {
            phase = .failed
            self.error = String(describing: error)
        }
    }

    func recordStartup(_ stage: StartupStage, started: ContinuousClock.Instant) {
        let now = ContinuousClock.now
        let elapsed = started.duration(to: now)
        let sinceLaunch = launchClock.duration(to: now)
        onDiagnosticEvent?(.startup, [stage.rawValue, Self.startupMilliseconds(elapsed), Self.startupMilliseconds(sinceLaunch)])
    }

    private static func startupMilliseconds(_ duration: Duration) -> UInt64 {
        let parts = duration.components
        return UInt64(max(0, parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000))
    }

    /// Signup/login/guest start finished: the core returned the new status.
    public func adopt(_ next: CoreStatus) {
        guard next.signedIn else { return }
        status = next
        // First and local (no network): the QR is ready before Share is opened.
        background { await self.prepareQRMaterial() }
        if next.anonymous {
            phase = .guest
            if next.guestOnline {
                background { _ = try? await self.refreshChats() }
                startPolling()
            }
            // A guest's interests are private only (in the private profile on this device).
            background { await self.refreshOwnInterests() }
        } else {
            phase = .signedIn
            if let name = next.accountUsername { setUsername(name) }
            // First in the core's queue: the chat list (one request), before profile and feed.
            background { _ = try? await self.refreshChats() }
            startPolling()
            background {
                await self.refreshOwnProfileImages()
                await self.refreshOwnInterests()
                await self.refreshOwnBackgrounds()
                try? await self.refreshConnections()
                try? await self.refreshFeed()
            }
        }
    }

    /// The work signing in starts in the background (chat list, own images, connections, feed).
    @ObservationIgnored private var backgroundWork: [Task<Void, Never>] = []

    func background(_ work: @escaping @MainActor () async -> Void) {
        backgroundWork.removeAll { $0.isCancelled }
        backgroundWork.append(Task { await work() })
    }

    /// Waits until the work signing in started in the background has finished (tests, and anything
    /// that must not race with it, such as wiping the device).
    public func finishBackgroundWork() async {
        repeat {
            while let task = backgroundWork.first {
                await task.value
                backgroundWork.removeAll { $0 == task }
            }
            if let task = peerImageRefresh { await task.value }
            if let task = peerBackgroundRefresh { await task.value }
            await Task.yield()
        } while !backgroundWork.isEmpty
    }

    /// This identity was deleted on another device: the app wipes this device (web real.ts
    /// `deletedElsewhere`).
    @ObservationIgnored public var onAccountDeleted: (@MainActor () -> Void)?
    /// This device was signed out from another device (Settings → Security): the app wipes it
    /// like after a deletion, with its own notice. Unset: `onAccountDeleted` handles it.
    @ObservationIgnored public var onDeviceSignedOut: (@MainActor () -> Void)?
    /// How this device appears in the account's device list; sent to the core once per start.
    @ObservationIgnored public var devicePlatform: DevicePlatform?

    /// Signed in to an existing account on this device (`HistoryLogic.newDeviceOps`): the chat
    /// list offers "Bring your chat history" (docs/specs/chat-history.md "New device").
    @ObservationIgnored public var onHistorySetupDue: (@MainActor () -> Void)?
    @ObservationIgnored public var onDiagnosticEvent: (@MainActor (DiagnosticEvent, [UInt64]) -> Void)?

    @discardableResult
    func call(_ op: String, _ args: JSONValue = [:], bytes: Data? = nil) async throws -> JSONValue {
        do {
            let result = try await client.call(op, args, bytes: bytes)
            if HistoryLogic.newDeviceOps.contains(op), result["signed_in"].bool == true { onHistorySetupDue?() }
            return result
        } catch {
            if !Task.isCancelled {
                let stage: UInt64
                switch op {
                case "contacts_sync": stage = 1
                case "chat_sync", "chats", "chat_history", "relay_pull": stage = 2
                case "profile", "profile_shared_sync": stage = 3
                default: stage = 0
                }
                if stage != 0 { onDiagnosticEvent?(.sync, [stage]) }
                else { onDiagnosticEvent?(.console, [2]) }
            }
            if op != "delete_account", CoreError.wipesDevice(error) {
                forgetIdentity()
                if CoreError.deviceSignedOut(error), let onDeviceSignedOut {
                    onDeviceSignedOut()
                } else {
                    onAccountDeleted?()
                }
            }
            throw error
        }
    }

    /// After a deletion: nothing of the identity stays in memory; the local profile is gone too.
    func forgetIdentity() {
        qrMaterial = nil
        banners.clear()
        lastPeerImagePoll = .distantPast
        stopPolling()
        loadedChats = []
        locallyReadChats = []
        extraHistory = [:]
        chatReadAt = [:]
        chatMaintenance = [:]
        queuedSends = [:]
        pendingSends = []
        for task in sendTasks.values { task.cancel() }
        sendTasks = [:]
        for write in reactionWrites.values { write.task.cancel() }
        reactionWrites = [:]
        pendingReactions = [:]
        lastEnrolPass = .distantPast
        lastJoinPass = [:]
        joinRequests = [:]
        people = []
        chats = []
        chatsSynced = false
        chatsFromCache = false
        reminders = [:]
        scheduledMessages = []
        replyDelay = nil
        lastReminderPull = .distantPast
        feedRevision += 1
        posts = nil
        feedCursor = nil
        postMediaItems = [:]
        connectionQRText = nil
        incoming = []
        outgoing = []
        messageIncoming = []
        messageOutgoing = []
        names = [:]
        displayedConnectionRevision = nil
        mutuals = nil
        forgetInterests()
        forgetProfileImages()
        status = nil
        phase = .signedOut
        profileStore.forget()
        name = ""
        username = ""
        consent = nil
        onChange?()
    }

    // MARK: Local profile gate

    /// Resolves once a name exists and the current documents are accepted. Opens the sheet
    /// when needed; throws `profile_required` if it is dismissed.
    public func requireLocalProfile(_ reason: ProfileReason) async throws {
        if hasProfile { return }
        if prompt == nil { prompt = ProfilePrompt(reason: reason, renewal: !name.isEmpty && consent != nil) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            waiting.append(continuation)
        }
    }

    /// "Continue" in the sheet: stores the name and the acceptance (date + versions).
    public func acceptProfile(name: String, now: Date? = nil) {
        consent = profileStore.accept(name: name, now: now ?? clock())
        self.name = profileStore.name
        prompt = nil
        let done = waiting
        waiting = []
        for continuation in done { continuation.resume() }
    }

    public func dismissPrompt() {
        prompt = nil
        let done = waiting
        waiting = []
        for continuation in done { continuation.resume(throwing: CoreError.profileRequired) }
    }

    private func setUsername(_ name: String) {
        profileStore.setUsername(name)
        username = name
    }

    private func setLocalName(_ value: String) {
        profileStore.setName(value)
        name = profileStore.name
    }

    /// The guest's device identity exists only after the name and consent sheet: create it now
    /// with the name as its private name (end-to-end encrypted; no username), or give an identity
    /// from before the sheet existed its name.
    public func ensureGuestIdentity(_ reason: ProfileReason) async throws {
        await start()
        if phase == .signedIn { return }
        try await requireLocalProfile(reason)
        if phase == .signedOut {
            adopt(CoreStatus(try await call("guest_start", ["name": .string(name)])))
            ownPrivateName = name
        } else {
            try await syncProfileName()
        }
    }

    /// Keep the guest's private name (sent end-to-end to connections) and the local copy in step
    /// (web real.ts `syncProfileName`). The core's private profile wins once it has a name.
    /// Migration (30 Nov 2026): a guest from before private names has only a username (here or
    /// in the core); it becomes the private name until they edit it.
    public func syncProfileName() async throws {
        guard phase == .guest else { return }
        let current = try await call("profile")
        let saved = (current["shared"]["name"].text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isEmpty {
            setLocalName(saved)
            ownPrivateName = saved
            return
        }
        let legacy = name.isEmpty ? (current["username"].text ?? "") : name
        guard !legacy.isEmpty else { return }
        setLocalName(legacy)
        try await call("profile_private_name_set", ["name": .string(legacy)])
        ownPrivateName = legacy
        onChange?()
    }

    /// Registers the guest device with the server (needed for codes, requests and chats).
    public func connectDevice(_ reason: ProfileReason = .connect) async throws {
        try await ensureGuestIdentity(reason)
        if phase == .signedIn { return }
        guard phase == .guest else { throw CoreError("device_storage_unavailable") }
        if status?.guestOnline != true {
            adopt(CoreStatus(try await call("guest_connect")))
            // Told once, when the device identity is created on our server (data-inventory F7).
            notice = Self.guestExpiryNotice
            onChange?()
        }
    }
    /// Web real.ts `GUEST_EXPIRY_NOTICE`.
    public static var guestExpiryNotice: String { L10n.Onboarding.guestExpiryNotice }

    /// "Edit profile" of a guest: a new private name, sent end-to-end to connections.
    public func rename(_ name: String) async throws {
        try await setPrivateName(name)
    }

    private var lastPeerImagePoll = Date.distantPast
    var peerPrivateImageVersions: [String: String] = [:]
    private var displayedConnectionRevision: Int?
    public var onContactsChanged: (() -> Void)?
    public var onPeerProfileImage: ((String, String?) -> Void)?

    // MARK: Poll loop

    public func startPolling() {
        guard autoPoll else { return }
        pollTask?.cancel()
        let interval = Self.pollInterval
        let sleep = self.sleep
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.isAppActive { await self.poll() }
                do { try await sleep(interval) } catch { return }
            }
        }
    }

    public func stopPolling(reset: Bool = true) {
        pollTask?.cancel()
        pollTask = nil
        guard reset else { return }
        incoming = []
        outgoing = []
        messageIncoming = []
        messageOutgoing = []
        names = [:]
        displayedConnectionRevision = nil
        mutuals = nil
        sequences = [:]
        ready = false
    }

    /// The app became active or went to the background: poll right away when it comes back.
    public func setAppActive(_ active: Bool) {
        let resumed = active && !isAppActive
        isAppActive = active
        if resumed { refreshOwnMediaIfDue(after: PrivateMediaLoading.foregroundRecheck) }
        if resumed, pollTask != nil { Task { await self.poll() } }
    }

    /// One poll (web `pollSocial`): names, requests (+ banners), chat activity (+ banners).
    public func poll() async {
        guard online, networkAvailable(), !polling else { return }
        polling = true
        defer { polling = false }
        do {
            // Until the list arrived once, it goes first (the Chats tab waits for nothing else).
            if !chatsSynced { _ = try? await refreshChats() }
            try? await syncNames()
            if clock().timeIntervalSince(lastPeerImagePoll) >= Self.peerImageRefetch, !connections.isEmpty {
                lastPeerImagePoll = clock()
                refreshPeerImagesLater()
            }
            // Another own device may have replaced the own private picture or background.
            refreshOwnMediaIfDue()
            // The first poll learns the connections (later: after name changes and accepted requests).
            if !ready { try? await refreshConnections() }
            // Rough last seen: the app is in use (at most every 5 minutes; LastSeen.swift).
            if isSignedIn { await lastSeenActivity() }
            // One failed request fetch keeps the last lists and must not skip the chat refresh below.
            let (nextIncoming, nextOutgoing) = (try? await fetchRequests()) ?? (incoming, outgoing)
            if let rows = try? await call("connection_acceptance_notices").array, !rows.isEmpty {
                try? await refreshConnections()
                for row in rows {
                    guard let request = requestView(row) else { continue }
                    var banner = row["direction"].string == "incoming"
                        ? InAppBanner(id: "accepted-\(request.id)", kind: .accepted, title: L10n.Requests.bannerConnected(name: request.name),
                                      body: L10n.Notifications.bannerAcceptedBody, avatar: request.avatar,
                                      target: .person(request.personId), personId: request.personId)
                        : .accepted(id: request.id, name: request.name, personId: request.personId, avatar: request.avatar)
                    banner.acceptanceReceipt = request.id
                    push(banner)
                }
            }
            if isSignedIn {
                let contacts = try? await call("contacts_sync")
                let invitationsChanged = (try? await call("contact_invites_sync")) == .bool(true)
                if (contacts?["pulled"].int ?? 0) > 0 || (contacts?["pushed"].int ?? 0) > 0 || invitationsChanged {
                    onContactsChanged?()
                }
            }
            if ready {
                let known = Set(incoming.map(\.id))
                for request in nextIncoming where !known.contains(request.id) {
                    push(.request(request))
                }
            }
            incoming = nextIncoming
            outgoing = nextOutgoing
            // Message requests (accounts only) arrive quietly (owner, 6 Dec 2026): no banner and no
            // push; they wait at the top of People until accepted or ignored (web social.ts).
            if isSignedIn, let list = try? await messageRequests() {
                messageIncoming = list.pendingIncoming
                messageOutgoing = list.outgoing
            }
            if let active = try? await refreshChats() {
                for (id, sequence) in active {
                    let before = sequences[id]
                    // A chat first seen after the initial poll is new: its first message is news too.
                    if !ready || (before.map { sequence <= $0 } ?? false) { sequences[id] = sequence; continue }
                    // A failed read is not done: the old sequence stays, so the next tick retries.
                    // The chat on screen shows the new message instead of a banner.
                    if id == openChatId || isChatMuted?(id) == true {
                        do { try await readChat(id) } catch { continue }
                        sequences[id] = sequence
                        continue
                    }
                    let latest: (sender: String, text: String, own: Bool, personId: String?, sequence: Int?)?
                    do { latest = try await latestMessage(id) } catch { continue }
                    sequences[id] = sequence
                    if let latest, !latest.own,
                       before.map({ (latest.sequence ?? Int.max) > $0 }) ?? true {
                        push(.message(id: "\(id)-\(sequence)", sender: latest.sender, text: latest.text, conversationId: id,
                                      avatar: latest.personId.flatMap { person($0)?.picture } ?? "", personId: latest.personId,
                                      groupPhoto: chat(id)?.group?.photo))
                    }
                }
            }
            // Reminders set, moved or done on the account's other devices (about every 20 s).
            if phase == .signedIn, clock().timeIntervalSince(lastReminderPull) >= 20 {
                lastReminderPull = clock()
                _ = try? await refreshScheduledMessages()
                try? await refreshReminders()
                if replyDelay == nil { try? await loadReplyDelay() }
            }
            ready = true
        } catch {
            // Offline or signed out: try again on the next tick.
        }
    }

    private func push(_ banner: InAppBanner) {
        if banners.push(banner) { onBanner?(banner) }
    }

    /// A banner the app raises itself (a hidden-post notice), shown once like the poll's.
    public func showBanner(_ banner: InAppBanner) { push(banner) }

    public func claimAcceptanceNotice(_ id: String) async throws -> Bool {
        try await call("connection_acceptance_notice_claim", ["id": .string(id)]).bool == true
    }

    public func dismissBanner(_ id: String) { banners.dismiss(id) }

    // MARK: Names and connections

    /// End-to-end usernames (peer cards); a changed name renames people and chat titles.
    /// The `connections_sync` wake (someone redeemed this account's QR, or a new contact's first
    /// card arrived; privacy PA-4): send this device's card to new connections and fetch the
    /// cards waiting here first (a request or two each), then the ordinary poll.
    public func syncAfterScan() async {
        _ = try? await call("peer_cards_publish_new")
        _ = try? await call("peer_cards_receive")
        await poll()
    }

    func syncNames() async throws {
        let result = try await call("peer_cards_sync")
        // A contact entry linked to a connection took the newer "where we met" from them.
        if result["contacts_changed"] == .bool(true) { onContactsChanged?() }
        if let revisions = result["private_image_versions"].object?.compactMapValues(\.text),
           revisions != peerPrivateImageVersions {
            peerPrivateImageVersions = revisions
            lastPeerImagePoll = clock()
            refreshPeerImagesLater()
        }
        applyMutuals(result["mutuals"].object)
        if let shared = result["birthdays"].object {
            let next = shared.compactMapValues { BirthdayDay($0) }
            if next != peerBirthdays { peerBirthdays = next; onChange?() }
        }
        if let marks = result["event_marks"].object {
            var next: [String: [EventMarks.Mark]] = [:]
            for person in people {
                if let raw = marks[person.coreId] { next[person.id] = EventMarks.parse(raw) }
            }
            if next != peerEventMarks { peerEventMarks = next; onChange?() }
        }
        applySpaceCheckins(result["space_checkins"].object)
        if let places = result["meeting_places"].object {
            var changed = false
            for index in people.indices {
                guard let raw = places[people[index].coreId],
                      let place = LiveContactMap.meetingPlace(raw),
                      people[index].meetingPlace != place else { continue }
                people[index].meetingPlace = place
                changed = true
            }
            if changed { onChange?() }
        }
        // Home addresses: a card carries one only when its owner lets this account see it.
        if let homes = result["home_addresses"].object {
            var changed = false
            for index in people.indices {
                let home = homes[people[index].coreId].flatMap(LiveContactMap.homeAddress)
                guard people[index].homeAddress != home else { continue }
                people[index].homeAddress = home
                changed = true
            }
            if changed { onChange?() }
        }
        var next: [String: String] = [:]
        for (id, value) in result["names"].object ?? [:] { if let name = value.text { next[id] = name } }
        // Connections are shown by their private name (connections only), else the username.
        for (id, value) in result["private_names"].object ?? [:] { if let name = value.text, !name.isEmpty { next[id] = name } }
        let revision = result["connection_revision"].int
        let namesChanged = next != names
        guard namesChanged || revision != displayedConnectionRevision else { return }
        if namesChanged {
            names = next
            applyNames()
        }
        try await refreshConnections()
        displayedConnectionRevision = revision
    }

    /// Web real.ts `applyMutuals`: each person's mutual ids as app ids ("acct:<core id>").
    /// Optional in the result: an older core sends none and nothing changes.
    func applyMutuals(_ raw: [String: JSONValue]?) {
        guard let raw else { return }
        var next: [String: [String]] = [:]
        for (peer, value) in raw { next[peer] = (value.array ?? []).compactMap(\.text) }
        mutuals = next
        var changed = false
        for index in people.indices {
            let ids = (next[people[index].coreId] ?? []).map(personId)
            if people[index].mutualIds != ids { people[index].mutualIds = ids; changed = true }
        }
        if changed { onChange?() }
    }

    private func applyNames() {
        for index in people.indices {
            let person = people[index]
            people[index].name = displayName(person.coreId, fallback: person.cardName ?? person.username)
        }
        // Groups keep their own (encrypted) name.
        for index in chats.indices where chats[index].group == nil { chats[index].title = title(for: chats[index].personIds) }
        onChange?()
    }

    private func title(for personIds: [String]) -> String {
        personIds.map { person($0)?.name ?? displayName(String($0.dropFirst(5))) }.joined(separator: ", ")
    }

    /// Adds or updates a person from a core `{id, username, card_name, private_name}`; returns
    /// the app id. A connection's private name wins (web real.ts `peerName`).
    @discardableResult
    func remember(_ json: JSONValue) -> String {
        guard let coreId = json["id"].text else { return "" }
        let id = personId(coreId)
        guard id != "me" else { return id }
        // Every server person view carries the public signing key: their generated avatar.
        IdentityKeys.shared.remember(id, json["signing_public_key"].text)
        let username = json["username"].string ?? ""
        let cardName = json["card_name"].text
        let privateName = json["private_name"].text
        let known = PrivateName.display(privateName: privateName, cardName: nil, username: nil)
            ?? (names[coreId].flatMap { $0.isEmpty ? nil : $0 })
            ?? cardName ?? requestNames[coreId] ?? (username.isEmpty ? json["group_name"].text : username)
        // A view that names nobody (a group member without a username) never replaces a name already shown.
        let name = known.map { displayName(coreId, fallback: $0) }
            ?? people.first(where: { $0.id == id })?.name
            ?? displayName(coreId)
        // Public interests, when this result carries the public profile (connections, people).
        let interests = json["interests"].isNull ? nil : Interests.fromWire(json["interests"])
        // Guests (joined a group by link without an account): the server's person `anonymous`.
        let anonymous = json["anonymous"].bool
        if let index = people.firstIndex(where: { $0.id == id }) {
            if !username.isEmpty { people[index].username = username }
            if cardName != nil { people[index].cardName = cardName }
            if let interests, people[index].interests != interests { people[index].interests = interests }
            if let anonymous { people[index].anonymous = anonymous }
            if people[index].name != name {
                people[index].name = name
                for chat in chats.indices where chats[chat].personIds.contains(id) {
                    chats[chat].title = title(for: chats[chat].personIds)
                }
            }
        } else {
            people.append(LivePerson(id: id, coreId: coreId, username: username, cardName: cardName,
                                     name: name, connected: false, closeFriend: false,
                                     mutualIds: mutuals.map { ($0[coreId] ?? []).map(personId) },
                                     picture: peerImages[coreId]?.path, pictureAi: peerImages[coreId]?.ai ?? false,
                                     interests: interests ?? [], anonymous: anonymous ?? false))
        }
        return id
    }

    public func refreshConnections() async throws {
        guard online else { return }
        let rows = try await call("connections").array ?? []
        var connected: [String: Bool] = [:]
        var connectedAt: [String: String] = [:]
        var interests: [String: [String]] = [:]
        for row in rows {
            let id = remember(row["peer"])
            connected[id] = row["close"].bool ?? false
            if let index = people.firstIndex(where: { $0.id == id }) {
                let profile = row["peer"]["filter_profile"]
                people[index].filterProfile = profile.isNull ? nil : PeopleFilterProfile(wire: profile)
            }
            connectedAt[id] = row["connected_at"].string
            // A connection without public interests has none (the field is left out then).
            interests[id] = Interests.fromWire(row["peer"]["interests"])
        }
        for index in people.indices {
            people[index].connected = connected[people[index].id] != nil
            people[index].closeFriend = connected[people[index].id] ?? false
            if people[index].connectedAt != connectedAt[people[index].id] { people[index].connectedAt = connectedAt[people[index].id] }
            if let keys = interests[people[index].id], people[index].interests != keys { people[index].interests = keys }
        }
        for index in chats.indices where chats[index].group == nil {
            if let peer = chats[index].personIds.first {
                chats[index].met = connected[peer] != nil
            }
        }
        onChange?()
        refreshPeerImagesLater()
        refreshPeerBackgroundsLater()
        background { await self.refreshPeerInterests() }
    }

    // MARK: Requests

    func fetchRequests() async throws -> ([PendingRequest], [PendingRequest]) {
        let rows = try await call("connection_requests").array ?? []
        var incoming: [PendingRequest] = []
        var outgoing: [PendingRequest] = []
        for row in rows {
            guard let request = requestView(row) else { continue }
            if (row["direction"].string ?? "incoming") == "outgoing" { outgoing.append(request) } else { incoming.append(request) }
        }
        return (incoming, outgoing)
    }

    /// A request row for People and Settings (web real.ts `requestView`): the private name and
    /// photo they sealed to us with the request (`intro`, opened by the core), else the name
    /// known already; `via` says how they asked.
    func requestView(_ row: JSONValue) -> PendingRequest? {
        let person = row["sender"].isNull ? row["peer"] : row["sender"]
        guard let coreId = person["id"].text else { return nil }
        remember(person)
        let intro = row["intro"]
        let name = intro["name"].text ?? row["name"].text
            ?? displayName(coreId, fallback: person["card_name"].text ?? person["username"].text)
        let photo = intro["photo"]["data"].text.flatMap { Data(base64Encoded: $0) }
        return PendingRequest(id: row["id"].string ?? "", personId: personId(coreId), name: name,
                              avatar: self.person(personId(coreId))?.picture ?? "", photo: photo, via: row["via"].text)
    }

    public func sendMetRequest(_ person: String, fromLinkChat: Bool) async throws {
        if fromLinkChat { try await profileLinkMet(person) }
        else { try await call("connection_request", ["id": .string(PublicDirectory.accountId(person))]) }
        (_, outgoing) = try await fetchRequests()
    }

    public func cancelMetRequest(_ id: String) async throws {
        try await call("connection_request_cancel", ["id": .string(id)])
        outgoing.removeAll { $0.id == id }
    }

    public func remindMetRequest(_ id: String) async throws {
        try await call("connection_request_remind", ["id": .string(id)])
    }

    public func acceptRequest(_ id: String) async throws {
        try await call("connection_accept", ["id": .string(id)])
        incoming.removeAll { $0.id == id }
        try? await syncNames()
        try? await refreshConnections()
    }

    public func declineRequest(_ id: String) async throws {
        try await call("connection_decline", ["id": .string(id)])
        incoming.removeAll { $0.id == id }
    }

    // MARK: Connection codes

    /// A fresh server-signed code, when to replace it, and the private-profile key that goes
    /// into the QR (nil when the profile could not be published; the code still connects).
    public func connectionCode() async throws -> (token: String, refreshInMs: Int, profileKey: String?) {
        try await connectDevice(.share)
        let result = try await call("connection_code")
        guard let token = result["token"].text else { throw CoreError("invalid_connection_code") }
        return (token, result["refresh_in_ms"].int ?? 30_000, result["profile_key"].text)
    }

    /// One code made on this device and when it is shown (this device's clock).
    public struct LocalCode: Equatable, Sendable {
        public var token: String
        public var startsAt: Date
        public var endsAt: Date
        /// The code's own one-time key (`&o=`, Marco's decision B): fresh for every code, made by
        /// the core, shown only in the QR. nil from cores that don't make one.
        public var once: String? = nil
    }

    /// The codes made on this device (`qr_code_local`, docs/specs/offline-qr.md): the current
    /// one and the next few, with no network, and the profile key already stored. nil until the
    /// device registered its QR key (the first `connectionCode()` online).
    public func localConnectionCodes() async throws -> (codes: [LocalCode], profileKey: String?)? {
        do {
            let result = try await call("qr_code_local")
            let codes = Self.localCodes(result)
            guard !codes.isEmpty else { throw CoreError("invalid_connection_code") }
            return (codes, result["profile_key"].text)
        } catch where ["qr_key_missing", "qr_key_expired"].contains(CoreErrors.code(error)) {
            return nil
        }
    }

    private static func localCodes(_ result: JSONValue) -> [LocalCode] {
        (result["upcoming"].array ?? []).compactMap { code in
            guard let token = code["token"].text, let start = code["starts_at_ms"].double,
                  let end = code["ends_at_ms"].double else { return nil }
            return LocalCode(token: token, startsAt: Date(timeIntervalSince1970: start / 1000),
                             endsAt: Date(timeIntervalSince1970: end / 1000), once: code["once"].text)
        }
    }

    /// The QR key material (`qr_material`: key, identity fingerprint, clock offset, the QR's
    /// profile key), kept in memory only. With it the codes are made at once on the main actor
    /// (`sh_qr_codes`), never waiting behind the core's queue, where network calls run.
    @ObservationIgnored private var qrMaterial: JSONValue?
    @ObservationIgnored private var qrMaterialLoading = false

    /// Loads or refreshes the QR material (local, no network): at launch and sign-in, after a
    /// background QR sync and each time Share opens, so a changed profile key is picked up.
    public func prepareQRMaterial() async {
        guard !qrMaterialLoading else { return }
        qrMaterialLoading = true
        defer { qrMaterialLoading = false }
        if let material = try? await call("qr_material"), material["private_key"].text != nil {
            qrMaterial = material
        }
    }

    /// The current and upcoming codes, made right now from memory: no queue, no network. Nil
    /// until the material is loaded (or if it can't make codes, such as an expired key).
    public func instantConnectionCodes(count: Int = 8) -> (codes: [LocalCode], profileKey: String?)? {
        guard let material = qrMaterial,
              let result = try? client.qrCodes(material: material, nowMs: clock().timeIntervalSince1970 * 1000, count: count)
        else { return nil }
        let codes = Self.localCodes(result)
        return codes.isEmpty ? nil : (codes, result["profile_key"].text)
    }

    /// When this session last synced the QR in the background (at most every 10 minutes).
    @ObservationIgnored private var lastQRSync: Date?

    /// Keeps `connectionQRText` fresh while the share screen shows (cancel the task to stop).
    /// Codes come from this device, a few slots ahead, and rotate by the clock: instantly, also
    /// offline, and never held up by a slow network (docs/specs/offline-qr.md): from the QR
    /// material in memory first, then through the core; the server's code only when this device
    /// has no key and can't make one.
    public func runConnectionCodes() async {
        // A code from an earlier visit may have expired: never show it again.
        defer { connectionQRText = nil }
        var upcoming: [LocalCode] = []
        var profileKey: String?
        // Picks up a changed profile key for the next batch (queued, local).
        background { await self.prepareQRMaterial() }
        while !Task.isCancelled {
            var wait = Duration.seconds(5)
            do {
                upcoming.removeAll { $0.endsAt <= clock() }
                // From memory first, before anything awaits: the QR is drawn in the first frame.
                // A scan used the code on screen (one-time codes, PA-28): show the next one at once.
                if codeUsed {
                    codeUsed = false
                    if let shown = shownCodeToken { upcoming.removeAll { $0.token == shown } }
                }
                let fresh = upcoming.isEmpty
                if upcoming.isEmpty, let instant = instantConnectionCodes() {
                    upcoming = instant.codes
                    profileKey = instant.profileKey
                }
                if upcoming.isEmpty, let local = try await localConnectionCodes() {
                    upcoming = local.codes
                    profileKey = local.profileKey
                }
                if fresh, !upcoming.isEmpty { publishOnceCopies(upcoming) }
                if let code = upcoming.first(where: { $0.startsAt <= clock() }) ?? upcoming.first {
                    // A code made on the device names nobody: no username beside it.
                    shownCodeToken = code.token
                    connectionQRText = ConnectionQR.url(token: code.token, username: "", key: profileKey, met: connectionMetHint?(), once: code.once)
                    connectionCodeError = nil
                    wait = .milliseconds(max(250, Int(code.endsAt.timeIntervalSince(clock()) * 1000) + 50))
                    if lastQRSync.map({ clock().timeIntervalSince($0) > 600 }) ?? true {
                        lastQRSync = clock()
                        // Registers or rotates the key and publishes the profile; never blocks.
                        Task { [weak self] in
                            _ = try? await self?.connectionCode()
                            await self?.prepareQRMaterial()
                        }
                    }
                } else {
                    lastQRSync = clock()
                    let code = try await connectionCode()
                    // Only an account has a username for the QR text, and only old server codes
                    // carry it; a guest's name stays in the encrypted private profile.
                    let username = code.token.hasPrefix("v1.") && isSignedIn ? self.username : ""
                    connectionQRText = ConnectionQR.url(token: code.token, username: username, key: code.profileKey, met: connectionMetHint?())
                    connectionCodeError = nil
                    wait = .milliseconds(max(1_000, code.refreshInMs))
                }
            } catch {
                if CoreErrors.code(error) == CoreError.profileRequired.code { return }
                connectionCodeError = CoreErrors.message(error)
            }
            // A scan cuts the wait short (`scanned()` cancels the nap), so the next code shows at once.
            let sleep = self.sleep
            let nap = Task { try await sleep(wait) }
            codeNap = nap
            do {
                try await withTaskCancellationHandler { try await nap.value } onCancel: { nap.cancel() }
            } catch {
                if Task.isCancelled { return }
            }
            codeNap = nil
        }
    }

    /// The token of the code on screen, and whether a scan used it (`runScanWatch`).
    @ObservationIgnored private var shownCodeToken: String?
    @ObservationIgnored private var codeUsed = false
    @ObservationIgnored private var codeNap: Task<Void, Error>?

    /// Leaves one sealed profile-key copy per code (`qr_copies_publish`, PA-29), in the
    /// background: the code shows without it, and a scan without a copy takes the strict path
    /// (PA-32). The core leaves none in lockdown mode (PA-31).
    private func publishOnceCopies(_ codes: [LocalCode]) {
        let wire = codes.compactMap { code -> JSONValue? in
            guard let once = code.once else { return nil }
            return ["token": .string(code.token), "once": .string(once)]
        }
        guard !wire.isEmpty else { return }
        background { _ = try? await self.call("qr_copies_publish", ["codes": .array(wire)]) }
    }

    // MARK: Scans of your code (Marco, 23 Dec: speed after a scan)

    /// Who connected with your code most recently (name and photo from their sealed
    /// introduction), for the notice with "Remove and block". nil once dismissed.
    public var scanNotice: ScanNotice?
    /// Called on the main actor when a code of yours was used (the app plays a haptic).
    @ObservationIgnored public var onScanned: (@MainActor () -> Void)?
    /// The long-poll fetch (tests replace it).
    @ObservationIgnored public var scanWaitFetch: ScanWatch.Fetch = ScanWatch.fetch

    /// While the QR is on screen: waits on the server's long-poll, which answers the moment a
    /// code of yours is redeemed (push instead of polling). Cancel the task to stop.
    public func runScanWatch() async {
        while !Task.isCancelled {
            // In airplane mode nothing is asked: the code shows and rotates without the server.
            guard networkAvailable() else {
                do { try await sleep(.seconds(1)) } catch { return }
                continue
            }
            guard let watch = try? await call("connection_code_watch"), let base = watch["url"].text else {
                do { try await sleep(.seconds(5)) } catch { return }
                continue
            }
            var count = watch["count"].int ?? 0
            let started = clock()
            // A watch id lives ten minutes on the server: ask for a new one before that.
            while !Task.isCancelled, clock().timeIntervalSince(started) < 540 {
                guard let url = ScanWatch.waitURL(base, after: count) else { return }
                do {
                    guard let next = ScanWatch.count(try await scanWaitFetch(url)) else { break }
                    if next > count {
                        count = next
                        await scanned(advance: true)
                    }
                } catch {
                    if Task.isCancelled { return }
                    do { try await sleep(.seconds(2)) } catch { return }
                    break
                }
            }
        }
    }

    /// A code of yours was used (the long-poll, or the `qr_connected` push): the next code at
    /// once, who it was, and the background work.
    /// `advance` only from the long-poll, which tells exactly once per scan; the push may come
    /// as well and must not skip a code nobody used.
    public func scanned(advance: Bool = false) async {
        if advance {
            codeUsed = true
            codeNap?.cancel()
            onScanned?()
        }
        if let rows = try? await call("connection_requests", ["scanned": true, "newest": true]), let newest = ScanNotice.newest(rows) {
            scanNotice = newest
            onChange?()
        }
        background {
            _ = try? await self.call("peer_cards_publish_new")
            try? await self.refreshConnections()
        }
    }

    /// "Remove and block" on the notice (PA-30): ends the connection, which rotates your
    /// profile key, and blocks them. What they already saw can't be taken back.
    public func removeAndBlockScanner(_ notice: ScanNotice) async throws {
        _ = try await call("connection_remove_block", ["id": .string(notice.accountId)])
        if scanNotice == notice { scanNotice = nil }
        try? await refreshConnections()
        onChange?()
    }

    public func dismissScanNotice() {
        scanNotice = nil
        onChange?()
    }

    // MARK: Private profile (docs/specs/private-profile.md)

    /// After scanning a code with a key: the owner's private profile, fetched and decrypted by
    /// the core (the server only stores ciphertext), as the new contact's prefill.
    public func privateProfile(_ code: ConnectionQR.Code) async throws -> PrivateProfile.Prefill {
        guard let key = code.key else { throw CoreError("invalid_profile_key") }
        try await connectDevice(.connect)
        let result = try await call("private_profile_fetch", ["token": .string(code.token), "key": .string(key)])
        let owner = result["owner_id"].text
        return PrivateProfile.prefill(code: code, personId: owner.map { self.personId($0) }, shared: result["shared"], now: clock())
    }

    /// What you share with people who scan your QR (`profile` → `shared`; no network).
    public func sharedProfile() async throws -> JSONValue {
        let shared = try await call("profile")["shared"]
        return shared.object == nil ? [:] : shared
    }

    /// Stores what you share (end-to-end encrypted; the key is in your QR) and returns it.
    public func setSharedProfile(_ shared: JSONValue) async throws -> JSONValue {
        try await ensureGuestIdentity(.share)
        let stored = try await call("profile_shared_set", ["shared": shared])["shared"]
        let result: JSONValue = stored.object == nil ? [:] : stored
        applyOwnAbout(result)
        onChange?()
        return result
    }

    /// Your private name (`shared.name`, how you introduce yourself), or "" when none.
    public func privateName() async throws -> String {
        try await sharedProfile()["name"].text ?? ""
    }

    /// Sets (empty clears) only the private name; the core keeps the other shared fields and
    /// sends connections a new end-to-end encrypted card. Returns the stored name.
    @discardableResult
    public func setPrivateName(_ name: String) async throws -> String {
        try await ensureGuestIdentity(.share)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = try await call("profile_private_name_set", ["name": .string(trimmed)])["shared"]
        let saved = stored["name"].text ?? ""
        let shown = (saved.isEmpty ? trimmed : saved).trimmingCharacters(in: .whitespacesAndNewlines)
        ownPrivateName = shown.isEmpty ? nil : shown
        setLocalName(saved)
        onChange?()
        return saved
    }

    /// Your home address and who sees it, fresh from the account's encrypted record (web
    /// real.ts `homeAddress.get`).
    @discardableResult
    public func homeAddress() async throws -> (address: HomeAddress?, visibility: HomeVisibility) {
        applyOwnHome(try await call("home_address"))
    }

    /// Saves (nil clears) the home address and who sees it; the core sends it only to the
    /// connections allowed, in their next peer card (web real.ts `homeAddress.set`).
    @discardableResult
    public func setHomeAddress(_ address: HomeAddress?, visibility: HomeVisibility) async throws
        -> (address: HomeAddress?, visibility: HomeVisibility) {
        applyOwnHome(try await call("home_address_set", ["address": address.map(LiveContactMap.place) ?? .null,
                                                         "visibility": .string(visibility.rawValue)]))
    }

    private func applyOwnHome(_ view: JSONValue) -> (address: HomeAddress?, visibility: HomeVisibility) {
        ownHomeAddress = LiveContactMap.homeAddress(view["address"])
        ownHomeVisibility = view["visibility"].text.flatMap(HomeVisibility.init(rawValue:)) ?? .closeFriends
        onChange?()
        return (ownHomeAddress, ownHomeVisibility)
    }

    /// Sends the connection request of a scanned code (after the prefilled contact is saved).
    public func scan(_ token: String) async throws -> LiveScanResult {
        try await connectDevice(.connect)
        let result = try await call("connection_scan", ["token": .string(token)])
        let peer = result["peer"]
        let id = remember(peer)
        let name = person(id)?.name ?? displayName(peer["id"].string ?? "", fallback: peer["username"].text)
        onChange?()
        return LiveScanResult(personId: id, name: name, pending: result["state"].string == "pending")
    }

    // MARK: Chats

    /// Reads the chat list with every chat's details in one core call (`chat_overview`, one
    /// request; docs/specs/chat-list.md), applies it at once and drops gone chats; group photos
    /// and out-of-date previews follow in list order (the rows on screen first). Returns id → sequence.
    @discardableResult
    public func refreshChats() async throws -> [(String, Int)] {
        guard online else { return [] }
        let fetched = try await call("chat_overview")["chats"].array ?? []
        // A list without the chat means the server took the deletion: from then on, the chat
        // coming back is a new message.
        let listed = Set(fetched.compactMap { $0["id"].text })
        deleting = deleting.filter { listed.contains($0.key) && Date().timeIntervalSince($0.value) < 15 }
        let list = fetched.filter { row in row["id"].text.map { deleting[$0] == nil } ?? true }
        let active = list.compactMap { row in row["id"].text.map { ($0, row["sequence"].int ?? 0) } }
        // People asking to join through a group's invite link: this device checks and adds them.
        handleJoinRequests(list)
        var photos: [(String, JSONValue)] = []
        var connectionsChanged = false
        for row in list {
            guard let id = row["id"].text else { continue }
            // Details inline; a chat whose details the core couldn't read loads on its own.
            var info = row["info"]
            if info.isNull { info = (try? await call("group_info", ["id": .string(id)])) ?? .null }
            guard !info.isNull else { continue }
            await applyChat(id, info, fetchPhoto: false)
            if let met = info["met"].bool, let peer = chat(id)?.personIds.first,
               met != (person(peer)?.connected == true) { connectionsChanged = true }
            if info["photo"].bool == true, groupPhotos[id]?.version != (info["version"].int ?? 0) { photos.append((id, info)) }
        }
        if connectionsChanged { try? await refreshConnections() }
        let ids = Set(active.map(\.0))
        // Removed from a group (or it closed): say so once (web real.ts `refreshChats`).
        for chat in chats where !ids.contains(chat.id) && chat.group != nil && leavingGroups.remove(chat.id) == nil {
            notice = L10n.Errors.removedFromGroup(title: chat.title)
        }
        chats.removeAll { !ids.contains($0.id) }
        let chatIndices = Dictionary(chats.indices.map { (chats[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        var stale: [(String, Int)] = []
        for row in list {
            guard let id = row["id"].text, let index = chatIndices[id] else { continue }
            let since = row["waiting_since"].text
            if chats[index].waitingSince != since { chats[index].waitingSince = since }
            // The list's order (web real.ts `applyWaiting`): the server's last activity.
            if let activity = row["last_activity_at"].text, chats[index].lastActivityAt != activity {
                chats[index].lastActivityAt = activity
            }
            // The encryption label follows the core's crypto state (web real.ts `applyWaiting`).
            let pq = LiveChat.postQuantum(from: row)
            if chats[index].postQuantum != pq { chats[index].postQuantum = pq }
            // The mute on every device (server `muted_until`), when the server lists it.
            if row.object?.keys.contains("muted_until") == true {
                let muted = row["muted_until"].text
                if chats[index].mutedUntil != muted || !chats[index].mutedSynced {
                    chats[index].mutedUntil = muted
                    chats[index].mutedSynced = true
                }
            }
            // A newer message than the preview shows (or none loaded yet): read below.
            // Another of the account's devices read it: sync it to pick the position up.
            let sequence = row["sequence"].int ?? 0
            let receiptAt = row["own_receipt_at"].text
            let readElsewhere = receiptAt != chats[index].ownReceiptAt
            if readElsewhere { chats[index].ownReceiptAt = receiptAt }
            if sequence != chats[index].listSequence || (readElsewhere && sequence > 0) {
                let pending: Bool? = chats[index].messages.isEmpty && sequence > 0 && !loadedChats.contains(id) ? true : nil
                if chats[index].previewPending != pending { chats[index].previewPending = pending }
                stale.append((id, sequence))
            }
        }
        if !chatsSynced {
            chatsSynced = true
            chatsSyncedAt = Date()
        }
        chatsFromCache = false
        onChange?()
        let activeIds = active.map(\.0)
        background {
            await self.loadGroupPhotos(photos)
            await self.refreshPreviews(stale)
            await self.enrolPending(activeIds)
            await self.maintainAll(activeIds)
        }
        return active
    }

    /// Chat ids by latest activity (the app puts pinned chats first; close enough for ordering
    /// background work so the rows on screen come first).
    func chatOrder() -> [String] {
        let latest = { (chat: LiveChat) -> Date in
            [chat.messages.last?.createdAt, chat.lastActivityAt].compactMap { $0.flatMap(SharedFormatters.parseISO) }.max() ?? .distantPast
        }
        return chats.sorted { latest($0) > latest($1) }.map(\.id)
    }

    /// Group photos in list order (the rows on screen first).
    func loadGroupPhotos(_ records: [(String, JSONValue)]) async {
        let order = Dictionary(chatOrder().enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, info) in records.sorted(by: { (order[$0.0] ?? .max) < (order[$1.0] ?? .max) }) {
            let photo = await groupPhoto(id, info)
            if let index = chats.firstIndex(where: { $0.id == id }), chats[index].group != nil, chats[index].group?.photo != photo {
                chats[index].group?.photo = photo
                onChange?()
            }
        }
    }

    @ObservationIgnored private var previewPass = false
    /// The last message of chats whose preview is out of date, in list order: at most the first
    /// 12 per pass; later ones refresh when opened or polled (web real.ts `refreshPreviews`).
    func refreshPreviews(_ stale: [(String, Int)]) async {
        guard !previewPass, !stale.isEmpty else { return }
        previewPass = true
        defer { previewPass = false }
        let order = Dictionary(chatOrder().enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, sequence) in stale.sorted(by: { (order[$0.0] ?? .max) < (order[$1.0] ?? .max) }).prefix(12) {
            guard chat(id) != nil else { continue }
            // A failed read leaves the preview pending so a later pass retries it.
            do { try await readChat(id) } catch { continue }
            guard let index = chats.firstIndex(where: { $0.id == id }) else { continue }
            chats[index].listSequence = sequence
            if chats[index].previewPending != nil { chats[index].previewPending = nil }
            onChange?()
        }
    }

    @ObservationIgnored private var maintaining = false
    /// Adds this account's and the other person's newly signed-in devices to every chat, not only
    /// the open one, at most every 10 minutes per chat. A new device can't add itself: until a
    /// device already in the chat does this, it can read but not send (Marco's "Not sent ·
    /// Retry", 5 Dec 2026; server test `a_newly_signed_in_device_…`; web real.ts `maintainAll`).
    func maintainAll(_ ids: [String]) async {
        guard !maintaining else { return }
        maintaining = true
        defer { maintaining = false }
        _ = try? await call("community_history_sync")
        _ = try? await call("community_history_serve")
        var added = false
        for id in ids where Date().timeIntervalSince(chatMaintenance[id] ?? .distantPast) >= 600 {
            chatMaintenance[id] = Date()
            if let result = try? await call("group_maintain", ["id": .string(id), "limit": 40]), result["changed"].bool == true { added = true }
        }
        // A device was just added somewhere: a new device (a paired watch) has more key packages
        // by the next minute, so every chat is checked again then instead of in 10 minutes.
        if added { recheckChatsSoon(ids) }
    }

    /// Deletes a chat on all of this account's devices (docs/specs/chat-reminders.md "Deleting a
    /// chat"): the server leaves it out of the list and stops its reply reminders, the core drops
    /// its manual reminder and the messages. It comes back fresh when someone writes again.
    /// Web real.ts `chats.remove`.
    public func deleteChat(_ id: String) async throws {
        deleting[id] = Date()
        leavingGroups.insert(id)
        do {
            try await call("chat_delete", ["id": .string(id)])
        } catch {
            deleting[id] = nil
            leavingGroups.remove(id)
            throw error
        }
        chats.removeAll { $0.id == id }
        loadedChats.remove(id)
        if phase == .signedIn { try? await refreshReminders() }
        onChange?()
    }

    /// `group_info` from the core (one-to-one chats: `kind: direct`, no name). Web real.ts `applyChat`.
    func applyChat(_ id: String, _ info: JSONValue, fetchPhoto: Bool = true) async {
        let members = (info["members"].array ?? []).filter { personId($0["id"].string ?? "") != "me" }
        let personIds = members.map { remember($0) }
        var group: GroupMeta? = nil
        if info["kind"].string == "group" {
            // Without fetching: the photo shown now (cached or older); loadGroupPhotos follows.
            let photo = fetchPhoto ? await groupPhoto(id, info) : (info["photo"].bool == true ? groupPhotos[id]?.data : nil)
            group = GroupMeta(name: info["name"].text ?? "", photo: photo,
                              photoAi: info["photo_ai"].bool == true ? true : nil,
                              admins: (info["admins"].array ?? []).compactMap { $0.text.map(personId) },
                              creatorId: info["owner_id"].text.map(personId) ?? "",
                              pending: info["live_state"].string == "device_enrollment_pending" ? true : nil)
        }
        let community: ChatCommunity?
        if let id = info["community_id"].text, let title = info["community_title"].text {
            community = ChatCommunity(id: id, title: title, moderation: CommunityReviewPolicy(info["community_moderation"]))
        } else {
            community = nil
        }
        let name = group?.name ?? ""
        let title = name.isEmpty ? (personIds.isEmpty ? "Group" : title(for: personIds)) : name
        // A direct chat that started through a profile link (docs/specs/profile-links.md).
        let link = group == nil ? info["link"].string.flatMap { ["received", "sent"].contains($0) ? $0 : nil } : nil
        // Only people marked as met can call (docs/specs/calls.md "Who can call whom").
        let met = group == nil ? info["met"].bool : nil
        if let index = chats.firstIndex(where: { $0.id == id }) {
            if chats[index].link != link { chats[index].link = link }
            if chats[index].met != met { chats[index].met = met }
            if chats[index].personIds != personIds { chats[index].personIds = personIds }
            if chats[index].title != title { chats[index].title = title }
            if chats[index].group != group { chats[index].group = group }
            if chats[index].community != community { chats[index].community = community }
        } else {
            chats.append(LiveChat(id: id, personIds: personIds, title: title, messages: [], group: group, community: community, link: link, met: met))
        }
    }

    /// The group photo's thumb, fetched again only when the sealed record's version changes.
    private func groupPhoto(_ id: String, _ info: JSONValue) async -> Data? {
        guard info["photo"].bool == true else { groupPhotos[id] = nil; return nil }
        let version = info["version"].int ?? 0
        if let known = groupPhotos[id], known.version == version { return known.data }
        guard let data = try? await client.groupPhoto(chat: id, size: "thumb") else { return groupPhotos[id]?.data }
        groupPhotos[id] = (version, data)
        return data
    }

    /// Core `chat_messages` rows → the session's messages. `fallback`: the author when a row names none.
    func liveMessages(_ list: [JSONValue], fallback: String) -> [LiveMessage] {
        Self.decode(list, fallback: fallback, account: status?.accountId, username: username, people: people)
    }

    private func decodeMessages(_ list: [JSONValue], fallback: String) async -> [LiveMessage] {
        let account = status?.accountId, username = self.username, people = self.people
        return await Task.detached(priority: .userInitiated) {
            Self.decode(list, fallback: fallback, account: account, username: username, people: people)
        }.value
    }

    private nonisolated static func decode(_ list: [JSONValue], fallback: String, account: String?, username: String?, people: [LivePerson]) -> [LiveMessage] {
        func personId(_ id: String) -> String { id == account ? "me" : "acct:" + id }
        return list.map { message -> LiveMessage in
            let sender = message["sender"].string ?? ""
            let authorId = message["sender_id"].text.map(personId)
                ?? (sender == username ? "me" : people.first { $0.name == sender }?.id ?? fallback)
            // Group events name people by account id; the app uses its own person ids.
            var system: GroupEvent? = nil
            if let kind = message["system"]["type"].string.flatMap(GroupEvent.Kind.init(rawValue:)) {
                system = GroupEvent(type: kind, ids: message["system"]["ids"].array?.compactMap { $0.text.map(personId) },
                                    name: message["system"]["name"].text, admin: message["system"]["admin"].bool,
                                    via: message["system"]["via"].string, seconds: message["system"]["seconds"].int)
            }
            let media: [ChatMedia] = (message["media"].array ?? []).compactMap { m in
                guard let kind = m["kind"].string.flatMap(ChatMedia.Kind.init(rawValue:)) else { return nil }
                // Voice messages and files have no picture size (docs/specs/chat-files.md).
                let plain = kind == .audio || kind == .file
                guard let width = m["width"].int ?? (plain ? 1 : nil), let height = m["height"].int ?? (plain ? 1 : nil) else { return nil }
                var item = ChatMedia(kind: kind, width: width, height: height, duration: m["duration"].double, blur: m["blur"].text,
                                     filename: m["filename"].text, mime: m["mime"].text)
                item.waveform = m["waveform"].array?.compactMap(\.int)
                item.pausesRemoved = m["pauses_removed"].bool == true ? true : nil
                item.transcript = m["transcript"]["text"].string.map {
                    VoiceTranscript(text: $0, lang: m["transcript"]["lang"].string, rough: m["transcript"]["rough"].bool)
                }
                item.size = m["size"].int
                item.thumbnail = m["thumbnail"].bool
                item.pages = m["pages"].int
                item.summary = m["summary"].array?.compactMap(\.text)
                return item
            }
            return LiveMessage(id: message["id"].string ?? UUID().uuidString, authorId: authorId, sender: sender,
                               text: message["text"].string ?? "", createdAt: message["created_at"].string ?? "",
                               attachment: message["attachment"].text, system: system, media: media.isEmpty ? nil : media,
                               stickerId: message["sticker"]["id"].string,
                               ownSticker: Stickers.receivedSticker(message["sticker"]),
                               call: CallRecord.received(message["call"], selfId: account),
                               callTranscript: CallTranscriptRecord.received(message["call_transcript"], personId: personId),
                               callSummary: CallSummaryRecord.received(message["call_summary"]),
                               messageSummary: MessageSummaryRecord.received(message["message_summary"]),
                               details: ChatMessageDetails(wire: message, personId: personId),
                               expiresAt: message["expires_at"].string)
        }
    }

    /// Read and remember rows visited in the currently open conversation. The regular poll
    /// keeps refreshing its tail while a reader is looking at earlier pages.
    public func historyPage(_ id: String, before: String? = nil, after: String? = nil,
                            around: String? = nil, pinned: Bool = false, unreadAfter: Int? = nil, unreadFromDevice: Bool = false, limit: Int = 40) async throws -> [Message] {
        // Not the open chat (yet): that is no answer about its history, never an empty page.
        guard let account = status?.accountId, let opened = chat(id), id == openChatId else { throw CancellationError() }
        let rows = try await client.cachedChatMessages(id, account: account, before: before, after: after, around: around, pinned: pinned, unreadAfter: unreadAfter, unreadFromDevice: unreadFromDevice, limit: limit)
        let page = await decodeMessages(rows, fallback: opened.personIds.first ?? "")
        guard !Task.isCancelled, account == status?.accountId, id == openChatId,
              let index = chats.firstIndex(where: { $0.id == id }) else { throw CancellationError() }
        if !page.isEmpty {
            for message in page { extraHistory[id, default: [:]][message.id] = message }
            let refreshed = Set(page.map(\.id))
            let merged = withHistory(chats[index].messages.filter { !refreshed.contains($0.id) }, in: id)
            if merged != chats[index].messages { chats[index].messages = merged; onChange?() }
        }
        return page.map { $0.asMessage() }
    }

    public func companions(for ids: [String], in id: String) async throws -> [Message] {
        guard !ids.isEmpty, let account = status?.accountId, let opened = chat(id) else { return [] }
        let rows = try await client.cachedChatMessages(id, account: account, related: ids, limit: 200)
        let page = await decodeMessages(rows, fallback: opened.personIds.first ?? "")
        guard account == status?.accountId, !Task.isCancelled else { return [] }
        return page.map { $0.asMessage() }
    }

    public func retainHistory(_ ids: Set<String>, in chatID: String) {
        guard let extra = extraHistory[chatID], let index = chats.firstIndex(where: { $0.id == chatID }) else { return }
        let removed = Set(extra.keys.filter { !ids.contains($0) && extra[$0]?.details?.pinnedAt == nil })
        guard !removed.isEmpty else { return }
        let latest = Set(chats[index].messages.suffix(40).map(\.id))
        extraHistory[chatID] = extra.filter { !removed.contains($0.key) }
        chats[index].messages.removeAll { removed.contains($0.id) && !latest.contains($0.id) }
        onChange?()
    }

    /// Playback continues with the next chronological page even after leaving the conversation.
    public func playbackPage(_ id: String, after: String? = nil, around: String? = nil, limit: Int = 40) async throws -> [Message] {
        guard let account = status?.accountId, let opened = chat(id) else { return [] }
        let rows = try await client.cachedChatMessages(id, account: account, after: after, around: around, limit: limit)
        let page = await decodeMessages(rows, fallback: opened.personIds.first ?? "")
        guard account == status?.accountId, !Task.isCancelled else { return [] }
        return page.map { $0.asMessage() }
    }

    private func withHistory(_ tail: [LiveMessage], in id: String) -> [LiveMessage] {
        guard var all = extraHistory[id], !all.isEmpty else { return tail }
        for message in tail { all[message.id] = message }
        return all.values.sorted {
            let a = $0.details?.sequence ?? Int.max, b = $1.details?.sequence ?? Int.max
            if a != b { return a < b }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id < $1.id
        }
    }


    /// Notification taps can arrive before the list refresh or for a chat seen for the first time.
    /// Ask for that chat directly so it needn't wait for the rest of the list and its previews.
    public func readNotificationChat(_ id: String, message: String? = nil, title: String? = nil) async throws -> Bool {
        await start()
        guard openChatId == id, let account = status?.accountId else { return false }
        let needsInfo = chat(id) == nil
        let rows = try? await client.cachedChatMessages(id, account: account, around: message)
        if let rows, !rows.isEmpty {
            let page = await decodeMessages(rows, fallback: chat(id)?.personIds.first ?? "")
            guard openChatId == id, status?.accountId == account else { return false }
            if chat(id) == nil {
                // Older list snapshots may omit this conversation. Only the authenticated local
                // journal can establish that it exists. Membership is filled in by the sync.
                chats.append(LiveChat(id: id, personIds: [], title: title ?? L10n.Shell.kindChat, messages: []))
            }
            if let index = chats.firstIndex(where: { $0.id == id }) {
                for row in page { extraHistory[id, default: [:]][row.id] = row }
                let updated = Set(page.map(\.id))
                chats[index].messages = withHistory(chats[index].messages.filter { !updated.contains($0.id) }, in: id)
                chats[index].previewOnly = nil
                onChange?()
            }
            if message.map({ target in page.contains { $0.id == target } }) ?? true {
                Task { try? await refreshNotificationChat(id, account: account, needsInfo: needsInfo) }
                return true
            }
        }
        try await refreshNotificationChat(id, account: account, needsInfo: needsInfo)
        guard openChatId == id, status?.accountId == account else { return false }
        if let message, chat(id)?.messages.contains(where: { $0.id == message }) != true {
            return try await historyPage(id, around: message).contains { $0.id == message }
        }
        return loadedChats.contains(id)
    }

    private func refreshNotificationChat(_ id: String, account: String, needsInfo: Bool) async throws {
        guard online, networkAvailable(), openChatId == id, status?.accountId == account else { return }
        if needsInfo {
            let info = try await call("group_info", ["id": .string(id)])
            guard status?.accountId == account, online, openChatId == id, !info.isNull else { return }
            await applyChat(id, info, fetchPhoto: false)
            onChange?()
        }
        try await readChat(id)
    }

    public func readChat(_ id: String) async throws {
        if phase == .starting { await start() }
        guard let opened = chat(id), let account = status?.accountId else { return }
        if !loadedChats.contains(id), !locallyReadChats.contains(id) {
            let opening = ContinuousClock.now
            if let local = try? await client.cachedChatMessages(id, account: account),
               status?.accountId == account,
               !loadedChats.contains(id), !locallyReadChats.contains(id),
               let index = chats.firstIndex(where: { $0.id == id }) {
                locallyReadChats.insert(id)
                if !local.isEmpty {
                    let decoded = await decodeMessages(local, fallback: chats[index].personIds.first ?? "")
                    guard status?.accountId == account, !loadedChats.contains(id),
                          let index = chats.firstIndex(where: { $0.id == id }) else { return }
                    let shown = withHistory(decoded, in: id) + queuedMessages(id) + pendingMessages(id)
                    chats[index].previewOnly = nil
                    chats[index].previewPending = nil
                    chats[index].messages = shown
                    onChange?()
                    recordStartup(.cachedMessages, started: opening)
                }
            }
        }
        guard status?.accountId == account, online, networkAvailable() else { return }
        if Date().timeIntervalSince(chatMaintenance[id] ?? .distantPast) >= 30 {
            chatMaintenance[id] = Date()
            _ = try? await call("group_maintain", ["id": .string(id), "limit": 40])
            // A newly signed-in device reads a direct chat but sends only once it was added.
            if opened.group == nil, let state = try? await call("chat_live_state", ["id": .string(id), "limit": 40]),
               let index = chats.firstIndex(where: { $0.id == id }) {
                let enrolling: Bool? = state["live_state"].string == "device_enrollment_pending" ? true : nil
                if chats[index].enrolling != enrolling { chats[index].enrolling = enrolling }
            }
        }
        let list: [JSONValue]
        do {
            list = try await call("chat_messages", ["id": .string(id), "limit": 40]).array ?? []
        } catch let error as CoreError where opened.group != nil && error.raw.hasPrefix("404") {
            // Removed from the group (or it closed): the list refresh drops it and says so once.
            try await refreshChats()
            return
        }
        let messages = await decodeMessages(list, fallback: opened.personIds.first ?? "")
        guard status?.accountId == account, let index = chats.firstIndex(where: { $0.id == id }) else { return }
        chatReadAt[id] = Date()
        // Disappearing messages: the chat's setting (first load, or after a new change line).
        let known = Set(chats[index].messages.map(\.id))
        let timerChanged = !loadedChats.contains(id)
            || messages.contains { $0.system?.type == .timer && !known.contains($0.id) }
        loadedChats.insert(id)
        // Own messages on their way stay at the end until the server's copy (same id) is here,
        // which then takes their place (LiveSending.swift); texts waiting for this device to be
        // added follow (LiveEnrolment.swift).
        if let cleared = messages.last(where: { $0.system?.type == .cleared })?.details?.sequence {
            extraHistory[id] = extraHistory[id]?.filter { ($0.value.details?.sequence ?? 0) >= cleared }
        }
        let arrived = Set(messages.map(\.id))
        pendingSends.removeAll { $0.chatId == id && arrived.contains($0.message.id) }
        let shown = withHistory(messages, in: id) + queuedMessages(id) + pendingMessages(id)
        if chats[index].previewOnly == true {
            // The cached last message gives way to the real history (never "new" messages).
            chats[index].previewOnly = nil
            chats[index].messages = []
        }
        if shown != chats[index].messages {
            let fresh = messages.filter { !known.contains($0.id) }
            chats[index].messages = shown
            // A rename, photo, membership or role change: refresh the group's details.
            if chats[index].group != nil, fresh.contains(where: { $0.system != nil }),
               let info = try? await call("group_info", ["id": .string(id)]) {
                await applyChat(id, info)
            }
            onChange?()
        }
        if timerChanged { try? await readDisappearing(id) }
        await refreshReceipts(id)
        // The receipts just opened the other person's record: their rough last seen
        // (one-to-one only; docs/specs/last-seen.md, LastSeen.swift).
        if let direct = self.chat(id), direct.group == nil, direct.personIds.count == 1 { try? await refreshLastSeen() }
    }

    // MARK: Disappearing messages (docs/specs/disappearing-messages.md; web real.ts `readDisappearing`)

    /// The chat's setting from the core: `chat_disappearing` {chat} → {seconds, can_change}.
    public func readDisappearing(_ id: String) async throws {
        let timer = try await call("chat_disappearing", ["chat": .string(id), "local": true])
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        let seconds = timer["seconds"].int ?? 0
        let canChange = timer["can_change"].bool
        guard chats[index].disappearing != seconds || chats[index].disappearingCanChange != canChange else { return }
        chats[index].disappearing = seconds
        chats[index].disappearingCanChange = canChange
        onChange?()
    }

    /// Sends the change to every member (`set_chat_disappearing` {chat, seconds}; the core refuses
    /// an unknown value with `invalid_disappearing_timer`, a non-admin in a group with
    /// `403: admin_required`), then reads the system line and the new setting.
    public func setChatDisappearing(_ id: String, seconds: Int) async throws {
        _ = try await call("set_chat_disappearing", ["chat": .string(id), "seconds": .number(Double(seconds))])
        try await readChat(id)
        try await readDisappearing(id)
    }

    /// Drops messages whose time is up from this device's copy (the core leaves them out of the
    /// next history read too). True when something went.
    @discardableResult
    public func pruneExpired(now: Date = Date()) -> Bool {
        var changed = false
        for index in chats.indices {
            let kept = chats[index].messages.filter { message in
                DisappearingTimer.parseExpiry(message.expiresAt).map { $0 > now } ?? true
            }
            if kept.count != chats[index].messages.count {
                let visible = Set(kept.map(\.id))
                let id = chats[index].id
                extraHistory[id] = extraHistory[id]?.filter { visible.contains($0.key) }
                chats[index].messages = kept
                changed = true
            }
        }
        return changed
    }

    /// Newest message of a chat for the banner (web `socialSource.latest`).
    func latestMessage(_ id: String) async throws -> (sender: String, text: String, own: Bool, personId: String?, sequence: Int?)? {
        try await readChat(id)
        guard let found = chat(id), let message = found.messages.last else { return nil }
        let name = person(message.authorId)?.name ?? found.title
        // Groups: "Lena in Supper club" (web real.ts `latest`).
        let sender = found.group != nil ? L10n.Misc.inGroup(name: name, group: found.title) : name
        let text: String
        if let system = message.system {
            text = GroupChats.systemText(system, authorId: message.authorId, connected: { self.person($0)?.connected == true }) {
                self.person($0)?.name ?? L10n.Chats.someone
            }
        } else {
            text = GroupChats.preview(message.asMessage(), name: { self.person($0)?.name ?? L10n.Chats.someone })
        }
        // One-to-one chats show the sender's picture; groups the glyph.
        return (sender, text, message.authorId == "me", found.group == nil ? message.authorId : nil, message.details?.sequence)
    }

    /// The existing one-to-one chat with a person, or a new one.
    public func createChat(with personId: String) async throws -> String {
        // One-to-one only: a group with just this person in it is not their chat.
        if let existing = chats.first(where: { $0.group == nil && $0.personIds == [personId] }) { return existing.id }
        guard personId.hasPrefix("acct:") else { throw CoreError("not_a_connection") }
        let created = try await call("chat_create", ["peer_id": .string(String(personId.dropFirst(5)))])
        guard let id = created["id"].text else { throw CoreError("invalid_chat") }
        await applyChat(id, try await call("group_info", ["id": .string(id)]))
        onChange?()
        return id
    }

    /// The extension can upload encrypted chunks without opening this device's chat journal.
    public func shareUploadIdentity(chats: [String]) async throws -> JSONValue {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        return try await call("share_upload_identity", ["chats": .array(chats.map(JSONValue.string))])
    }

    public func sendStagedShare(_ chat: String, text: String, files: [JSONValue], directory: URL, messageId: String) async throws -> String {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let result = try await call("share_send_staged", [
            "id": .string(chat), "text": .string(text), "files": .array(files),
            "directory": .string(directory.path), "message_id": .string(messageId),
        ])
        try? await readChat(chat)
        onChange?()
        return result["id"].text ?? ""
    }

    // MARK: Chat photos and videos (docs/specs/chat-media.md; web real.ts `sendMedia`, `media`)

    /// Upload every size of the prepared items in this chat's scope (progress per chunk), then
    /// send one message with them. Returns the new message id. Accounts only.
    public func sendMedia(_ chatId: String, text: String, items: [(PreparedPostMedia, blur: String?, filename: String?)],
                          files: PostDraftFiles, attachments: [ChatFileUpload] = [],
                          expiry: ChatMediaPolicy? = nil, replyTo: String? = nil,
                          messageId: String? = nil, onSubmit: @MainActor () -> Void = {},
                          progress: @escaping @MainActor (Int, Int) -> Void) async throws -> String {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        try Task.checkCancellation()
        if items.isEmpty {
            return try await sendFiles(chatId, text: text, attachments: attachments, before: [], replyTo: replyTo,
                                       messageId: messageId, onSubmit: onSubmit, progress: progress)
        }
        let queue = chatUploads[chatId] ?? PostUploadQueue(files: files, core: { [client] op, args, bytes in
            try await client.call(op, args, bytes: bytes)
        }, canUpload: { [weak self] in self?.phase == .signedIn }, chat: chatId)
        chatUploads[chatId] = queue
        let prepared = items.map(\.0)
        let handles = try await queue.ready(prepared) { stage in
            if case let .uploading(done, total, _, _) = stage { progress(done, total) }
        }
        try Task.checkCancellation()
        var media: [JSONValue] = []
        for (index, item) in items.enumerated() {
            var entry: [String: JSONValue] = ["handle": .string(handles[index]), "kind": .string(item.0.kind.rawValue),
                                              "width": .number(Double(item.0.width)), "height": .number(Double(item.0.height))]
            entry["duration"] = item.0.duration.map(JSONValue.number) ?? .null
            entry["blur"] = item.blur.map(JSONValue.string) ?? .null
            entry["filename"] = item.filename.map(JSONValue.string) ?? .null
            if let drawing = item.0.drawing?.encoded { entry["drawing"] = .string(drawing) }
            media.append(.object(entry))
        }
        if !attachments.isEmpty {
            // Voice messages and files go in the same message, after the photos and videos.
            let id = try await sendFiles(chatId, text: text, attachments: attachments, before: media, replyTo: replyTo,
                                         messageId: messageId, onSubmit: onSubmit, progress: progress)
            queue.consumed(prepared.map(\.id))
            return id
        }
        onSubmit()
        let sent = try await call("chat_send_media", [
            "id": .string(chatId), "text": .string(text), "media": .array(media),
            "message_id": messageId.map(JSONValue.string) ?? .null,
            "expiry": expiry?.wire ?? .null, "reply_to": replyTo.map(JSONValue.string) ?? .null,
        ])
        queue.consumed(prepared.map(\.id))
        if let index = chats.firstIndex(where: { $0.id == chatId }) { chats[index].waitingSince = nil }
        try? await readChat(chatId)
        onChange?()
        return sent["id"].text ?? ""
    }

    /// Release queued visual uploads. Submitted media could belong to an accepted message.
    public func discardChatDrafts(_ ids: [String], in chatId: String, submitted: Bool) {
        for id in ids { chatUploads[chatId]?.discard(id, localOnly: submitted) }
    }

    // MARK: Voice messages and files (docs/specs/chat-files.md; web chat-files.ts, real.ts)

    /// Upload voice messages and files as `chat_file` objects (encrypted chunks, resumable, with
    /// progress), then send one message with them after `before` (photos and videos already up).
    func sendFiles(_ chatId: String, text: String, attachments: [ChatFileUpload], before: [JSONValue], replyTo: String? = nil,
                   messageId: String?, onSubmit: @MainActor () -> Void,
                   progress: @escaping @MainActor (Int, Int) -> Void) async throws -> String {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        var media = before
        var handles: [String] = []
        var submitted = false
        var sentSuccessfully = false
        defer {
            if !sentSuccessfully, !handles.isEmpty {
                Task {
                    for handle in handles {
                        _ = try? await call(submitted ? "media_forget" : "media_discard", ["handle": .string(handle)])
                    }
                }
            }
        }
        let total = attachments.reduce(0) { $0 + ChatFilesLogic.chunks($1.data.count) }
        var finished = 0
        for item in attachments {
            try Task.checkCancellation()
            try ChatFilesLogic.check(item)
            let begun = try await call("media_begin", ["chat": .string(chatId), "file": .bool(true),
                                                        "filename": .string(item.filename), "mime": .string(item.mime)], bytes: item.data)
            guard let handle = begun["handle"].text else { throw CoreError("unknown_media") }
            handles.append(handle)
            if let thumbnail = item.thumbnail {
                _ = try await call("media_preview", ["handle": .string(handle)], bytes: thumbnail)
            }
            var done = 0
            var attempts = 0
            while true {
                try Task.checkCancellation()
                do {
                    let part = try await call("media_upload_part", ["handle": .string(handle), "first": .number(Double(done)), "count": .number(2)])
                    done = part["done"].int ?? done
                    progress(finished + done, total)
                    if part["complete"].bool == true { break }
                    attempts = 0
                } catch where attempts < 3 {
                    // Resumes where the server left off.
                    attempts += 1
                    try await Task.sleep(nanoseconds: UInt64(attempts) * 700_000_000)
                }
            }
            finished += ChatFilesLogic.chunks(item.data.count)
            media.append(item.json(handle: handle))
        }
        try Task.checkCancellation()
        submitted = true
        onSubmit()
        let sent = try await call("chat_send_media", [
            "id": .string(chatId), "text": .string(text), "media": .array(media),
            "message_id": messageId.map(JSONValue.string) ?? .null,
            "reply_to": replyTo.map(JSONValue.string) ?? .null,
        ])
        sentSuccessfully = true
        if let index = chats.firstIndex(where: { $0.id == chatId }) { chats[index].waitingSince = nil }
        try? await readChat(chatId)
        onChange?()
        return sent["id"].text ?? ""
    }

    /// Strength validation uses the same local Rust policy as the browser.
    public func newPasswordProblem(_ password: String) async throws -> String? {
        switch try await call("password_problem", ["password": .string(password)]).text {
        case "password_too_short": L10n.Onboarding.passwordStrengthShort
        case "password_too_long": L10n.Onboarding.passwordStrengthLong
        case "password_too_common": L10n.Onboarding.passwordStrengthCommon
        default: nil
        }
    }

    /// This account's transcripts of a chat: `"<message id>/<index>" → text` (docs/specs/chat-files.md).
    public func transcripts(_ chatId: String) async throws -> [String: String] {
        try await savedTranscripts(chatId).mapValues(\.text)
    }
    /// This account's saved transcripts of a chat with their language and `rough` mark.
    public func savedTranscripts(_ chatId: String) async throws -> [String: VoiceTranscript] {
        let all = try await call("chat_transcripts", ["id": .string(chatId)])
        var out: [String: VoiceTranscript] = [:]
        for (key, value) in all.object ?? [:] {
            guard let text = value["text"].text else { continue }
            out[key] = VoiceTranscript(text: text, lang: value["language"].text, rough: value["rough"] == .bool(true) ? true : nil)
        }
        return out
    }
    /// Publishes an on-device transcript encrypted to this chat’s participants.
    public func saveTranscript(_ chatId: String, message: String, index: Int, text: String, language: String?) async throws {
        _ = try await call("chat_transcript_save", ["id": .string(chatId), "message": .string(message), "index": .number(Double(index)),
                                                    "text": .string(text), "language": language.map(JSONValue.string) ?? .null])
        try await readChat(chatId)
    }

    /// One size of a received photo or video, decrypted (`410` once expired).
    public func chatMedia(_ chatId: String, message: String, index: Int, part: ChatMediaLogic.Part) async throws -> Data {
        try await client.chatMedia(chat: chatId, message: message, index: index, part: part.rawValue)
    }

    // MARK: Group chats (docs/specs/group-chats.md; web real.ts `realGroups`)

    /// Creating groups is for accounts; guests join groups they are added to.
    public var canCreateGroups: Bool { phase == .signedIn }

    private func coreIds(_ ids: [String]) -> JSONValue {
        .array(ids.map { .string($0.hasPrefix(LiveMirror.personPrefix) ? String($0.dropFirst(LiveMirror.personPrefix.count)) : $0) })
    }
    private func coreId(_ id: String) -> JSONValue {
        .string(id.hasPrefix(LiveMirror.personPrefix) ? String(id.dropFirst(LiveMirror.personPrefix.count)) : id)
    }
    /// After a change: the group's details and its newest messages (system lines).
    func refreshGroup(_ id: String) async throws {
        await applyChat(id, try await call("group_info", ["id": .string(id)]))
        try await readChat(id)
        onChange?()
    }

    /// The guidelines check of a name; returns the normalized name.
    public func checkGroupName(_ name: String) async throws -> String {
        try await call("group_name_check", ["name": .string(name)])["name"].text ?? GroupChats.normalize(name)
    }

    /// Creates a group (the name and the optional photo are checked first) and returns its id.
    public func createGroup(name: String, personIds: [String], photo: PreparedProfilePhoto? = nil) async throws -> String {
        guard phase == .signedIn else { throw CoreError("403: account_required") }
        var args: [String: JSONValue] = ["name": .string(name), "members": coreIds(personIds)]
        if let photo { try await addGroupPhoto(photo, to: &args) }
        let created = try await call("group_create", .object(args), bytes: photo?.large)
        guard let id = created["id"].text else { throw CoreError("invalid_chat") }
        try await refreshGroup(id)
        return id
    }

    public func createCommunity(_ details: JSONValue, photo: PreparedProfilePhoto?) async throws -> String {
        guard canCreateGroups else { throw CoreError("403: account_required") }
        var args: [String: JSONValue] = ["details": details]
        if let photo { try await addGroupPhoto(photo, to: &args) }
        let created = try await call("community_create_with_general", .object(args), bytes: photo?.large)
        guard let id = created["id"].text, let channel = created["channel_id"].text else {
            throw CoreError("invalid_chat")
        }
        try await refreshGroup(channel)
        return id
    }

    public func spaceCommunities(_ space: String, manage: Bool) async throws -> [JSONValue] {
        let response = try await call(manage ? "space_community_links" : "space_communities", ["space": .string(space)])
        return response["communities"].array ?? []
    }

    public func changeCommunityLink(_ id: String, at space: String, approve: Bool) async throws {
        if approve {
            try await call("space_community_approve", ["space": .string(space), "id": .string(id)])
        } else {
            try await call("community_space_link", ["space": .string(space), "id": .string(id), "remove": true])
        }
    }

    public func communityDetail(_ id: String) async throws -> JSONValue {
        try await call("community_get", ["id": .string(id)])
    }

    public func joinCommunity(_ id: String, answers: [String], cloudReviewVersion: Int? = nil) async throws {
        try await call("community_join", ["id": .string(id), "answers": .array(answers.map(JSONValue.string)),
                                           "cloud_review_version": cloudReviewVersion.map { .number(Double($0)) } ?? .null])
    }

    public func setCommunityModeration(_ id: String, tier: CommunityReviewTier, scope: CommunityReviewScope?,
                                       rules: String, version: Int) async throws {
        let policy: JSONValue = ["tier": .string(tier.rawValue), "scope": scope.map { .string($0.rawValue) } ?? .null,
                                 "rules": .string(rules), "version": .number(Double(version))]
        try await call("community_review_policy", ["id": .string(id), "policy": policy])
        _ = try await refreshChats()
    }

    public func acknowledgeCommunityModeration(_ id: String, version: Int) async throws {
        try await call("community_review_acknowledge", ["id": .string(id), "version": .number(Double(version))])
        _ = try await refreshChats()
    }

    public func setCommunityHidden(_ id: String, hidden: Bool) async throws {
        try await call("community_set_hidden", ["id": .string(id), "hidden": .bool(hidden)])
    }

    public func joinedCommunities() async throws -> [JSONValue] {
        let response = try await call("communities_mine")
        return (response["communities"].array ?? []).filter { $0["state"].text == "active" }
    }

    public func communityRequests(_ id: String) async throws -> [JSONValue] {
        let response = try await call("community_requests", ["id": .string(id)])
        return response["requests"].array ?? []
    }

    public func decideCommunityRequest(_ id: String, request: String, approve: Bool) async throws {
        try await call(approve ? "community_approve" : "community_decline", ["id": .string(id), "request": .string(request)])
    }

    public func setCommunityAdmission(_ id: String, approval: Bool, questions: [String], history: JSONValue) async throws {
        try await call("community_settings", ["id": .string(id), "history_policy": history,
                                             "join_mode": .string(approval ? "approval" : "open"),
                                             "questions": .array(questions.map(JSONValue.string))])
    }

    public func setCommunityHistory(_ id: String, policy: String, current: JSONValue) async throws {
        try await call("community_settings", ["id": .string(id), "history_policy": .string(policy),
                                             "join_mode": current["join_mode"], "questions": current["questions"]])
    }

    public func createCommunityChannel(_ id: String, name: String) async throws {
        let response = try await call("community_channel_create", ["community_id": .string(id), "name": .string(name)])
        guard let channel = response["id"].text else { throw CoreError("invalid_chat") }
        try await refreshGroup(channel)
    }

    public func addToGroup(_ id: String, personIds: [String]) async throws {
        try await call("group_add", ["id": .string(id), "members": coreIds(personIds)])
        try await refreshGroup(id)
    }

    public func removeFromGroup(_ id: String, personId: String) async throws {
        try await call("group_remove", ["id": .string(id), "member": coreId(personId)])
        try await refreshGroup(id)
    }

    public func leaveGroup(_ id: String) async throws {
        leavingGroups.insert(id)
        try await call("group_leave", ["id": .string(id)])
        chats.removeAll { $0.id == id }
        onChange?()
    }

    public func renameGroup(_ id: String, name: String) async throws {
        try await call("group_rename", ["id": .string(id), "name": .string(name)])
        try await refreshGroup(id)
    }

    /// A group photo is checked for nudity on this device (the app's hook, which adds App Attest
    /// proof); the core sends only its digests and the encrypted sizes, never the picture.
    private func addGroupPhoto(_ photo: PreparedProfilePhoto, to args: inout [String: JSONValue]) async throws {
        guard let groupPhotoEvidence else { throw CoreError("503: image_check_unavailable") }
        if let evidence = try await groupPhotoEvidence(photo) { args["evidence"] = evidence }
        args["thumb"] = .string(photo.thumb.base64EncodedString())
    }

    public func setGroupPhoto(_ id: String, photo: PreparedProfilePhoto?) async throws {
        var args: [String: JSONValue] = ["id": .string(id)]
        if let photo { try await addGroupPhoto(photo, to: &args) }
        try await call("group_photo_set", .object(args), bytes: photo?.large)
        try await refreshGroup(id)
    }

    public func setGroupAdmin(_ id: String, personId: String, admin: Bool) async throws {
        try await call("group_role", ["id": .string(id), "member": coreId(personId), "admin": .bool(admin)])
        try await refreshGroup(id)
    }

    /// A sticker from the app's packs: its id and description travel inside the encrypted
    /// message ("Sticker: …" for previews); accounts and guests alike (web real.ts `sendSticker`).
    /// A sticker message: in the chat at once, like a text (LiveSending.swift).
    public func sendSticker(_ sticker: MessageSticker, in chatId: String, messageId: String = LiveSession.newMessageId()) async throws {
        var message = LiveMessage(id: messageId, authorId: "me", sender: username, text: "Sticker: \(sticker.alt)",
                                  createdAt: ChatActions.iso(Date()), attachment: nil)
        message.stickerId = sticker.id
        message.ownSticker = sticker
        try await begin(PendingSend(chatId: chatId, message: message, sticker: sticker))
    }

    /// A part of a received own-pack sticker, decrypted from the message (`main` is its `media`).
    public func chatSticker(_ chatId: String, message: String, part: StickerPart) async throws -> Data {
        try await client.chatSticker(chat: chatId, message: message, part: part == .main ? "media" : part.rawValue)
    }

    /// Sends text, or (accounts only) a file of at most 4 MiB. The message is in the chat before
    /// anything is encrypted or sent ("Sending…"), under the id it is sent with; the server's copy
    /// takes its place. Throws (and the bubble says "Not sent · Retry") when it couldn't be sent.
    public func send(_ text: String, in chatId: String, file: (name: String, bytes: Data)? = nil,
                     replyTo: String? = nil, linkPreview: ChatLinkPreview? = nil, mentions: [ChatMention] = [],
                     pictureReply: PictureReply? = nil, shared: SharedItem? = nil,
                     place: ChatPlace? = nil, messageId: String = LiveSession.newMessageId()) async throws {
        if let file {
            // Guests never reach the core with a file (the server refuses them as well).
            guard phase == .signedIn else { throw CoreError.accountRequired }
            guard file.bytes.count <= Self.attachmentLimit else { throw CoreError("attachment_too_large") }
        }
        var message = LiveMessage(id: messageId, authorId: "me", sender: username, text: text,
                                  createdAt: ChatActions.iso(Date()), attachment: file?.name)
        if replyTo != nil || linkPreview != nil || place != nil {
            var details = ChatMessageDetails()
            details.replyTo = replyTo
            details.linkPreview = linkPreview
            details.place = file == nil ? place : nil
            message.details = details
        }
        // Spaces and events named with "@": only inside the encrypted message (docs/specs/chat-mentions.md).
        let mentions = file == nil ? mentions : []
        if !mentions.isEmpty {
            var details = message.details ?? ChatMessageDetails()
            details.mentions = mentions
            message.details = details
        }
        // A reply to a profile picture: the reference travels inside the encrypted message.
        let pictureReply = file == nil ? pictureReply : nil
        if let pictureReply {
            var details = message.details ?? ChatMessageDetails()
            details.pictureReply = pictureReply
            message.details = details
        }
        // A shared post, event, space or project: only inside the encrypted message
        // (docs/specs/chat-shared-items.md).
        let shared = file == nil ? shared : nil
        if let shared {
            var details = message.details ?? ChatMessageDetails()
            details.shared = shared
            message.details = details
        }
        try await begin(PendingSend(chatId: chatId, message: message, file: file, replyTo: replyTo, linkPreview: linkPreview,
                                    mentions: mentions, pictureReply: pictureReply, shared: shared))
    }

    public func messageAction(_ action: ChatMessageAction, in chatId: String) async throws {
        if case let .react(message, emoji, active) = action {
            try await sendReaction(ReactionIntent(message: message, emoji: emoji, active: active), in: chatId)
            return
        }
        if case .clear = action {
            // "Clear chat" is for everyone in the chat, on all their devices (core op
            // `chat_clear`, docs/specs/chat-clear.md; web real.ts `chats.clear`).
            _ = try await call("chat_clear", ["id": .string(chatId)])
            extraHistory[chatId] = nil
            try await readChat(chatId)
            onChange?()
            return
        }
        _ = try await call("chat_message_action", ["id": .string(chatId), "action": action.wire])
        if case .hide(let ids) = action {
            for id in ids { extraHistory[chatId]?[id] = nil }
        }
        try await readChat(chatId)
        if let id = action.wire["message"].text, extraHistory[chatId]?[id] != nil {
            _ = try? await historyPage(chatId, around: id, limit: 1)
        }
        onChange?()
    }

    private func sendReaction(_ intent: ReactionIntent, in chatId: String) async throws {
        guard let account = status?.accountId else { throw CoreError.accountRequired }
        pendingReactions[chatId, default: []].append(intent)
        let previous = reactionWrites[chatId]?.task
        let task = Task { @MainActor in
            if let previous { _ = try? await previous.value }
            defer {
                pendingReactions[chatId]?.removeAll { $0.id == intent.id }
                if pendingReactions[chatId]?.isEmpty == true { pendingReactions[chatId] = nil }
                if reactionWrites[chatId]?.id == intent.id { reactionWrites[chatId] = nil }
                onChange?()
            }
            try Task.checkCancellation()
            guard status?.accountId == account else { throw CoreError.accountRequired }
            let action = ChatMessageAction.react(intent.message, intent.emoji, intent.active)
            _ = try await call("chat_message_action", ["id": .string(chatId), "action": action.wire])
            try Task.checkCancellation()
            if status?.accountId == account {
                if extraHistory[chatId]?[intent.message] != nil { _ = try? await historyPage(chatId, around: intent.message, limit: 1) }
                try await readChat(chatId)
            }
        }
        reactionWrites[chatId] = (intent.id, task)
        onChange?()
        try await task.value
    }

    public func forwardMessage(_ id: String, from source: String, to destination: String) async throws {
        _ = try await call("chat_forward_message", [
            "id": .string(source), "message": .string(id), "destination": .string(destination),
        ])
        try? await readChat(destination)
        onChange?()
    }

    // MARK: Reminders (docs/specs/chat-reminders.md; web real.ts `reminders`)

    /// Pulls the manual reminders from the encrypted record.
    public func refreshReminders() async throws {
        guard phase == .signedIn else { return }
        applyReminders(try await call("chat_reminders"))
    }

    private func applyReminders(_ record: JSONValue) {
        var next: [String: LiveReminder] = [:]
        for (chat, value) in record.object ?? [:] {
            if let at = value["at"].text, let wake = value["wake"].text { next[chat] = LiveReminder(at: at, wake: wake) }
        }
        if next != reminders {
            reminders = next
            onChange?()
        }
    }

    /// Sets, moves or (nil) cancels a chat's reminder on every device. `done`: it fired, so
    /// reply reminders stay paused until the next reply.
    public func setReminder(_ chatId: String, at: Date?, done: Bool = false) async throws {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        var args: [String: JSONValue] = ["id": .string(chatId), "done": .bool(done)]
        args["at"] = at.map { .string(ChatActions.iso($0)) } ?? .null
        applyReminders(try await call("chat_reminder_set", .object(args)))
    }

    public func loadReplyDelay() async throws {
        guard phase == .signedIn else { return }
        let value = try await call("reply_reminders")["delay_minutes"]
        replyDelay = .some(value.int)
        onChange?()
    }

    /// The reply reminder delay for all the account's devices (nil: off).
    public func setReplyDelay(_ minutes: Int?) async throws {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        try await call("reply_reminders_set", ["delay_minutes": minutes.map { .number(Double($0)) } ?? .null])
        replyDelay = .some(minutes)
        onChange?()
    }

    public func chatFile(chat: String, message: String) async throws -> Data {
        try await client.chatFile(chat: chat, message: message)
    }

    // MARK: Accounts

    public func checkUsername(_ name: String) async throws -> UsernameCheck {
        let result = try await call("username_check", ["username": .string(name)])
        return UsernameCheck(valid: result["valid"].bool ?? false, available: result["available"].bool ?? false,
                             suggestions: (result["suggestions"].array ?? []).compactMap(\.text))
    }

    /// Emails a 6-digit code; returns the verification id for `signUp`.
    public func requestEmailCode(_ email: String) async throws -> String {
        let result = try await call("email_code", ["email": .string(email)])
        guard let id = result["verification_id"].text else { throw CoreError("invalid_verification") }
        return id
    }

    /// Creates the account (a guest upgrades in place and keeps its connections and chats).
    public func signUp(email: String, username name: String, password: String, verificationId: String, code: String, contactDiscovery: Bool = false) async throws {
        await start()
        if phase == .guest {
            let prepared = CoreStatus(try await call("signup_prepare", ["password": .string(password)]))
            if !prepared.anonymous {
                adopt(prepared)
                return
            }
        }
        let next = CoreStatus(try await call("signup", [
            "email": .string(email), "username": .string(name), "password": .string(password),
            "verification_id": .string(verificationId), "code": .string(code.trimmingCharacters(in: .whitespaces)),
            "contact_discovery": .bool(contactDiscovery),
        ]))
        // A new account: the steps after "Create account" (SignupSteps), private photo first.
        if next.signedIn, !next.anonymous, SignupSteps.next(after: .account) == .privateProfile { signupPhotoStep = .private }
        adopt(next)
        setUsername(name)
    }

    /// Password + authenticator code in one step (the core's older `authenticator_login`). The app
    /// uses `passwordLogin` / `passwordLoginCode` (AccountProtection.swift); tests sign in with this.
    public func logIn(email: String, password: String, code: String) async throws {
        await start()
        adopt(CoreStatus(try await call("authenticator_login", [
            "email": .string(email.trimmingCharacters(in: .whitespaces)), "password": .string(password),
            "code": .string(code.trimmingCharacters(in: .whitespaces)),
        ])))
        if isSignedIn { newDeviceSignIn = true }
        _ = try? await refreshChats()
    }

    public func signOut() async throws {
        stopPolling()
        // An unfinished post belongs to this account: drop its uploads first.
        uploads.discardAll()
        try await call("sign_out")
        forgetProfileImages()
        forgetInterests()
        loadedChats = []
        locallyReadChats = []
        extraHistory = [:]
        chatMaintenance = [:]
        queuedSends = [:]
        pendingSends = []
        for task in sendTasks.values { task.cancel() }
        sendTasks = [:]
        for write in reactionWrites.values { write.task.cancel() }
        reactionWrites = [:]
        pendingReactions = [:]
        lastEnrolPass = .distantPast
        people = []
        chats = []
        chatsSynced = false
        chatsFromCache = false
        reminders = [:]
        replyDelay = nil
        lastReminderPull = .distantPast
        feedRevision += 1
        posts = nil
        feedCursor = nil
        postMediaItems = [:]
        connectionQRText = nil
        status = nil
        phase = .signedOut
        onChange?()
    }
}

extension LiveSession {
    public func sendNotificationAction(_ action: NotificationQuickAction) async throws -> Int? {
        let request = action.sendRequest
        return try await call(request.operation, request.arguments)["sequence"].int
    }

    public func markNotificationReplyRead(chat: String, through: Int) async throws {
        _ = try await call("chat_mark_read", ["id": .string(chat), "through": .number(Double(through))])
    }
}
