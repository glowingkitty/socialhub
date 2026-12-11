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
        for person in state.people + [state.me] where !isFiller(person: person) && !isBlocked(person.id) {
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
            add(SpotlightEntry(kind: .post, id: post.id, title: author.map { "Post by \($0)" } ?? "Post", text: post.text))
        }
        return snapshot
    }

    func openSpotlightResult(_ identifier: String, snapshot: SpotlightSearch.Snapshot) -> Bool {
        guard spotlightEnabled, !appLock.settings.enabled, snapshot.entries[identifier] != nil,
              let route = SpotlightEntry.route(for: identifier) else { return false }
        let destination: (AppSection, Route)
        switch route.kind {
        case .profile: destination = (.people, .person(route.id == state.me.id ? "me" : route.id))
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
                    Text("Show SocialHub in Spotlight").font(.lexend(13.3))
                    Spacer()
                    Text(model.spotlightEnabled ? "On" : "Off").font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                }
                .foregroundStyle(theme.ink)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityValue(model.spotlightEnabled ? "On" : "Off")
            .accessibilityIdentifier("spotlight-search-setting")
            Text(model.appLock.settings.enabled
                 ? "Spotlight search is paused while SocialHub app lock is on."
                 : "Profiles, events, communities and posts can appear in system search. The index stays on this device. Turning this off removes it.")
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
