// The watch's data, the same way as the iOS app (App/AppModel.swift + Core/LiveCore.swift):
// - the sample state from Fixtures/demo.json (`LocalFixtureRepository`, kept on this watch),
// - the live session on the shared Rust core (`LiveSession`): the guest identity (name and
//   terms on first use, no account needed), connection codes, requests, connections, chats and,
//   signed in, posts and events. `LiveMirror` folds it into the state exactly like iOS
//   `mirrorLive`, so sorting (`PeopleDirectory`, `PostCircles`), decryption (in the core) and
//   privacy rules are the iOS ones.
// - `-SHFixtures` (UI tests and screenshots): sample data only, no network, a local guest.
// Signed in, the decrypted state is cached on the watch, sealed with a device-only Keychain key.
// - earlier messages of an open chat come from the iPhone (WatchPhoneHistory, WatchConnectivity),
//   not the server: history lives on the devices (docs/specs/chat-history.md).
import CoreLocation
import CryptoKit
import Foundation
import Security
import SocialHubKit
import ImageIO
import WatchConnectivity

/// The public events and community spaces of the last visit, shown at once while the network
/// answers (local-first). Public data only, so it stays a plain file; never backed up.
private enum PublicCatalogCache {
    private static func file(_ name: String) -> URL { URL.applicationSupportDirectory.appendingPathComponent("socialhub-watch-\(name).json") }
    static func read<T: Decodable>(_ name: String, as type: T.Type = T.self) -> T? {
        (try? Data(contentsOf: file(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    static func write<T: Encodable>(_ value: T, name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: file(name).deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file(name), options: .atomic)
        DeviceFiles.excludeFromBackup(file(name).deletingLastPathComponent())
    }
}

private enum EncryptedWatchCache {
    private static let keyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.socialhub.app.watch",
        kSecAttrAccount as String: "local-cache",
    ]
    private static var file: URL { URL.applicationSupportDirectory.appendingPathComponent("socialhub-watch-state.sealed") }

    private static func key(create: Bool) throws -> SymmetricKey {
        var query = keyQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let bytes = item as? Data { return SymmetricKey(data: bytes) }
        guard create, status == errSecItemNotFound else { throw CocoaError(.fileReadNoPermission) }
        let key = SymmetricKey(size: .bits256)
        var record = keyQuery
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        record[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { throw CocoaError(.fileWriteNoPermission) }
        return key
    }

    struct Sealed: Codable { var account: String; var state: DemoState }

    static func read(account: String) -> DemoState? {
        guard let data = try? Data(contentsOf: file), let box = try? AES.GCM.SealedBox(combined: data),
              let key = try? key(create: false), let plain = try? AES.GCM.open(box, using: key),
              let sealed = try? JSONDecoder().decode(Sealed.self, from: plain), sealed.account == account else { return nil }
        return sealed.state
    }

    static func write(_ state: DemoState, account: String) {
        guard let plain = try? JSONEncoder().encode(Sealed(account: account, state: state)),
              let key = try? key(create: true), let boxed = try? AES.GCM.seal(plain, using: key),
              let data = boxed.combined else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
        DeviceFiles.excludeFromBackup(file.deletingLastPathComponent())
    }

    static func clear() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: peopleFile)
        SecItemDelete(keyQuery as CFDictionary)
    }

    // The iPhone's People snapshot (SocialHubKit WatchPeopleSync.swift), sealed with the same key.
    private static var peopleFile: URL { URL.applicationSupportDirectory.appendingPathComponent("socialhub-watch-people.sealed") }

    static func readPeople() -> WatchPeopleSnapshot? {
        guard let data = try? Data(contentsOf: peopleFile), let box = try? AES.GCM.SealedBox(combined: data),
              let key = try? key(create: false), let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return WatchPeopleSnapshot.decoded(plain)
    }

    static func writePeople(_ snapshot: WatchPeopleSnapshot) {
        guard let plain = try? snapshot.encoded(), let key = try? key(create: true),
              let boxed = try? AES.GCM.seal(plain, using: key), let data = boxed.combined else { return }
        try? FileManager.default.createDirectory(at: peopleFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: peopleFile, options: [.atomic, .completeFileProtection])
        DeviceFiles.excludeFromBackup(peopleFile.deletingLastPathComponent())
    }
}

@MainActor
@Observable
final class WatchModel: NSObject, WCSessionDelegate, CLLocationManagerDelegate {
    @ObservationIgnored let voiceOutbox = WatchVoiceOutboxStore()
    @ObservationIgnored private var flushingVoice = false
    @ObservationIgnored private var voiceFlushTask: Task<Void, Never>?
    let fixtures: DemoFixtures
    @ObservationIgnored private let repository: LocalFixtureRepository
    var state: DemoState { didSet { scheduleSave() } }
    let settings = DemoSettings()
    private(set) var live: LiveSession?
    private var publicEvents: [EventItem] = []
    /// Conference sessions this account starred: they are not in its event list, so they are read
    /// one by one (the same private Going and Interested lists as the phone).
    private var joinedSessions: [EventItem] = []
    /// Sample data only (UI tests, screenshots): no network.
    let fixtureMode: Bool
    let testing: Bool
    /// UI tests (`-SHWatchUITest`), readable from views that have no model.
    nonisolated static var testing: Bool { ProcessInfo.processInfo.arguments.contains("-SHWatchUITest") }
    private(set) var circleSeed: String

    // Navigation and list choices (presentation state, like iOS AppModel).
    var tab: WatchTab = .people
    var switcherOpen = false
    /// The open detail screens of the current section.
    var path: [WatchRoute] = []
    /// The full-screen media viewer (posts with a picture or video, the one to start at).
    var viewer: ViewerState?
    var peopleFilters = WatchModel.testing ? PeopleFilterPreferences() : PeopleFilterPreferences.load() {
        didSet { if !testing { peopleFilters.save() } }
    }
    var circleFilter: CircleFilter {
        get { peopleFilters.relation }
        set { peopleFilters.relation = newValue }
    }
    var ownPublicFilterProfile: PeopleFilterProfile?
    var postFilter: PostFilter = .all
    /// Posts filter as on iOS: sort, who shared it with whom, list or grid.
    var postSort: ListSort = .nearby
    var peopleSort: ListSort {
        get { peopleFilters.sort }
        set { peopleFilters.sort = newValue }
    }
    var eventSort: ListSort = .nearby
    var spaceSort: ListSort = .nearby
    var postAudience: PostAudienceFilter = .all
    var postsGrid = UserDefaults.standard.bool(forKey: "watch.postsGrid") {
        didSet { UserDefaults.standard.set(postsGrid, forKey: "watch.postsGrid") }
    }
    var chatFilter = ChatFilter()
    var goingOnly = false
    var savedOnly = false
    var hideAiMedia = UserDefaults.standard.bool(forKey: AiMediaFilter.storageKey)
    var searches: [WatchTab: String] = [:]
    var notice: String?
    /// The UI language in use (docs/i18n.md): the iPhone app's choice when it sent one
    /// (WatchCompanion), else this watch's system language. The root view is rebuilt when it changes.
    private(set) var language = L10n.language

    // Live extras.
    var directory = PublicDirectoryState()
    var imageData: [String: Data] = [:]
    /// Saved voice transcripts by chat, keyed "<message>/<index>".
    var transcripts: [String: [String: VoiceTranscript]] = [:]
    @ObservationIgnored private var imageLoads: Set<String> = []
    /// Chat pictures that could not be fetched (tap to retry) and the order the loaded ones came in.
    var imageFailed: Set<String> = []
    @ObservationIgnored private var chatImageOrder: [String] = []
    private(set) var spaces: [SpaceItem]?
    /// True while the events or spaces list is being fetched and nothing is cached yet, so the
    /// screens show a loading state instead of an empty page.
    private(set) var eventsLoading = true
    private(set) var spacesLoading = true
    private var spacesRefreshed = false
    /// The event you checked in at on this watch (this launch).
    var checkedInEvent: String?
    private(set) var phoneReachable = false
    private(set) var pairing: DevicePairing?
    private(set) var busy = false
    private(set) var ready = false
    private(set) var here: GeoPoint?
    @ObservationIgnored private var location: CLLocationManager?

