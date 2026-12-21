// Protected, on-device Core Spotlight search. Contact results open their profile.
// Web counterpart: none (system search is native-only).
import CoreSpotlight
import ImageIO
import OSLog
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import Intents
#endif

@MainActor
final class SpotlightSearch: NSObject, CSSearchableIndexDelegate {
    static let shared = SpotlightSearch()
    static let preferenceKey = "socialhub-spotlight-search"
    #if os(iOS)
    private let index = CSSearchableIndex(name: "SocialHub", protectionClass: .complete)
    #else
    private let index = CSSearchableIndex(name: "SocialHub")
    #endif
    private static let log = Logger(subsystem: "dev.socialhub.app", category: "spotlight")
    private var indexed: Snapshot?
    private var desired: Snapshot?
    private var writer: Task<Bool, Never>?
    private var retry: Task<Void, Never>?
    private var pendingReindex = false
    private var shortcutSnapshot: Snapshot?
    private var reindexAcknowledgements: [Acknowledgement] = []
    private let donationsAccount = SealedFile(purpose: "spotlight-donations", name: "spotlight-donations.sealed")

    typealias Snapshot = SpotlightSnapshot

    private override init() {
        super.init()
        index.indexDelegate = self
    }

    @discardableResult
    func update(_ snapshot: Snapshot, reindex: Bool = false) -> Task<Bool, Never>? {
        guard CSSearchableIndex.isIndexingAvailable(), !AppLockController.testing else { return nil }
        desired = snapshot
        pendingReindex = pendingReindex || reindex
        if let writer { return writer }
        retry?.cancel()
        retry = nil
        guard indexed != snapshot || pendingReindex else { return nil }
        let work = Task {
            defer { writer = nil }
            return await reconcile()
        }
        writer = work
        return work
    }

    private func reconcile() async -> Bool {
        while let next = desired, indexed != next || pendingReindex {
            let force = pendingReindex
            pendingReindex = false
            var operation = "reset"
            discardSuggestionsIfAccountChanged(next.account)
            do {
                if next.requiresReset(after: indexed) {
                    try await index.deleteAllSearchableItems()
                    indexed = Snapshot(account: next.account)
                }
                guard desired?.account == next.account else { continue }
                if let account = next.account, let applied = indexed {
                    operation = "delete"
                    let removed = next.removedIdentifiers(after: applied)
                    if !removed.isEmpty { try await index.deleteSearchableItems(withIdentifiers: removed) }
                    operation = "index"
                    let changes = next.changedEntries(after: applied, reindex: force)
                    // A change of account or privacy settings stops submitting work for the old account.
                    for start in stride(from: 0, to: changes.count, by: 100) {
                        guard desired?.account == next.account else { break }
                        let batch = changes[start..<min(start + 100, changes.count)]
                        try await index.indexSearchableItems(batch.map { Self.item($0, account: account) })
                    }
                }
                indexed = next
                if next == desired {
                    let contacts = next.entries.filter { $0.value.kind.isContact }
                    let publication = Snapshot(account: next.account, entries: contacts, availablePhotos: next.availablePhotos)
                    if shortcutSnapshot != publication {
                        shortcutSnapshot = publication
                        SocialHubShortcuts.updateAppShortcutParameters()
                    }
                }
            } catch {
                // Error descriptions and userInfo can contain indexed records.
                let code = (error as NSError).code
                Self.log.error("Index \(operation, privacy: .public) failed (code \(code, privacy: .public))") // i18n-ignore: diagnostic
                // A failed batch may have partly applied. Rebuild before claiming a complete snapshot.
                indexed = nil
                pendingReindex = true
                if desired?.account != next.account { continue }
                scheduleRetry()
                return false
            }
        }
        let acknowledgements = reindexAcknowledgements
        reindexAcknowledgements.removeAll()
        for acknowledgement in acknowledgements { acknowledgement.call() }
        return true
    }

    private func discardSuggestionsIfAccountChanged(_ account: String?) {
        let marker = account.map { Data($0.utf8) }
        // Remove suggestions once on migration, and whenever the active account changes.
        guard (indexed == nil && marker == nil) || donationsAccount.load() != marker else { return }
        ContactDonations.removeAll()
        if let marker {
            do {
                try donationsAccount.save(marker)
            } catch {
                Self.log.error("Could not save the Spotlight account marker") // i18n-ignore: diagnostic
            }
        } else {
            donationsAccount.clear()
        }
        SocialHubShortcuts.updateAppShortcutParameters()
    }

