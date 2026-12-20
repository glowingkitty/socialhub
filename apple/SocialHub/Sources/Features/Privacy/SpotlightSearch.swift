// Private, on-device system search (Core Spotlight) on iPhone, iPad and Mac: your contacts (name,
// nickname, a small thumbnail; tapping one opens their profile, and Siri/Spotlight offer Message
// and Call through ContactIntents.swift), other profiles, and public events, spaces and posts. The index is
// protected on iOS, cleared on sign-out, while app lock is on and when the Privacy setting
// "Show SocialHub in Spotlight" is off. Nothing is sent anywhere for it.
//
// Web counterpart: none (system search is native-only; the setting lives in Privacy on Apple only).
import AppIntents
import CoreSpotlight
import ImageIO
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SpotlightSearch {
    static let shared = SpotlightSearch()
    static let preferenceKey = "socialhub-spotlight-search"
    #if os(iOS)
    private let index = CSSearchableIndex(name: "SocialHub", protectionClass: .complete)
    #else
    private let index = CSSearchableIndex(name: "SocialHub")
    #endif
    private var indexed: Snapshot?
    private var desired = Snapshot(account: nil)
    private var writing = false
    /// The indexed contacts: what Siri, Shortcuts and Spotlight's actions can offer (ContactIntents.swift).
    private(set) var contacts: [SpotlightEntry] = []

    struct Snapshot: Equatable {
        let account: String?
        var entries: [String: SpotlightEntry] = [:]
    }

    func update(_ snapshot: Snapshot) {
        let previousAccount = desired.account
        desired = snapshot
        publishContacts(snapshot, previousAccount: previousAccount)
        guard CSSearchableIndex.isIndexingAvailable(), !writing, indexed != snapshot else { return }
        guard !ProcessInfo.processInfo.arguments.contains("-SHUITest") else { return }
        writing = true
        Task {
            defer { writing = false }
            while indexed != desired {
                let next = desired
                do {
                    if indexed == nil || indexed?.account != next.account {
                        try await index.deleteAllSearchableItems()
                        indexed = Snapshot(account: next.account)
                    }
                    let previous = indexed?.entries ?? [:]
                    let removed = previous.keys.filter { next.entries[$0] == nil }
                    if !removed.isEmpty { try await index.deleteSearchableItems(withIdentifiers: removed) }
                    let changes = next.entries.values.filter { previous[$0.identifier] != $0 }
                    if !changes.isEmpty { try await index.indexSearchableItems(changes.map(item)) }
                    indexed = next
                } catch {
                    indexed = nil
                    if next == desired { return }
                }
            }
        }
    }

    /// Contacts for the App Intents query and App Shortcuts; signing out, app lock or turning the
    /// setting off also removes the call and message suggestions donated to the system.
    private func publishContacts(_ snapshot: Snapshot, previousAccount: String?) {
        if let previousAccount, snapshot.account != previousAccount { ContactDonations.removeAll() }
        let next = snapshot.entries.values.filter { $0.kind.isContact }.sorted { $0.identifier < $1.identifier }
        guard next != contacts else { return }
        contacts = next
        guard !ProcessInfo.processInfo.arguments.contains("-SHUITest") else { return }
        SocialHubShortcuts.updateAppShortcutParameters()
    }

    /// A small square thumbnail: the contact's profile photo, else their generated avatar.
    static func thumbnailData(_ entry: SpotlightEntry) -> Data? {
        // Saved and imported contacts keep their photo in the contact photo store.
        let photo = entry.kind == .imported ? ContactPhotoStore.shared.data(entry.thumbnail)
                                            : ProfileImageStore.shared.data(entry.thumbnail)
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

    private func item(_ entry: SpotlightEntry) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: entry.kind.isContact ? .contact : .text)
        attributes.title = entry.title
        attributes.displayName = entry.title
        if !entry.alternateNames.isEmpty { attributes.alternateNames = entry.alternateNames }
        attributes.contentDescription = entry.kind.isContact
            ? (entry.nickname ?? entry.text)
            : (entry.text.isEmpty ? entry.kind.rawValue : entry.text)
        attributes.keywords = [entry.kind.rawValue, "SocialHub"] + entry.alternateNames
        if entry.kind.isContact || entry.kind.opensProfile { attributes.thumbnailData = Self.thumbnailData(entry) }
        let item = CSSearchableItem(uniqueIdentifier: entry.identifier, domainIdentifier: entry.kind.rawValue,
                                    attributeSet: attributes)
        // The contact's App Intents entity: Spotlight and Siri offer Message and Call for it.
        if entry.kind.isContact { item.associateAppEntity(ContactEntities.entity(entry, withImage: false), priority: 1) }
        return item
    }
}