    /// Fixture mode's guest (live mode keeps it in the core's `LocalProfileStore`).
    private(set) var fixtureGuest: String?
    /// The name-and-terms sheet in fixture mode (live mode uses `live.prompt`).
    var fixturePrompt: ProfileReason?
    @ObservationIgnored private var fixtureWaiting: [CheckedContinuation<Bool, Never>] = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// The sealed chat list (docs/specs/chat-list.md; Core/ChatListVault.swift): shown before the
    /// core opens, saved after each confirmed change.
    @ObservationIgnored private let chatListVault: ChatListVault = WatchModel.testing ? MemoryChatListVault() : SealedChatListVault.standard()
    @ObservationIgnored private var chatListSaved: ChatListSnapshot?
    @ObservationIgnored private var cachedChatAccount: String?
    @ObservationIgnored private var ownIdentityLoaded = false
    @ObservationIgnored private let fallbackPosts: [Post]
    /// The iPhone's People list (sealed on this watch) and where its thumbnails are drawn from.
    @ObservationIgnored private var phonePeople: WatchPeopleSnapshot? {
        didSet {
            for path in phonePictures.values { ProfileImageStore.shared.remove(path) }
            phonePictures = [:]
            for entry in phonePeople?.people ?? [] {
                if let thumb = entry.thumb { phonePictures[entry.person.id] = ProfileImageStore.shared.add(thumb, name: "phone") }
            }
        }
    }
    @ObservationIgnored private var phonePictures: [String: String] = [:]
    /// The first sync of People (connections and the public directory) has finished.
    var peopleSettled = false
    /// People shows a short loading state instead of an empty list (never sample people).
    var peopleLoading: Bool { !fixtureMode && !peopleSettled && peopleEntries.isEmpty }
    @ObservationIgnored private let fallbackEvents: [EventItem]

    override init() {
        let arguments = ProcessInfo.processInfo.arguments
        testing = arguments.contains("-SHWatchUITest")
        fixtureMode = testing || arguments.contains("-SHFixtures")
        let loaded: DemoFixtures
        do { loaded = try DemoFixtures.load(from: .main) } catch { fatalError("Fixtures/demo.json is missing: \(error)") } // i18n-ignore
        fixtures = loaded
        let folder = testing ? nil : URL.applicationSupportDirectory.appendingPathComponent(fixtureMode ? "SocialHubWatchDemo" : "SocialHubWatchLive")
        repository = LocalFixtureRepository(fixtures: loaded, directory: folder)
        var initial = repository.loadState()
        // A guest has no posts of their own yet (the sample person's posts are not theirs; iOS).
        if !fixtureMode { initial.posts.removeAll { $0.authorId == initial.me.id } }
        // Real builds never show sample people, contacts or chats (Marco, 12 Dec 2026): People
        // shows the iPhone's list or a short loading state until the core has synced.
        if !fixtureMode { Self.dropSamples(&initial) }
        fallbackPosts = initial.posts.filter { $0.authorId != initial.me.id }
        fallbackEvents = initial.events
        state = initial
        circleSeed = Self.value("-SHSeed") ?? "watch"
        super.init()
        if let tab = Self.value("-SHTab").flatMap(WatchTab.init(rawValue:)) { self.tab = tab }
        if testing, let name = Self.value("-SHLocalProfile") { fixtureGuest = name }
        // UI tests and screenshots open a screen directly.
        if let route = Self.value("-SHRoute").flatMap(WatchRoute.init(argument:)) { path = [route] }
        if testing, arguments.contains("-SHChatExtras") { Self.seedChatExtras(&state) }
        switcherOpen = arguments.contains("-SHSwitcher")
        if let id = Self.value("-SHViewer") { viewer = ViewerState(start: id) }
    }

    /// Only real accounts' people stay (sample people, contacts and chats come from demo.json).
    static func dropSamples(_ state: inout DemoState) {
        state.people.removeAll { !$0.id.hasPrefix(LiveMirror.personPrefix) }
        state.contacts = []
        state.conversations.removeAll { $0.request == nil && !$0.personIds.allSatisfy { $0.hasPrefix(LiveMirror.personPrefix) } }
    }

