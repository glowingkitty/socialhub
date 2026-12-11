// iOS/iPadOS system search. The web has section search in AppShell.tsx and no system index.
#if os(iOS)
import CoreSpotlight
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SpotlightSearch {
    static let shared = SpotlightSearch()
    static let preferenceKey = "socialhub-spotlight-search"
    private let index = CSSearchableIndex(name: "SocialHub", protectionClass: .complete)
    private var indexed: Snapshot?
    private var desired = Snapshot(account: nil)
    private var writing = false

    struct Snapshot: Equatable {
        let account: String?
        var entries: [String: SpotlightEntry] = [:]
    }

    /// Keep a single writer so a delete can't finish ahead of an earlier indexing operation.
    func update(_ snapshot: Snapshot) {
        desired = snapshot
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
                    // Incomplete writes are cleared and attempted again on the next foreground pass.
                    indexed = nil
                    if next == desired { return }
                }
            }
        }
    }

    private func item(_ entry: SpotlightEntry) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = entry.title
        attributes.contentDescription = entry.text.isEmpty ? entry.kind.rawValue : entry.text
        attributes.keywords = [entry.kind.rawValue, "SocialHub"]
        return CSSearchableItem(uniqueIdentifier: entry.identifier, domainIdentifier: entry.kind.rawValue,
                                attributeSet: attributes)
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
        for entry in directory.people where !isBlocked(PublicDirectory.personId(entry, signedIn: true)) {
            let id = PublicDirectory.personId(entry, signedIn: true)
            if let person = directoryCard(id) {
                add(SpotlightEntry(kind: .profile, id: id, title: person.name, text: person.handle))
            }
        }
        for person in state.people + [guestMe] where !isFiller(person: person) && !isBlocked(person.id) {
            add(SpotlightEntry(kind: .profile, id: person.id, title: person.name, text: person.handle))
        }
        for event in catalogEvents where !isFiller(event: event) && !isBlocked(event.hostId) {
            add(SpotlightEntry(kind: .event, id: event.id, title: event.title))
        }
        for space in catalogSpaces where !isFiller(space: space) && !isBlocked(space.hostId) {
            add(SpotlightEntry(kind: .community, id: space.id, title: space.title))
        }
        let posts = authorPosts.values.flatMap { $0.filter { $0.audience == "public" } } + state.posts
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
        case .profile: destination = (.people, .person(route.id == guestMe.id ? "me" : route.id))
        case .event: destination = (.events, .event(route.id))
        case .community: destination = (.spaces, .space(route.id))
        case .post: destination = (.posts, .post(route.id))
        }
        if section != destination.0 { prepareSwitch(to: destination.0); select(destination.0) }
        show(destination.1)
        return true
    }
}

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
        }
    }
}
#endif