extension AppModel {
    var spotlightSnapshot: SpotlightSearch.Snapshot {
        guard spotlightEnabled, !appLock.settings.enabled, let live = guest.live,
              live.isSignedIn, let account = live.status?.accountId else { return .init(account: nil) }
        var snapshot = SpotlightSearch.Snapshot(account: account)
        func add(_ entry: SpotlightEntry?) {
            guard let entry else { return }
            snapshot.entries[entry.identifier] = entry
        }
        // Index only the app's current authorized records. Omit private contact fields,
        // addresses, attachments, chats, drafts and data loaded by a share link.
        // Contacts (people you have met and are connected with) come first, with their nickname
        // and thumbnail; their other entries are left out so each person appears once. They are
        // the person's own contacts on their own device, in the system's protected on-device index
        // and only while the Privacy setting is on (docs/legal/data-inventory.md, Spotlight).
        var contactIds = Set<String>()
        for person in state.people where person.connected && person.id != guestMe.id && !isFiller(person: person) && !isBlocked(person.id) {
            let thumbnail = ProfileImageStore.isPath(person.avatar) ? person.avatar : nil
            add(SpotlightEntry.contact(id: person.id, name: person.name, privateName: person.privateName,
                                       handle: person.handle, thumbnail: thumbnail))
            contactIds.insert(person.id)
        }
        // Saved and imported contacts (Signal, WhatsApp, Telegram, Instagram, SMS … not on
        // SocialHub): name, photo and messenger labels only, no numbers, handles or notes.
        for contact in PrivateMessengers.ownContacts(state.contacts, people: allPeople) {
            let labels = ContactReach.targets(for: contact, order: messengerOrder(for: contact)).map(\.label)
            add(SpotlightEntry.imported(id: contact.id, name: ContactInvite.displayName(contact),
                                        photoId: contact.photoId, labels: labels))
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

    /// A result can arrive on a cold launch before its data is loaded. Resolve it through the
    /// signed-in core and check the same account again before using that data.
    func loadSpotlightDestination(_ identifier: String, live: LiveSession) async -> Bool {
        guard let route = SpotlightEntry.route(for: identifier), let account = live.status?.accountId else { return false }
        switch route.kind {
        case .profile, .contact:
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
        case .imported: break // the root view opens it once the snapshot has the contact
        case .event: refreshEvents()
        case .community: refreshSpaces()
        }
        // The root view observes the refreshed snapshot and opens the authorized result.
        return false
    }

    func openSpotlightResult(_ identifier: String, snapshot: SpotlightSearch.Snapshot) -> Bool {
        guard spotlightEnabled, !appLock.settings.enabled, snapshot.entries[identifier] != nil,
              let route = SpotlightEntry.route(for: identifier) else { return false }
        let destination: (AppSection, Route)
        switch route.kind {
        case .profile, .contact: destination = (.people, .person(route.id == guestMe.id ? "me" : route.id))
        case .imported: destination = (.people, .contact(route.id))
        case .event: destination = (.events, .event(route.id))
        case .community: destination = (.spaces, .space(route.id))
        case .post: destination = (.posts, .post(route.id))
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