    static func value(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    var grouper: ListGrouper { ListGrouper(knownCities: fixtures.knownCities) }
    var publicAPI: URL? { URL(string: Self.apiURL) }
    var signedIn: Bool { live?.isSignedIn == true }

    static var apiURL: String {
        let value = (Bundle.main.object(forInfoDictionaryKey: "SocialHubAPIURL") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return value.hasPrefix("https://") ? value : "https://socialhub-api.glowingkitty.com/api"
    }

    func open(_ next: WatchTab) {
        path = []
        tab = next
        switcherOpen = false
    }

    /// Opens a screen of a section from the switcher (filter, +, cards, share, login).
    /// A new section rebuilds its navigation stack (`.id(tab)`), which would drop a path set in
    /// the same update: the route is pushed once the new stack is there, so it opens with its
    /// back button instead of landing on the section's list.
    func show(_ route: WatchRoute, in next: WatchTab? = nil) {
        switcherOpen = false
        if let next, next != tab {
            tab = next
            path = []
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                self.path = [route]
            }
        } else {
            path = [route]
        }
    }

    /// UI tests: the first chat also gets a call line of each kind, a photo, a video and a voice
    /// message with a transcript (pictures drawn here; no outside media).
    private static func seedChatExtras(_ state: inout DemoState) {
        guard let index = state.conversations.firstIndex(where: { $0.group == nil }) else { return }
        let person = state.conversations[index].personIds.first ?? "lena"
        let folder = URL.temporaryDirectory.appendingPathComponent("watch-test-media")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func picture(_ name: String, hue: CGFloat) -> String? {
            let url = folder.appendingPathComponent("\(name).png")
            let size = 240
            guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            for band in 0..<8 {
                context.setFillColor(CGColor(red: hue, green: CGFloat(band) / 8, blue: 1 - hue, alpha: 1))
                context.fill(CGRect(x: 0, y: band * 30, width: size, height: 30))
            }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
            context.fillEllipse(in: CGRect(x: 70, y: 70, width: 100, height: 100))
            guard let image = context.makeImage(),
                  let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            return CGImageDestinationFinalize(destination) ? url.path : nil
        }
        var photo = ChatMedia(kind: .image, width: 240, height: 240)
        if let path = picture("photo", hue: 0.9) { photo.local = ["thumb": path, "full": path] }
        var video = ChatMedia(kind: .video, width: 240, height: 240, duration: 8)
        if let path = picture("poster", hue: 0.2) { video.local = ["poster": path, "thumb": path] }
        var voice = ChatMedia(kind: .audio, width: 0, height: 0, duration: 7, mime: "audio/mp4")
        voice.waveform = (0..<40).map { 40 + ($0 * 53) % 200 }
        voice.transcript = VoiceTranscript(text: "See you at the garden at six, I’ll bring the seeds.") // i18n-ignore: sample content
        var calls: [Message] = []
        for (i, record) in [CallRecord(media: "audio", outcome: .completed, seconds: 252, outgoing: true),
                            CallRecord(media: "video", outcome: .missed, seconds: 0, outgoing: false),
                            CallRecord(media: "audio", outcome: .cancelled, seconds: 0, outgoing: true)].enumerated() {
            var message = Message(id: "test-call-\(i)", authorId: record.outgoing ? "me" : person, text: "", time: "20:4\(i)")
            message.call = record
            calls.append(message)
        }
        state.conversations[index].messages += calls + [
            Message(id: "test-photo", authorId: person, text: "", time: "20:47", media: [photo]),
            Message(id: "test-video", authorId: "me", text: "", time: "20:48", media: [video]),
            Message(id: "test-voice", authorId: person, text: "", time: "20:49", media: [voice]),
        ]
    }

    // MARK: Start

    func start() async {
        guard !ready else { return }
        ready = true
        // Give the first screen a chance to draw before opening the journal or reaching the network.
        await Task.yield()
        if WCSession.isSupported(), !testing {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        guard !fixtureMode, let bridge = try? FFICore(apiURL: Self.apiURL) else { return }
        let client = CoreClient(apiURL: Self.apiURL, bridge: bridge, journal: FileJournalStore.standard(), masterStore: KeychainMasterKeyStore())
        let session = LiveSession(client: client, profileStore: LocalProfileStore(),
                                  postFiles: PostDraftFiles(directory: URL.temporaryDirectory.appendingPathComponent("watch-drafts")))
        live = session
        // Local-first: the last visit's public events and spaces draw at once; the network refreshes them.
        if publicEvents.isEmpty, let cached: [EventItem] = PublicCatalogCache.read("events") { publicEvents = cached }
        if spaces == nil, let cached: [SpaceItem] = PublicCatalogCache.read("spaces") { spaces = cached }
        if !publicEvents.isEmpty { eventsLoading = false }
        if spaces != nil { spacesLoading = false }
        Task { await refreshPublicEvents() }
        Task { await refreshSpaces() }
        // Listed as "Apple Watch" in Settings → Security (docs/specs/account-security.md).
        session.devicePlatform = .watch
        session.onChange = { [weak self] in self?.mirrorLive() }
        session.onAccountDeleted = { [weak self] in self?.forgetAccount() }
        // The iPhone's People list of the last visit at once (only for the account of the last visit).
        phonePeople = EncryptedWatchCache.readPeople()
        // The chats of the last visit at once, before the core opens (the phone does the same).
        if let plain = chatListVault.load(), let snapshot = ChatListSnapshot.decoded(plain),
           let rows = session.restoreChatList(snapshot, expectedAccount: nil) {
            cachedChatAccount = snapshot.account
            chatListSaved = snapshot
            state.conversations = state.conversations.filter { $0.request != nil } + rows
            mirrorLive()
        }
        await session.start()
        if let cached = cachedChatAccount, session.phase != .starting, session.chatListAccount != cached {
            session.dropCachedChats()
            chatListVault.clear()
            cachedChatAccount = nil
            chatListSaved = nil
        }
        if let account = session.status?.accountId, session.isSignedIn, var cached = EncryptedWatchCache.read(account: account) {
            Self.dropSamples(&cached)
            state = cached
        }
        if session.phase != .starting, let snapshot = phonePeople, snapshot.account != session.status?.accountId {
            phonePeople = nil
        }
        mirrorLive()
        await refresh()
    }

    /// Everything the current section shows, from the core (best effort; offline keeps the copy).
    func refresh() async {
        guard let live else { return }
        do {
            if live.phase != .signedOut {
                // The chat list first (one request): the screen most opened on the watch.
                _ = try await live.refreshChats()
                try await live.refreshConnections()
            }
            if live.isSignedIn {
                try await live.refreshFeed()
                try await live.refreshEvents()
                await refreshJoinedSessions(live)
                if let contacts = try? await live.loadContacts() { state.contacts = contacts }
                await refreshOwnIdentity(live)
            }
            mirrorLive()
        } catch {
            notice = CoreErrors.message(error, fallback: L10n.Watch.offlineSaved)
        }
        await loadDirectory()
        peopleSettled = true
        if !spacesRefreshed { await refreshSpaces() }
        if tab == .events && !signedIn { await refreshPublicEvents() }
    }

    /// Starred sessions that haven't ended (at most 30), marked Going or Interested.
    func refreshJoinedSessions(_ live: LiveSession) async {
        let known = Set((live.events ?? []).map(\.id))
        var found: [EventItem] = []
        for id in live.joinedListings.union(live.interestedEvents).subtracting(known).sorted().prefix(30) {
            guard var event = try? await live.event(id), event.parentEventId != nil, !ItemDates.isOver(event.endsAt) else { continue }
            event.going = live.joinedListings.contains(id)
            event.interested = !event.going && live.interestedEvents.contains(id)
            found.append(event)
        }
        joinedSessions = found
    }

    func refreshPublicEvents() async {
        defer { eventsLoading = false }
        guard live != nil, !signedIn, let url = publicAPI?.appendingPathComponent("public/events"),
              let reply = try? await URLSession.shared.data(from: url),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200,
              let value = try? JSONDecoder().decode(JSONValue.self, from: reply.0),
              !Task.isCancelled, !signedIn else { return }
        let rows = (value["events"].array ?? []) + (value["community_events"].array ?? [])
        publicEvents = rows.compactMap {
            ItemViews.event($0, ownId: nil, hostPerson: nil, publicAPI: publicAPI, person: ItemPerson.init(id:name:))
        }
        PublicCatalogCache.write(publicEvents, name: "events")
    }

    /// The real community listings (the nearest 500 of the catalog to your city, with their
    /// source credits), the same as iOS `refreshSpaces`: the account's core when signed in, else
    /// the public catalog. Fixture spaces never mix in when live.
    func refreshSpaces() async {
        defer { spacesLoading = false }
        guard let live else { return }
        let near = grouper.knownCity(peopleCity) ?? here
        if live.isSignedIn, let list = try? await live.catalogSpaces(near: near) {
            spaces = list
            spacesRefreshed = true
            PublicCatalogCache.write(list, name: "spaces")
        } else if let base = URL(string: Self.apiURL),
                  let url = URL(string: base.appendingPathComponent("public").absoluteString + "/" + SpaceViews.publicPath(near: near)),
                  let reply = try? await URLSession.shared.data(from: url),
                  (reply.1 as? HTTPURLResponse)?.statusCode == 200,
                  let value = try? JSONDecoder().decode(JSONValue.self, from: reply.0) {
            let list = (value["spaces"].array ?? []).compactMap(SpaceViews.item)
            spaces = list
            spacesRefreshed = true
            PublicCatalogCache.write(list, name: "spaces")
        }
    }

    /// Your private name, about and pictures from the account (a paired watch showed the
    /// username and an initial). Once per launch; pairing loads them too (LivePairing).
    private func refreshOwnIdentity(_ live: LiveSession) async {
        guard !ownIdentityLoaded else { return }
        ownIdentityLoaded = true
        await live.refreshOwnInterests()
        if live.isSignedIn { ownPublicFilterProfile = try? await live.publicProfile().filterProfile }
        await live.refreshOwnProfileImages()
    }

    /// iOS `AppModel.mirrorLive`: live people, chats, posts and events into the state.
    func mirrorLive() {
        guard let live else { return }
        if let message = live.notice { live.notice = nil; notice = message }
        var next = state
        LiveMirror.apply(people: live.people, chats: live.chats, openChatId: live.openChatId,
                         reminders: live.isSignedIn ? live.reminders.mapValues(\.at) : nil, to: &next)
        applyPhonePeople(to: &next)
        LiveMirror.apply(posts: live.isSignedIn ? (live.posts ?? []) : nil, fixtures: fallbackPosts, to: &next)
        LiveMirror.apply(events: live.isSignedIn ? (live.events ?? []) : nil, fixtures: fallbackEvents, to: &next)
        for (id, messages) in phoneHistory {
            if let index = next.conversations.firstIndex(where: { $0.id == id }) {
                next.conversations[index].messages = WatchPhoneHistory.merge(next.conversations[index].messages, phone: messages)
            }
        }
        if next != state { state = next }
        saveChatList()
    }

    /// Chats shows a loading state, not "No chats yet.", until a sync confirmed the list.
    var chatListLoading: Bool {
        guard let live else { return false }
        return live.chatListLoading && state.conversations.allSatisfy { $0.request != nil }
    }

    private func saveChatList() {
        guard let live, live.chatsSynced, !live.chatsFromCache,
              var snapshot = live.chatListSnapshot(conversations: state.conversations) else { return }
        snapshot.savedAt = chatListSaved?.savedAt ?? snapshot.savedAt
        guard snapshot != chatListSaved, (try? chatListVault.save(snapshot.encoded())) != nil else { return }
        chatListSaved = snapshot
        cachedChatAccount = snapshot.account
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled else { return }
            if let live, live.isSignedIn, let account = live.status?.accountId {
                EncryptedWatchCache.write(state, account: account)
            }
            try? repository.save(live == nil ? state : LiveMirror.persistable(state))
        }
    }

    // MARK: You

    /// You as the screens show you: the guest's name or the account's private name.
    var me: Person {
        var me = state.me
        if let live {
            me.name = live.isSignedIn ? (live.ownPrivateName ?? live.username) : live.name
            me.handle = live.username
            // Your own picture (private, else public), decrypted by the core (iOS AppModel `me`).
            me.avatar = live.ownAvatar.path ?? ""
            me.avatarAi = live.ownAvatar.ai ? true : nil
            me.verified = nil
            me.interests = live.ownInterests
            me.privateInterests = live.ownPrivateInterests
            me.filterProfile = ownPublicFilterProfile
            me.privateFilterProfile = live.ownPrivateFilterProfile
            me.contacts = nil
        } else if let fixtureGuest {
            me.name = fixtureGuest
        }
        return me
    }

    var hasProfile: Bool { live?.hasProfile ?? (fixtureGuest != nil) }

    /// Name and terms first (iOS `requireLocalProfile`); false when the sheet was closed.
    func requireProfile(_ reason: ProfileReason) async -> Bool {
        if let live {
            do { try await live.ensureGuestIdentity(reason); return true } catch {
                if CoreErrors.code(error) != CoreError.profileRequired.code { notice = CoreErrors.message(error) }
                return false
            }
        }
        if fixtureGuest != nil { return true }
        fixturePrompt = reason
        return await withCheckedContinuation { fixtureWaiting.append($0) }
    }

    func acceptProfile(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let live { live.acceptProfile(name: clean); return }
        fixtureGuest = clean
        fixturePrompt = nil
        let waiting = fixtureWaiting
        fixtureWaiting = []
        waiting.forEach { $0.resume(returning: true) }
    }

    func dismissProfilePrompt() {
        if let live { live.dismissPrompt(); return }
        fixturePrompt = nil
        let waiting = fixtureWaiting
        fixtureWaiting = []
        waiting.forEach { $0.resume(returning: false) }
    }

    // MARK: People (iOS AppModel+People / +Directory)

    var allPeople: [Person] {
        let ids = Set(state.people.map(\.id))
        let edits = Dictionary(state.populationEdits.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        // Sample people only in previews and tests (`-SHFixtures`, UI tests), never in real builds.
        let pool = (DemoFiller.enabled && fixtureMode ? fixtures.population.prefix(settings.nearbyPeople) : [])
            .filter { !ids.contains($0.id) }
            .map { edits[$0.id] ?? $0 }
        return state.people + pool
    }

    var directoryProfiles: [Person] {
        guard let live else { return [] }
        return PublicDirectory.profiles(directory.people, filter: circleFilter, interests: [],
                                        search: searches[.people] ?? "", api: publicAPI, signedIn: live.isSignedIn)
    }

    /// The People cards in the iOS order: your saved contacts and connections, the circles
    /// (Nearby first), real public profiles, then the dummy profiles.
    var peopleEntries: [PeopleEntry] {
        let query = PeopleDirectory.Query(filter: circleFilter, interests: peopleFilterInterests, search: searches[.people] ?? "", sort: peopleSort, filters: peopleFilters.filters)
        let guestPreview = live != nil && !signedIn
        let connections = guestPreview ? state.people.filter { $0.id.hasPrefix(LiveMirror.personPrefix) } : []
        let available = live == nil ? allPeople : allPeople.filter { person in
            if !person.id.hasPrefix(LiveMirror.personPrefix) { return true }
            return !guestPreview && (person.connected || person.following)
        }
        let result = PeopleDirectory.build(available: available, contacts: state.contacts, me: me, query: query,
                                           seed: circleSeed, grouper: grouper, guestPreview: guestPreview,
                                           connections: connections, publicProfiles: directoryProfiles,
                                           publicDistances: PublicDirectory.distances(directory.people, signedIn: signedIn),
                                           events: state.events, spaces: state.spaces, conversations: state.conversations)
        return result.groups.flatMap(\.items)
    }

    var peopleFilterInterests: [String] {
        Interests.ownMatchKeys(me).isEmpty ? [] : peopleFilters.interests
    }

    var peopleFilterCandidates: [Person] { allPeople + directoryProfiles }

    var peoplePublicEditsAllowed: Bool { live?.publicInterestsAllowed ?? true }

    func savePeopleProfile(field: PeopleProfileField, audience: InterestVisibility, profile: PeopleFilterProfile) async throws {
        if let live {
            if audience == .public {
                var latest = ownPublicFilterProfile ?? PeopleFilterProfile()
                latest.copy(field, from: profile)
                ownPublicFilterProfile = try await live.setPublicFilterProfile(latest).filterProfile
            } else {
                try await live.setPrivateFilterField(field, profile: profile)
            }
        } else {
            var latest = (audience == .public ? state.me.filterProfile : state.me.privateFilterProfile) ?? PeopleFilterProfile()
            latest.copy(field, from: profile)
            if audience == .public { state.me.filterProfile = latest }
            else { state.me.privateFilterProfile = latest }
        }
    }

    func savePeopleInterests(_ list: [OwnInterest]) async throws {
        if let live {
            try await live.saveInterests(list)
        } else {
            let values = Interests.split(list)
            state.me.interests = values.interests
            state.me.privateInterests = values.privateInterests
        }
    }

    var peopleCity: String { PeopleDirectory.context(for: state.me).city }

    func person(_ id: String) -> Person? {
        if id == "me" || id == state.me.id { return me }
        if let contactId = ContactBook.contactId(fromCard: id), let contact = state.contacts.first(where: { $0.id == contactId }) {
            return PeopleDirectory.contactPerson(contact)
        }
        return state.people.first { $0.id == id }
            ?? (fixtureMode ? fixtures.population.first { $0.id == id } : nil)
            ?? directoryProfiles.first { $0.id == id }
    }

    func contact(_ id: String) -> SavedContact? {
        let contactId = ContactBook.contactId(fromCard: id) ?? id
        return state.contacts.first { $0.id == contactId }
    }

    func isFiller(_ person: Person) -> Bool { live != nil && DemoFiller.isDemoFiller(person) }

    func loadDirectory() async {
        guard let live else { return }
        let near = PublicDirectory.near(ownCityPoint: nil, contextCity: peopleCity, grouper: grouper)
        if directory.near != near || !directory.loaded { directory = PublicDirectoryState(near: near) }
        for page in 0..<3 {
            guard let offset = directory.begin(refresh: page == 0) else { return }
            do {
                let result: DirectoryPage
                if live.isSignedIn {
                    result = try await live.directory(near: near, offset: offset)
                } else if let api = publicAPI {
                    let (data, _) = try await URLSession.shared.data(from: PublicDirectory.peopleURL(api: api, near: near, offset: offset))
                    result = try PublicDirectory.decodePage(data)
                } else { return }
                directory.apply(result, offset: offset)
                if result.nextOffset == nil { return }
            } catch {
                directory.fail()
                return
            }
        }
    }

    func toggleFollow(_ id: String) {
        guard let index = state.people.firstIndex(where: { $0.id == id }) else {
            if let person = person(id) {
                var copy = person
                copy.following = true
                state.people.append(copy)
            }
            return
        }
        state.people[index].following.toggle()
    }

    /// The incoming connection requests (People's request cards).
    var requests: [PendingRequest] { live?.incoming ?? [] }

    func answer(_ request: PendingRequest, accept: Bool) async {
        guard let live else { return }
        do {
            if accept { try await live.acceptRequest(request.id) } else { try await live.declineRequest(request.id) }
            mirrorLive()
        } catch { notice = CoreErrors.message(error) }
    }

    // MARK: Contacts (iOS AppModel+AddContact)

    func searchSocialHub(_ text: String) -> [Person] {
        ContactInputClassifier.searchSocialHub(text, people: allPeople + directoryProfiles)
    }

    @discardableResult
    func saveContact(_ draft: ContactDraft) async -> SavedContact? {
        guard await requireProfile(.contact) else { return nil }
        if let live {
            do {
                let saved = try await live.saveContact(draft, id: nil, existing: nil, photo: nil, removePhoto: false)
                state.contacts.removeAll { $0.id == saved.id }
                state.contacts.insert(saved, at: 0)
                return saved
            } catch {
                notice = CoreErrors.message(error, fallback: L10n.Watch.contactSaveFailed)
                return nil
            }
        }
        var contacts = state.contacts
        let saved = ContactBook.save(draft, in: &contacts)
        state.contacts = contacts
        return saved
    }

    // MARK: Posts (iOS AppModel+Posts)

    func isFiller(post: Post) -> Bool { live != nil && post.live != true && fixtures.posts.contains { $0.id == post.id } }

    /// The Posts list as iOS shows it: "Your latest post" (one compact row), then everyone
    /// else's posts in the widening circles ("Posts from close friends nearby · Berlin", …),
    /// sample filler last.
    var feedSections: (latest: Post?, groups: [ListGroup<Post>]) {
        let fillerShown = postFilter == .all || postFilter == .discover
        let blocked = Set(PrivatePrefs.shared.stringArray(forKey: BlockedPeople.storageKey) ?? [])
        let visible = PostCircles.visiblePosts(state.posts.filter {
            !blocked.contains($0.authorId) && (fillerShown || !isFiller(post: $0))
        }, people: state.people, me: state.me, filter: postFilter, audience: postAudience, search: searches[.posts] ?? "")
        let latest = PostCircles.latestOwnPost(in: visible, userID: state.me.id)
        let others = AiMediaFilter.split(visible.filter { $0.authorId != state.me.id }, hide: hideAiMedia).kept
        let groups = DemoFiller.trailing(others, isFiller: { self.isFiller(post: $0) }) { list, _ in
            PostCircles.listGroups(list, sort: self.postSort, me: self.state.me, authorOf: { self.person($0) }, grouper: self.grouper)
        }
        return (latest, groups.filter { !$0.items.isEmpty })
    }

    /// The same posts in one list (the full-screen viewer pages through it).
    var feed: [Post] {
        let sections = feedSections
        return (sections.latest.map { [$0] } ?? []) + sections.groups.flatMap(\.items)
    }

    func posts(by authorId: String) -> [Post] {
        state.posts.filter { $0.authorId == authorId }
    }

    func post(_ id: String) -> Post? { state.posts.first { $0.id == id } }

    func toggleLike(_ id: String) {
        guard let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        let liked = !state.posts[index].liked
        state.posts[index].liked = liked
        state.posts[index].likes = max(0, state.posts[index].likes + (liked ? 1 : -1))
        guard let live, state.posts[index].live == true else { return }
        Task {
            do { try await live.likePost(id, like: liked) } catch { notice = CoreErrors.message(error) }
        }
    }

    /// A comment by dictation, Scribble or the keyboard. Sample posts keep it on this watch.
    func comment(_ text: String, on id: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        let post = state.posts[index]
        if let live, post.live == true {
            do {
                _ = try await live.reply(to: id, audience: post.audience, text: clean)
                let replies = try await live.replies(id)
                if let at = state.posts.firstIndex(where: { $0.id == id }) { state.posts[at].comments = replies }
            } catch { notice = CoreErrors.message(error, fallback: L10n.Watch.commentFailed) }
            return
        }
        guard await requireProfile(.chat) else { return }
        state.posts[index].comments.append(Comment(id: UUID().uuidString, author: me.name, text: clean, authorId: "me"))
    }

    func loadComments(_ id: String) async {
        guard let live, post(id)?.live == true, let replies = try? await live.replies(id),
              let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        state.posts[index].comments = replies
    }

    func publish(_ text: String, audience: String) async -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if let live {
            guard live.isSignedIn else {
                notice = CoreErrors.message(CoreError.accountRequired)
                return false
            }
            do {
                _ = try await live.publishPost(text: clean, audience: audience, location: nil, media: [])
                try? await live.refreshFeed()
                mirrorLive()
                return true
            } catch {
                notice = CoreErrors.message(error, fallback: L10n.Watch.postShareFailed)
                return false
            }
        }
        // Post has no public memberwise init: a sample post's shape with every field replaced.
        guard var post = fixtures.posts.first else { return false }
        post.id = "watch-\(UUID().uuidString)" // i18n-ignore
        post.authorId = state.me.id
        post.text = clean
        post.time = L10n.Watch.justNow
        post.createdAt = Date()
        post.audience = audience
        post.image = nil; post.imageAlt = nil; post.video = nil; post.mediaLayout = nil; post.ai = nil
        post.liked = false; post.likes = 0; post.comments = []; post.location = nil; post.attachments = nil
        post.status = nil; post.moderationReason = nil; post.live = nil; post.aiMedia = nil; post.mediaCount = nil
        state.posts.insert(post, at: 0)
        return true
    }

    /// The commenters' pictures under a post (first three, distinct).
    func commenters(_ post: Post) -> [Person?] {
        var seen = Set<String>()
        return post.comments.compactMap { comment -> Person?? in
            let id = PostCircles.commenterId(comment, me: state.me)
            guard seen.insert(id).inserted else { return nil }
            return .some(person(id) ?? Person.placeholder(comment.author))
        }
    }

    /// Live pictures by path: post and event media "post-media:<id>/<index>" (decrypted by the
    /// core, the card size iOS loads), and profile pictures "profile-image:…" (yours and your
    /// connections', from the core's picture store).
    func loadImage(_ path: String, retry: Bool = false) async {
        if retry { imageFailed.remove(path) }
        guard imageData[path] == nil, !imageLoads.contains(path) else { return }
        if path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) {
            imageData[path] = try? Data(contentsOf: URL(fileURLWithPath: path))
            return
        }
        if ProfileImageStore.isPath(path) {
            if let data = ProfileImageStore.shared.data(path) { imageData[path] = data }
            return
        }
        if path.hasPrefix("chat-media:"), let live {
            let parts = path.dropFirst("chat-media:".count).split(separator: "|").map(String.init)
            guard parts.count == 4, let index = Int(parts[2]), let part = ChatMediaLogic.Part(rawValue: parts[3]) else { return }
            imageLoads.insert(path)
            defer { imageLoads.remove(path) }
            // The wanted size, then the next larger ones (a part the sender did not make, or one that
            // fails once); three tries a second apart before the tile says "tap to retry".
            let order: [ChatMediaLogic.Part] = part == .thumb ? [.thumb, .feed, .full] : part == .full ? [.full, .feed, .thumb] : [part, .full]
            for attempt in 0..<3 where !Task.isCancelled {
                for candidate in order {
                    if let data = try? await live.chatMedia(parts[0], message: parts[1], index: index, part: candidate), !data.isEmpty {
                        imageFailed.remove(path)
                        store(data, for: path)
                        return
                    }
                }
                if attempt < 2 { try? await Task.sleep(for: .seconds(1)) }
            }
            if imageData[path] == nil, !Task.isCancelled { imageFailed.insert(path) }
            return
        }
        guard path.hasPrefix("post-media:"), let live else { return }
        imageLoads.insert(path)
        defer { imageLoads.remove(path) }
        let parts = path.dropFirst("post-media:".count).split(separator: "/")
        guard parts.count == 2, let index = Int(parts[1]) else { return }
        let id = String(parts[0])
        let items = live.postMediaItems[id] ?? []
        let plan = items.indices.contains(index) ? LivePostMediaPlan.card(items[index]) : [.thumb]
        for part in plan.reversed() {
            if let data = try? await live.postMedia(post: id, index: index, part: part) { imageData[path] = data; return }
        }
    }