    private func scheduleRetry() {
        guard retry == nil, ProtectedData.available else { return }
        retry = Task {
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, ProtectedData.available, let desired else { return }
            update(desired)
        }
    }

    private struct Acknowledgement: @unchecked Sendable {
        let call: () -> Void
    }

    nonisolated func searchableIndex(_ searchableIndex: CSSearchableIndex,
                                     reindexAllSearchableItemsWithAcknowledgementHandler acknowledgementHandler: @escaping () -> Void) {
        reindex(Acknowledgement(call: acknowledgementHandler))
    }

    nonisolated func searchableIndex(_ searchableIndex: CSSearchableIndex,
                                     reindexSearchableItemsWithIdentifiers identifiers: [String],
                                     acknowledgementHandler: @escaping () -> Void) {
        // The authorized snapshot also lets us remove stale identifiers in the same pass.
        reindex(Acknowledgement(call: acknowledgementHandler))
    }

    private nonisolated func reindex(_ acknowledgement: Acknowledgement) {
        Task { @MainActor in
            if let model = ContactActions.shared.model, await model.refreshSpotlightIndex() {
                acknowledgement.call()
            } else {
                // Leave the request pending until the next successful unlock or background refresh.
                self.reindexAcknowledgements.append(acknowledgement)
            }
        }
    }

    /// A small square thumbnail: the contact's profile photo, else their generated avatar.
    static func thumbnailData(_ entry: SpotlightEntry) -> Data? {
        // Saved and imported contacts keep their photo in the contact photo store.
        let photo = entry.kind == .imported ? ContactPhotoStore.shared.data(entry.thumbnail)
                                            : ContactActions.shared.model?.guest.live?.profileImageStore.data(entry.thumbnail)
        if let data = photo,
           let image = ProfileImageProcessing.avatar(data, pixels: 64) {
            return jpeg(image)
        }
        let renderer = ImageRenderer(content: GeneratedAvatarFill(personId: entry.id).frame(width: 64, height: 64))
        renderer.scale = 2
        return renderer.cgImage.flatMap(jpeg)
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The system index item, under the account-scoped identifier.
    static func item(_ entry: SpotlightEntry, account: String) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: entry.kind.isContact ? .contact : .text)
        attributes.title = entry.title
        attributes.displayName = entry.title
        if !entry.alternateNames.isEmpty { attributes.alternateNames = entry.alternateNames }
        attributes.contentDescription = entry.text.isEmpty ? nil : entry.text
        attributes.keywords = [entry.kind.rawValue, "SocialHub"] + entry.alternateNames // i18n-ignore: search keyword
        if !entry.phoneNumbers.isEmpty {
            attributes.phoneNumbers = entry.phoneNumbers
            attributes.supportsPhoneCall = NSNumber(value: true)
        }
        if entry.kind.isContact || entry.kind.opensProfile { attributes.thumbnailData = Self.thumbnailData(entry) }
        let scoped = SpotlightEntry.scopedIdentifier(entry.identifier, account: account)
        let item = CSSearchableItem(uniqueIdentifier: scoped, domainIdentifier: "socialhub.active-account",
                                    attributeSet: attributes)
        item.expirationDate = .distantFuture
        // Keep the result row on the Core Spotlight activity path. Calling has its own intent.
        return item
    }
}

extension AppModel {
    private var spotlightAccount: String? {
        #if DEBUG
        if spotlightFixtureIdentifier != nil { return "spotlight-ui-test" }
        #endif
        return guest.live?.status?.accountId
    }