    /// Keeps at most 40 decrypted chat pictures in memory (the oldest go first; they fetch again).
    private func store(_ data: Data, for path: String) {
        imageData[path] = data
        chatImageOrder.removeAll { $0 == path }
        chatImageOrder.append(path)
        while chatImageOrder.count > 40 { imageData[chatImageOrder.removeFirst()] = nil }
    }

    /// A chat photo or video size: a file on this watch (just sent, or demo), else the core's
    /// decrypted copy ("chat-media:<chat>|<message>|<index>|<part>").
    func chatMediaPath(chatId: String, message: Message, index: Int, part: ChatMediaLogic.Part) -> String? {
        guard let media = message.media, media.indices.contains(index) else { return nil }
        let item = media[index]
        let keys = part == .full ? ["full", "feed", "thumb"] : [part.rawValue, "poster", "thumb", "feed", "full"]
        for key in keys {
            if let path = item.local?[key], item.kind == .image || key == "poster" || key == "thumb",
               FileManager.default.fileExists(atPath: path) { return path }
        }
        guard live != nil else { return nil }
        let wanted: ChatMediaLogic.Part = item.kind == .video ? (part == .full ? .poster : .thumb) : part
        return "chat-media:\(chatId)|\(message.id)|\(index)|\(wanted.rawValue)" // i18n-ignore
    }

    /// A chat video as a file AVPlayer can play (decrypted by the core into the temporary folder).
    func chatVideoURL(chatId: String, message: Message, index: Int) async -> URL? {
        if let path = message.media?.indices.contains(index) == true ? message.media?[index].local?["full"] : nil,
           FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        guard let live, let data = try? await live.chatMedia(chatId, message: message.id, index: index, part: .full) else { return nil }
        let url = URL.temporaryDirectory.appendingPathComponent("watch-chat-video-\(message.id)-\(index).mp4")
        do { try PrivateTemporaryFiles.write(data, to: url); return url } catch { return nil }
    }

    /// Removes a decrypted chat video copy after playback (never a fixture file).
    func removeChatVideoCopy(_ url: URL?) {
        guard let url, url.lastPathComponent.hasPrefix("watch-chat-video-") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Saved voice transcripts per chat (this account's, end-to-end encrypted; iOS TranscriptStore).
    func loadTranscripts(_ chatId: String) async {
        guard let live, live.isSignedIn, let saved = try? await live.savedTranscripts(chatId) else { return }
        transcripts[chatId] = saved
    }

    /// A live event's cover ("post-media:<event>/0"), else its picture path (fixtures).
    func eventImage(_ event: EventItem) -> String? {
        if event.live == true, event.cover != nil { return "post-media:\(event.id)/0" } // i18n-ignore
        let path = event.cover ?? event.image
        return path.isEmpty ? nil : path
    }

    /// The square picture of a post: a sample photo, or the live post's first picture.
    func mediaPath(_ post: Post) -> String? {
        if post.live == true { return (post.attachments?.isEmpty == false || (post.mediaCount ?? 0) > 0) ? "post-media:\(post.id)/0" : nil } // i18n-ignore
        return post.image
    }

    // MARK: Sharing a post, event or space

    private var shareOrigin: String { live != nil ? ShareLinks.liveOrigin : ShareLinks.demoOrigin }

    /// What Share may show for an item (the same audience rules as the iPhone panels).
    func shareOutcome(kind: String, id: String) -> WatchShareOutcome {
        switch kind {
        case "post":
            guard let post = post(id) else { return .withheld(.onlyAuthor) }
            return WatchShare.post(post, own: post.authorId == state.me.id || post.authorId == "me", origin: shareOrigin)
        case "event":
            return WatchShare.gathering(kind: kind, id: id, audience: state.events.first { $0.id == id }?.audience, origin: shareOrigin)
        default:
            return WatchShare.gathering(kind: kind, id: id, audience: nil, origin: shareOrigin)
        }
    }

    /// The key link of one's own met or close-friends post (made by the core, kept in memory only).
    func keyShareLink(postID: String) async -> String? {
        guard let live, post(postID)?.live == true else { return nil }
        return try? await live.postShareLink(postID)
    }

    /// Every picture of a post, in order (a live post can carry several; the viewer pages through
    /// them before it moves on to the next post).
    func mediaPaths(_ post: Post) -> [String] {
        if post.live == true {
            let count = max(post.attachments?.count ?? 0, post.mediaCount ?? 0)
            return (0..<count).map { "post-media:\(post.id)/\($0)" } // i18n-ignore
        }
        return post.image.map { [$0] } ?? []
    }

    // MARK: Events and spaces (iOS AppModel+Events / +Items)

    func isFiller(event: EventItem) -> Bool { live != nil && event.live != true && fixtures.events.contains { $0.id == event.id } }

    var allEvents: [EventItem] {
        guard live != nil else { return state.events }
        let events = state.events.filter { !$0.id.hasPrefix("watch-") }
        guard !signedIn else {
            let ids = Set(events.map(\.id))
            return events + joinedSessions.filter { !ids.contains($0.id) }
        }
        let sampleIDs = Set(fixtures.events.map(\.id))
        return publicEvents + events.filter { $0.live != true && !sampleIDs.contains($0.id) }
    }

    var events: [EventItem] {
        let list = Gatherings.filterEvents(allEvents, search: searches[.events] ?? "", goingOnly: goingOnly,
                                           hostName: { self.person($0)?.name })
        let groups = DemoFiller.trailing(list, isFiller: { self.isFiller(event: $0) }) { items, _ in
            Gatherings.eventGroups(items, sort: self.eventSort, grouper: self.grouper, here: self.peopleCity,
                                   pointOf: { Gatherings.eventPoint($0, fixtures: self.fixtures) })
        }
        return groups.flatMap(\.items)
    }

    /// The Events list as iPhone and web show it: "My upcoming events" first (the next three you
    /// go to or are interested in, going first, wherever they are), then "Events nearby <city>"
    /// and the other cities, joined events first inside each. Filtered or searched lists have no
    /// "My upcoming" group (iOS `EventsScreen.derived`).
    var eventSections: [ListGroup<EventItem>] {
        let list = Gatherings.filterEvents(allEvents, search: searches[.events] ?? "", goingOnly: goingOnly,
                                           hostName: { self.person($0)?.name })
        let unfiltered = (searches[.events] ?? "").isEmpty && !goingOnly
        let upcoming = unfiltered ? Joined.upcoming(list.filter { !isFiller(event: $0) }) : []
        let shown = Array(upcoming.prefix(Joined.upcomingShown))
        let mine = Set(shown.map(\.id))
        let nearby = list.filter { !mine.contains($0.id) }
        var groups = DemoFiller.trailing(nearby, isFiller: { self.isFiller(event: $0) }) { items, _ in
            Gatherings.eventGroups(eventSort == .nearby ? Joined.joinedFirst(items) : items, sort: eventSort, grouper: self.grouper,
                                   here: self.peopleCity, pointOf: { Gatherings.eventPoint($0, fixtures: self.fixtures) })
        }
        if !shown.isEmpty { groups.insert(ListGroup(key: "mine", heading: ListHeading(title: L10n.Events.myUpcoming), items: shown), at: 0)  } // i18n-ignore: key
        return groups.filter { !$0.items.isEmpty }
    }

    /// The Spaces list in the same city groups as iPhone ("Spaces nearby · Berlin", …).
    var spaceSections: [ListGroup<SpaceItem>] {
        let list = Gatherings.filterSpaces(allSpaces, search: searches[.spaces] ?? "", savedOnly: savedOnly,
                                           hostName: { self.person($0)?.name })
        return Gatherings.spaceGroups(list, sort: spaceSort, grouper: grouper, here: peopleCity,
                                      pointOf: { Gatherings.point($0, fixtures: self.fixtures) }).filter { !$0.items.isEmpty }
    }

    /// Live: only the real catalog (and saved spaces cached on this watch); fixtures: the samples.
    var allSpaces: [SpaceItem] {
        guard live != nil else { return state.spaces }
        let catalog = spaces ?? []
        let ids = Set(catalog.map(\.id))
        let samples = Set(fixtures.spaces.map(\.id))
        let own = state.spaces.filter { !$0.id.hasPrefix("watch-") && !ids.contains($0.id) && !samples.contains($0.id) }
        return own + catalog
    }

    var spaceList: [SpaceItem] {
        let list = Gatherings.filterSpaces(allSpaces, search: searches[.spaces] ?? "", savedOnly: savedOnly,
                                           hostName: { self.person($0)?.name })
        return Gatherings.spaceGroups(list, sort: spaceSort, grouper: grouper, here: peopleCity,
                                      pointOf: { Gatherings.point($0, fixtures: self.fixtures) }).flatMap(\.items)
    }

    func toggleGoing(_ id: String) {
        guard let index = state.events.firstIndex(where: { $0.id == id }) else { return }
        let going = !state.events[index].going
        state.events[index].going = going
        guard let live, state.events[index].live == true else { return }
        Task {
            do { try await live.rsvp(id, status: going ? .going : nil) } catch { notice = CoreErrors.message(error) }
        }
    }

    /// Going, Interested or neither (iPhone `answer`); live answers go to the server.
    func setRsvp(_ id: String, _ status: RsvpStatus?) {
        guard let index = state.events.firstIndex(where: { $0.id == id }) else { return }
        state.events[index].going = status == .going
        state.events[index].interested = status == .interested
        guard let live, state.events[index].live == true else { return }
        Task {
            do { try await live.rsvp(id, status: status) } catch { notice = CoreErrors.message(error) }
        }
    }

    func event(_ id: String) -> EventItem? { allEvents.first { $0.id == id } }
    func space(_ id: String) -> SpaceItem? { allSpaces.first { $0.id == id } }

    /// "I'm here" at an event (its parent for a talk), the same window rule as iPhone.
    func checkIn(_ event: EventItem) async {
        let target = Checkins.target(event, in: allEvents)
        guard Checkins.windowOpen(target, now: Date()) else { notice = L10n.Checkins.closed; return }
        do {
            if let live, signedIn { _ = try await live.checkIn(event: target) }
            checkedInEvent = target.id
            notice = L10n.Checkins.checkedIn(place: target.title)
        } catch {
            notice = CoreErrors.message(error, fallback: (error as? CoreError)?.code == "checkin_closed" ? L10n.Checkins.closed : L10n.Checkins.failed)
        }
    }

    /// Events at a space (iPhone "Events" section of a space): the account's list, else the public catalog.
    func events(at space: String) async -> [EventItem] {
        if let live, signedIn, let list = try? await live.events(at: space) { return list }
        guard let url = publicAPI.flatMap({ URL(string: $0.appendingPathComponent("public").absoluteString + "/events?space=\(space)") }), // i18n-ignore: url
              let reply = try? await URLSession.shared.data(from: url),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200,
              let value = try? JSONDecoder().decode(JSONValue.self, from: reply.0) else {
            return allEvents.filter { $0.spaceId == space && (ItemDates.date($0.endsAt) ?? .distantFuture) > Date() }
        }
        return ((value["events"].array ?? []) + (value["community_events"].array ?? [])).compactMap {
            ItemViews.event($0, ownId: nil, hostPerson: nil, publicAPI: publicAPI, person: ItemPerson.init(id:name:))
        }.sorted { (ItemDates.date($0.startsAt) ?? .distantFuture) < (ItemDates.date($1.startsAt) ?? .distantFuture) }
    }

    /// The communities linked to a space (iPhone "Communities" section): approved links only.
    func communities(of space: String) async -> [SpaceCommunity]? {
        guard let url = publicAPI.flatMap({ URL(string: $0.appendingPathComponent("public").absoluteString + "/spaces/\(space)/communities") }), // i18n-ignore: url
              let reply = try? await URLSession.shared.data(from: url),
              (reply.1 as? HTTPURLResponse)?.statusCode == 200,
              let value = try? JSONDecoder().decode(JSONValue.self, from: reply.0) else { return nil }
        return (value["communities"].array ?? []).compactMap { row in
            guard let id = row["id"].text, let title = row["title"].text, row["approved"].bool ?? true else { return nil }
            return SpaceCommunity(id: id, title: title, description: row["description"].text ?? "", official: row["official"].bool ?? false)
        }
    }

    func toggleSaved(_ id: String) {
        if let index = state.spaces.firstIndex(where: { $0.id == id }) {
            state.spaces[index].saved.toggle()
        } else if var space = spaces?.first(where: { $0.id == id }) {
            space.saved = true
            state.spaces.append(space)
        }
        guard let live, spaces?.contains(where: { $0.id == id }) == true else { return }
        let saved = state.spaces.first { $0.id == id }?.saved ?? false
        Task { try? await live.saveSpace(id, saved: saved) }
    }

    func names(_ ids: [String]) -> [String] { ids.compactMap { person($0)?.name } }

    // MARK: Chats (iOS AppModel+Chats)

    var chats: [Conversation] {
        let listed = RequestChats.listed(state.conversations, openId: live?.openChatId)
        let filtered = ChatList.filter(listed, search: searches[.chats] ?? "", filter: chatFilter,
                                       person: { self.person($0) },
                                       met: { ChatMet.place($0, people: self.state.people, contacts: self.state.contacts) })
        let ordered = ChatActions.listOrder(filtered, archived: false)
        return ChatList.recent(ordered) + ChatList.earlier(ordered)
    }

    func conversation(_ id: String) -> Conversation? { state.conversations.first { $0.id == id } }

    func chatPerson(_ chat: Conversation) -> Person? { chat.personIds.first.flatMap { person($0) } }

    func openChat(_ id: String) {
        state.markRead(id)
        guard let live else { return }
        live.openChatId = id
        Task { try? await live.readChat(id); mirrorLive() }
        Task { await loadPhoneHistory(id) }
    }

    /// Earlier messages of a chat from the iPhone's history (`WatchPhoneHistory`), kept in
    /// memory for this session and merged into the chat on every mirror.
    private var phoneHistory: [String: [WatchChatMessage]] = [:]

    func loadPhoneHistory(_ id: String) async {
        guard phoneReachable, live?.isSignedIn == true, let account = live?.status?.accountId,
              let data = try? JSONEncoder().encode(WatchCommand.history(id, account: account)) else { return }
        let raw = try? await withCheckedThrowingContinuation { (reply: CheckedContinuation<Data, Error>) in
            WCSession.default.sendMessageData(data, replyHandler: { reply.resume(returning: $0) },
                                              errorHandler: { reply.resume(throwing: $0) })
        }
        // An older iPhone app answers with a note, not JSON: nothing to merge.
        guard let raw, let messages = try? JSONDecoder().decode([WatchChatMessage].self, from: raw), !messages.isEmpty else { return }
        phoneHistory[id] = messages
        mirrorLive()
    }

    func closeChat() { live?.openChatId = nil }

    func send(_ text: String, in id: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf8.count <= 4_000 else { return }
        guard await requireProfile(.chat) else { return }
        if let live {
            // In the chat at once; a failure shows "Not sent · Retry" under it (LiveSending.swift).
            try? await live.send(clean, in: id)
            mirrorLive()
            return
        }
        state.sendMessage(ChatMessages.make(text: clean), to: id)
    }

    /// "Not sent · Retry": the same message again.
    func deletePending(_ messageId: String, in chatId: String) async {
        guard let live else { return }
        do {
            if try await live.cancelSend(messageId, in: chatId) == false {
                try await live.messageAction(.hide([messageId]), in: chatId)
            }
            mirrorLive()
        } catch {
            notice = CoreErrors.message(error, fallback: L10n.Watch.messageDeleteFailed)
        }
    }

    func retrySend(_ messageId: String, in chatId: String) async {
        try? await live?.retrySend(messageId)
        mirrorLive()
    }

    func sendSticker(_ sticker: MessageSticker, in id: String) async {
        guard await requireProfile(.chat) else { return }
        if let live {
            try? await live.sendSticker(sticker, in: id)
            mirrorLive()
            return
        }
        state.sendMessage(ChatMessages.make(text: ChatMessages.stickerText(sticker), sticker: sticker), to: id)
    }

    /// A voice message, the iOS way (`sendChatMedia` with one audio attachment): accounts send it
    /// through the core; a live guest gets the same "account needed" note as on iOS; the sample
    /// demo keeps it on this watch.
    func sendVoice(_ upload: ChatFileUpload, in id: String) async {
        guard await requireProfile(.chat) else { return }
        if let live {
            guard live.isSignedIn else {
                notice = CoreErrors.message(CoreError.accountRequired)
                return
            }
            // Offline outbox: kept sealed on this watch, handed to the iPhone for the transcript
            // (Apple's recognition or Voz there), sent as soon as the watch is online.
            voiceOutbox.enqueue(upload, chatId: id)
            await flushVoiceOutbox()
            return
        }
        let folder = URL.temporaryDirectory.appendingPathComponent("watch-chat-media", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try? state.sendDemoMedia([], attachments: [upload], files: PostDraftFiles(directory: folder), caption: "",
                                     to: id, folder: folder)
    }

    // MARK: Voice outbox (kit WatchVoiceOutboxLogic)

    /// Sends the queued voice messages, oldest first, as far as the network allows; what fails
    /// stays queued and is tried again (app active, iPhone answer, reachability, timer).
    func flushVoiceOutbox() async {
        guard let live, live.isSignedIn, !flushingVoice else { return }
        flushingVoice = true
        defer { flushingVoice = false }
        while let entry = voiceOutbox.next() {
            guard let upload = voiceOutbox.upload(for: entry) else { voiceOutbox.remove(entry.id); continue }
            do {
                _ = try await live.sendMedia(entry.chatId, text: "", items: [], files: PostDraftFiles(directory: URL.temporaryDirectory),
                                             attachments: [upload]) { _, _ in }
                voiceOutbox.remove(entry.id)
                mirrorLive()
            } catch {
                voiceOutbox.markAttempt(entry.id)
                break
            }
        }
        scheduleVoiceFlush()
    }

    private func scheduleVoiceFlush() {
        voiceFlushTask?.cancel()
        guard !voiceOutbox.entries.isEmpty else { return }
        // Waiting out the iPhone's transcript, or retrying after a failed send.
        let delay = voiceOutbox.nextWake() ?? 20
        voiceFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.flushVoiceOutbox()
        }
    }

    func voiceTranscriptArrived(id: String, text: String?, language: String?) {
        voiceOutbox.answer(id: id, text: text, language: language)
        Task { await flushVoiceOutbox() }
    }

    func startChat(with personId: String) async -> String? {
        guard await requireProfile(.chat) else { return nil }
        if let live, personId.hasPrefix(LiveMirror.personPrefix) {
            do {
                let id = try await live.createChat(with: personId)
                _ = try? await live.refreshChats()
                mirrorLive()
                return id
            } catch {
                notice = CoreErrors.message(error)
                return nil
            }
        }
        guard let person = person(personId) else { return nil }
        return state.startChat(with: person)
    }

    /// The "+" chooser's people, in the order web and iOS use (SocialHubKit `ChatCandidates`).
    func chatCandidates(search: String = "") -> [Person] {
        ChatCandidates.order(state.people, chats: state.conversations, search: search, live: live != nil, now: Date())
    }

    var canCreateGroups: Bool { live?.canCreateGroups ?? true }

    /// People you've met who could be in a group (iOS `groupCandidates`).
    func groupCandidates(search: String = "") -> [Person] {
        GroupChats.candidates(state.people, search: search, liveOnly: live != nil)
    }

    func createGroup(name: String, personIds: [String]) async -> String? {
        do {
            if let live {
                let id = try await live.createGroup(name: name, personIds: personIds)
                mirrorLive()
                return id
            }
            return try state.createGroup(name: name, personIds: personIds)
        } catch {
            notice = CoreErrors.message(error, fallback: L10n.Watch.groupCreateFailed)
            return nil
        }
    }

    // MARK: Share (iOS ShareProfileScreen)

    var sharePreset: SharePreset? {
        state.sharePresets.first { $0.id == state.activeSharePreset } ?? state.sharePresets.first
    }

    /// The text in your QR code: the rotating, server-signed connection link (live), or the
    /// sample profile link (fixtures), the same as iOS.
    var shareLink: String {
        if let live { return live.connectionQRText ?? "" }
        return ProfileShare.url(personId: "me", palette: settings.palette, preset: sharePreset)
    }

    func runConnectionCodes() async {
        guard let live, ready else { return }
        // Accounts make codes at once (iOS); a guest first picks a name.
        if !live.isSignedIn { guard await requireProfile(.share) else { return } }
        await live.runConnectionCodes()
    }

    var shareMethods: [ShareContactMethod] {
        live == nil ? ProfileShare.contactMethods(for: state.me, preset: sharePreset) : []
    }

    func toggleShareChannel(_ channel: String) {
        guard let index = state.sharePresets.firstIndex(where: { $0.id == sharePreset?.id }) else { return }
        if let at = state.sharePresets[index].channels.firstIndex(of: channel) {
            state.sharePresets[index].channels.remove(at: at)
        } else {
            state.sharePresets[index].channels.append(channel)
        }
    }

    // MARK: Search (all sections)

    struct SearchHit: Identifiable, Hashable {
        enum Kind: String { case person, post, event, space, chat }
        var kind: Kind
        var id: String
        var title: String
        var detail: String
    }

    func search(_ text: String) -> [SearchHit] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        var hits: [SearchHit] = []
        hits += allPeople.filter { SearchText.matches(query, $0.name, $0.handle, $0.location) }.prefix(6)
            .map { SearchHit(kind: .person, id: $0.id, title: $0.name, detail: $0.location) }
        hits += state.posts.filter { SearchText.matches(query, $0.text, $0.location?.label) }.prefix(6)
            .map { SearchHit(kind: .post, id: $0.id, title: person($0.authorId)?.name ?? L10n.Watch.postFallback, detail: $0.text) }
        hits += allEvents.filter { SearchText.matches(query, $0.title, $0.venue, $0.description) }.prefix(6)
            .map { SearchHit(kind: .event, id: $0.id, title: $0.title, detail: "\($0.date) · \($0.time)") } // i18n-ignore: event data
        hits += allSpaces.filter { SearchText.matches(query, $0.title, $0.address, $0.description) }.prefix(6)
            .map { SearchHit(kind: .space, id: $0.id, title: $0.title, detail: $0.address) }
        hits += state.conversations.filter { SearchText.matches(query, $0.title, MessageSummaries.lastVisible($0.messages)?.text) }.prefix(6)
            .map { SearchHit(kind: .chat, id: $0.id, title: $0.title, detail: ChatList.preview($0)) }
        return hits
    }

    // MARK: Location (where you met, nearby)

    func requestLocation() {
        // UI tests use the sample city; a permission alert would cover the screens.
        guard !testing else { return }
        let manager = location ?? CLLocationManager()
        location = manager
        manager.delegate = self
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let allowed = manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
        if allowed { Task { @MainActor in self.location?.requestLocation() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in self.here = GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // MARK: Account: pairing with the iPhone account ("Login"), sign out

    func beginPairing() async {
        guard let live, !busy else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do { pairing = try await live.beginDevicePairing() } catch {
            notice = L10n.Watch.pairStartFailed
        }
    }

    func cancelPairing() { pairing = nil }

    func awaitApproval(_ pair: DevicePairing) async {
        guard let live else { return }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(300)
        while pairing == pair, !Task.isCancelled, clock.now < deadline {
            do {
                if !busy, try await live.devicePairingApproved(), pairing == pair, !Task.isCancelled {
                    try await live.finishDevicePairing()
                    pairing = nil
                    notice = nil
                    mirrorLive()
                    await refresh()
                    return
                }
            } catch let error as CoreError where error.raw.hasPrefix("404:") {
                break
            } catch {
                if !Task.isCancelled { notice = L10n.Watch.reconnecting }
            }
            try? await Task.sleep(for: .seconds(3))
        }
        if pairing == pair, !Task.isCancelled {
            pairing = nil
            notice = L10n.Watch.codeExpired
        }
    }

    func signOut() async {
        guard let live else { return }
        do {
            try await live.signOut()
            forgetAccount()
        } catch { notice = L10n.Watch.signOutFailed }
    }

    private func forgetAccount() {
        phoneHistory = [:]
        EncryptedWatchCache.clear()
        chatListVault.clear()
        // Sealed private settings (blocked people, profile) and decrypted temporary copies.
        PrivatePrefs.shared.clear()
        PrivateTemporaryFiles.sweep()
        chatListSaved = nil
        cachedChatAccount = nil
        ownIdentityLoaded = false
        phonePeople = nil
        state = repository.loadState()
        state.posts.removeAll { $0.authorId == state.me.id }
        if !fixtureMode { Self.dropSamples(&state) }
        mirrorLive()
    }

    // MARK: iPhone link

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let reachable = session.isReachable
        let preferences = session.receivedApplicationContext as? [String: String] ?? [:]
        Task { @MainActor in
            self.phoneReachable = reachable
            self.usePhonePreferences(preferences)
        }
    }

    /// The iPhone app's language choice (WatchCompanion's application context; empty: the phone
    /// follows its system language, so this watch follows its own).
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let preferences = applicationContext as? [String: String] ?? [:]
        Task { @MainActor in self.usePhonePreferences(preferences) }
    }

    private func usePhonePreferences(_ preferences: [String: String]) {
        if let code = preferences["language"] {
            L10n.override(code.isEmpty ? nil : code)
            if language != L10n.language { language = L10n.language }
        }
        if let seed = preferences["circleSeed"], !seed.isEmpty { circleSeed = seed }
        if let sort = preferences["posts"].flatMap(ListSort.init(rawValue:)) { postSort = sort }
        if let sort = preferences["events"].flatMap(ListSort.init(rawValue:)) { eventSort = sort }
        if let sort = preferences["spaces"].flatMap(ListSort.init(rawValue:)) { spaceSort = sort }
    }

    /// The iPhone's People snapshot (WatchCompanion.sendPeople): sealed on this watch, shown now.
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?["kind"] as? String == "people", let data = try? Data(contentsOf: file.fileURL),
              let snapshot = WatchPeopleSnapshot.decoded(data) else { return }
        Task { @MainActor in self.usePhonePeople(snapshot) }
    }

    func usePhonePeople(_ snapshot: WatchPeopleSnapshot) {
        if let account = live?.status?.accountId, account != snapshot.account { return }
        EncryptedWatchCache.writePeople(snapshot)
        phonePeople = snapshot
        // The iPhone's People filter and sort, so both lists are in the same order.
        if let filters = snapshot.filters { peopleFilters = filters }
        if live != nil { mirrorLive() } else { applyPhonePeople(to: &state) }
    }

    /// The phone's people before the core has them; its thumbnails where a picture is missing.
    func applyPhonePeople(to next: inout DemoState) {
        guard let snapshot = phonePeople else { return }
        if let account = live?.status?.accountId ?? cachedChatAccount, account != snapshot.account { return }
        next.people = snapshot.merged(into: next.people, pictures: phonePictures,
                                      hasPicture: { ProfileImageStore.shared.data($0) != nil })
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.phoneReachable = reachable
            await self.flushVoiceOutbox()
        }
    }

    /// The iPhone's transcript of a voice message (WatchVoiceHandoff.answer).
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let answer = WatchVoiceHandoff.parseAnswer(userInfo) else { return }
        Task { @MainActor in self.voiceTranscriptArrived(id: answer.id, text: answer.text, language: answer.language) }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }

    func openApprovalOnPhone(_ pair: DevicePairing) async { await phone(.pair(pair.code)) }
    func callOnPhone(_ chatId: String) async { await phone(.callOnPhone(chatId)) }

    private func phone(_ command: WatchCommand) async {
        guard phoneReachable, let data = try? JSONEncoder().encode(command) else { return }
        do {
            let raw = try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Data, Error>) in
                WCSession.default.sendMessageData(data, replyHandler: { reply.resume(returning: $0) },
                                                  errorHandler: { reply.resume(throwing: $0) })
            }
            notice = String(data: raw, encoding: .utf8)
        } catch { notice = L10n.Watch.openPhoneRetry }
    }
}

extension Person {
    /// A commenter without a profile on this watch: their name and a generated picture.
    static func placeholder(_ name: String) -> Person {
        Person.live(id: "name:\(name)", name: name, handle: "")
    }
}

struct SpaceCommunity: Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let official: Bool
}