    #if DEBUG
    var spotlightFixtureIdentifier: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard AppLockController.testing, let flag = arguments.firstIndex(of: "-SHSpotlightActivation"),
              arguments.indices.contains(flag + 1) else { return nil }
        return arguments[flag + 1]
    }
    #endif

    var spotlightSnapshot: SpotlightSearch.Snapshot {
        #if DEBUG
        if spotlightFixtureIdentifier != nil {
            let entries = state.people.filter(\.connected).compactMap {
                SpotlightEntry.contact(id: $0.id, name: $0.name, privateName: nil, handle: $0.handle, thumbnail: nil)
            } + state.contacts.compactMap(SpotlightEntry.imported)
            return SpotlightSearch.Snapshot(account: spotlightAccount,
                entries: Dictionary(entries.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first }))
        }
        #endif
        guard spotlightEnabled, !appLock.settings.enabled, let live = guest.live,
              live.isSignedIn, let account = live.status?.accountId else { return .init(account: nil) }
        var snapshot = SpotlightSearch.Snapshot(account: account)
        // Observe photo loads that keep the same key.
        _ = contactPhotoRevision
        _ = liveMediaRevision
        func add(_ entry: SpotlightEntry?) {
            guard let entry else { return }
            snapshot.entries[entry.identifier] = entry
            if let thumbnail = entry.thumbnail,
               entry.kind == .imported ? ContactPhotoStore.shared.has(thumbnail) : live.profileImageStore.data(thumbnail) != nil {
                snapshot.availablePhotos.insert(entry.identifier)
            }
        }
        // Only the active session can supply the private meeting details for its connections.
        var contactIds = Set<String>()
        for person in live.people.map(\.asPerson) where person.connected && person.id != guestMe.id && !isFiller(person: person) && !isBlocked(person.id) {
            let thumbnail = ProfileImageStore.isPath(person.avatar) ? person.avatar : nil
            add(SpotlightEntry.contact(id: person.id, name: person.name, privateName: person.privateName,
                                       handle: person.handle, thumbnail: thumbnail, meeting: person.meetingPlace,
                                       city: person.privateHomeCity ?? person.homeCity ?? person.currentCity))
            contactIds.insert(person.id)
        }
        // Live imports come from the active account's encrypted core journal.
        if spotlightContactsAccount == account {
            let visible = Set(state.contacts.map(\.id))
            for contact in PrivateMessengers.ownContacts(Array(spotlightImportedContacts.values), people: allPeople) where visible.contains(contact.id) {
                add(SpotlightEntry.imported(contact))
            }
        }
        for entry in directory.people where !isBlocked(PublicDirectory.personId(entry, signedIn: true)) {
            let id = PublicDirectory.personId(entry, signedIn: true)
            if !contactIds.contains(id), let person = directoryCard(id) {
                add(SpotlightEntry(kind: .profile, id: id, title: person.name, text: person.handle))
            }
        }
        for person in state.people + [guestMe] where !contactIds.contains(person.id) && !isFiller(person: person) && !isBlocked(person.id) {
            add(SpotlightEntry(kind: .profile, id: person.id, title: person.name, text: person.handle))
        }
        // Only already-public content goes into the system index (owner rule: nothing private at
        // rest outside the app's sealed stores): public events and posts, and spaces (always public).
        for event in catalogEvents where (event.audience ?? .everyone) == .everyone && !isFiller(event: event) && !isBlocked(event.hostId) {
            add(SpotlightEntry(kind: .event, id: event.id, title: event.title))
        }
        for space in catalogSpaces where !isFiller(space: space) && !isBlocked(space.hostId) {
            add(SpotlightEntry(kind: .community, id: space.id, title: space.title))
        }
        let posts = (authorPosts.values.flatMap { $0 } + state.posts).filter { $0.audience == ItemAudience.everyone.rawValue }
        for post in withoutBlocked(posts) where post.live == true && (post.status == nil || post.status == "published") {
            let author = person(post.authorId)?.name
            add(SpotlightEntry(kind: .post, id: post.id, title: author.map { L10n.Settings.spotlightPostBy(name: $0) } ?? L10n.Settings.spotlightPost, text: post.text))
        }
        return snapshot
    }

    /// Avoid interpreting a locked device or a session still opening as a sign-out.
    func updateSpotlightIndex(reindex: Bool = false) -> Task<Bool, Never>? {
        guard !AppLockController.testing, ContactActions.shared.model === self else { return nil }
        if !spotlightEnabled || appLock.settings.enabled {
            return SpotlightSearch.shared.update(.init(account: nil))
        }
        guard ProtectedData.available, let live = guest.live, live.phase != .starting, live.phase != .failed else { return nil }
        return SpotlightSearch.shared.update(spotlightSnapshot, reindex: reindex)
    }

    func refreshSpotlightIndex() async -> Bool {
        if !spotlightEnabled || appLock.settings.enabled {
            return await updateSpotlightIndex()?.value ?? true
        }
        guard ContactActions.shared.model === self, ProtectedData.available,
              let live = guest.live, !Task.isCancelled else { return false }
        await live.start()
        guard !Task.isCancelled, guest.live === live else { return false }
        restoreFeedCache()
        await loadLiveContacts()
        guard !Task.isCancelled, guest.live === live else { return false }
        return await updateSpotlightIndex(reindex: true)?.value ?? (live.phase != .failed)
    }

    /// A result can arrive on a cold launch before its data is loaded. Resolve it through the
    /// signed-in core and check the same account again before using that data.
    func loadSpotlightDestination(_ identifier: String, live: LiveSession) async -> Bool {
        guard let account = live.status?.accountId,
              let unscoped = SpotlightEntry.unscopedIdentifier(identifier, account: account),
              let route = SpotlightEntry.route(for: unscoped) else { return false }
        switch route.kind {
        case .contact:
            try? await live.refreshConnections()
            guard !Task.isCancelled, guest.live === live, live.status?.accountId == account else { return false }
            return openSpotlightResult(identifier, snapshot: spotlightSnapshot)
        case .profile:
            guard route.id.hasPrefix(LiveMirror.personPrefix), !isBlocked(route.id),
                  let entry = try? await live.directoryPerson(route.id),
                  !Task.isCancelled, spotlightEnabled, !appLock.settings.enabled,
                  live.isSignedIn, live.status?.accountId == account, !isBlocked(route.id) else { return false }
            rememberDirectoryPerson(entry)
            openScannedProfile(route.id)
            return true
        case .post:
            guard let post = try? await live.referencedPost(route.id),
                  !Task.isCancelled, spotlightEnabled, !appLock.settings.enabled,
                  live.isSignedIn, live.status?.accountId == account, !isBlocked(post.authorId) else { return false }
            referencedPosts[post.id] = post
            if section != .posts { select(.posts) }
            show(.post(post.id))
            loadLiveMedia()
            return true
        case .imported:
            await loadLiveContacts()
            guard !Task.isCancelled, guest.live === live, live.status?.accountId == account else { return false }
            return openSpotlightResult(identifier, snapshot: spotlightSnapshot)
        case .event: refreshEvents()
        case .community: refreshSpaces()
        }
        // The root view observes the refreshed snapshot and opens the authorized result.
        return false
    }

    func openSpotlightResult(_ identifier: String, snapshot: SpotlightSearch.Snapshot) -> Bool {
        guard ContactActions.shared.model === self, spotlightEnabled, !appLock.settings.enabled, ProtectedData.available,
              snapshot.account == spotlightAccount,
              let unscoped = snapshot.resolve(identifier), let entry = snapshot.entries[unscoped] else { return false }
        let destination: (AppSection, Route)
        switch entry.kind {
        case .contact, .profile: destination = (.people, .person(entry.id == guestMe.id ? "me" : entry.id))
        case .imported: destination = (.people, .contact(entry.id))
        case .event: destination = (.events, .event(entry.id))
        case .community: destination = (.spaces, .space(entry.id))
        case .post: destination = (.posts, .post(entry.id))
        }
        if section != destination.0 { prepareSwitch(to: destination.0); select(destination.0) }
        show(destination.1)
        return true
    }
}

/// Privacy → "Show SocialHub in Spotlight" (on by default; iPhone, iPad and Mac).
struct SpotlightSettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                model.spotlightEnabled.toggle()
                #if os(iOS)
                if model.spotlightEnabled, !AppLockController.testing,
                   INPreferences.siriAuthorizationStatus() == .notDetermined {
                    INPreferences.requestSiriAuthorization { _ in }
                }
                #endif
            } label: {
                HStack {
                    Text(L10n.Settings.spotlightTitle).font(.lexend(13.3))
                    Spacer()
                    Text(model.spotlightEnabled ? L10n.Common.on : L10n.Common.off).font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                }
                .foregroundStyle(theme.ink)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityValue(model.spotlightEnabled ? L10n.Common.on : L10n.Common.off)
            .accessibilityIdentifier("spotlight-search-setting")
            Text(model.appLock.settings.enabled
                 ? L10n.Settings.spotlightPaused
                 : L10n.Settings.spotlightSummary)
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("spotlight-search-summary")
        }
    }
}
