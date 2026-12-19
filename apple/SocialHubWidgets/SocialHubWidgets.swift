// SocialHub widgets (docs/specs/widgets.md): Recent chats, Posts from people you've met and Your
// next events, in small, medium and large, plus Lock Screen accessories on iPhone and iPad (the
// unread count and the next event). StandBy shows the small ones. The extension reads only the
// record the app sealed into the App Group (`WidgetContainer`); it has no network and no Rust core.
// The app reloads the timelines when what they show changed (AppModel+Widgets.swift), the
// Notification Service Extension when a message arrives; the events widget also redraws at each
// event's lead, start and end, and rises in a Smart Stack from three hours before an event.
//
// Web counterpart: none (widgets are native-only).
import SocialHubKit
import SwiftUI
import WidgetKit

@main
struct SocialHubWidgetBundle: WidgetBundle {
    var body: some Widget {
        RecentChatsWidget()
        FeedPostsWidget()
        NextEventsWidget()
        #if os(iOS)
        ModelDownloadLiveActivity()
        VoiceRecordingLiveActivity()
        CheckinLiveActivity()
        #endif
    }
}

// MARK: Timeline

struct SocialHubEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    var relevance: TimelineEntryRelevance? = nil
    /// The gallery's and the placeholder's sample rows (drawn redacted).
    var placeholder = false
}

enum SnapshotSource {
    /// The sealed record in the app's language; without one (the app hasn't run since install, or
    /// signed out) the signed-out state.
    static func load() -> WidgetSnapshot {
        if let language = NotificationKeychain.loadLanguage() { L10n.override(language) }
        return WidgetContainer.store()?.read() ?? .empty(.signedOut)
    }

    /// Neutral rows for the placeholder (redacted by the system, so no text shows).
    static var sample: WidgetSnapshot {
        let blank = String(repeating: " ", count: 12)
        let chats = (0..<6).map { WidgetSnapshot.Chat(id: "sample-\($0)", title: blank, kind: .direct, personId: "sample-\($0)") }
        let posts = (0..<4).map { WidgetSnapshot.Post(id: "sample-\($0)", authorId: "sample-\($0)", authorName: blank, text: blank + blank) }
        let events = (0..<5).map { WidgetSnapshot.Event(id: "sample-\($0)", title: blank, place: blank, dateLabel: blank, timeLabel: blank) }
        return WidgetSnapshot(status: .ready, chats: chats, posts: posts, events: events)
    }
}

/// Chats and posts: one entry; the app reloads on change, and the widget rereads the record hourly.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SocialHubEntry {
        SocialHubEntry(date: Date(), snapshot: SnapshotSource.sample, placeholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SocialHubEntry) -> Void) {
        let snapshot = SnapshotSource.load()
        if context.isPreview && snapshot.status != .ready {
            completion(placeholder(in: context))
        } else {
            completion(SocialHubEntry(date: Date(), snapshot: snapshot))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SocialHubEntry>) -> Void) {
        let now = Date()
        completion(Timeline(entries: [SocialHubEntry(date: now, snapshot: SnapshotSource.load())],
                            policy: .after(now.addingTimeInterval(3600))))
    }
}

/// Events: an entry at each event's lead, start and end, with its Smart Stack relevance.
struct EventsProvider: TimelineProvider {
    func placeholder(in context: Context) -> SocialHubEntry {
        SocialHubEntry(date: Date(), snapshot: SnapshotSource.sample, placeholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SocialHubEntry) -> Void) {
        let snapshot = SnapshotSource.load()
        if context.isPreview && snapshot.status != .ready {
            completion(placeholder(in: context))
        } else {
            completion(SocialHubEntry(date: Date(), snapshot: snapshot))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SocialHubEntry>) -> Void) {
        completion(Self.timeline(SnapshotSource.load(), now: Date()))
    }

    static func timeline(_ snapshot: WidgetSnapshot, now: Date) -> Timeline<SocialHubEntry> {
        let dates = WidgetRelevance.timelineDates(snapshot.events, now: now)
        let entries = dates.enumerated().map { index, date in
            let next = snapshot.nextEvent(now: date)
            let until = index + 1 < dates.count ? dates[index + 1].timeIntervalSince(date) : 6 * 3600
            return SocialHubEntry(date: date, snapshot: snapshot,
                                  relevance: TimelineEntryRelevance(score: WidgetRelevance.score(next, at: date), duration: until))
        }
        let refresh = dates.count > 1 ? dates[dates.count - 1].addingTimeInterval(60) : now.addingTimeInterval(6 * 3600)
        return Timeline(entries: entries, policy: .after(refresh))
    }
}

// MARK: Widgets

struct RecentChatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKindID.chats.rawValue, provider: SnapshotProvider()) { entry in
            ChatsWidgetView(entry: entry)
        }
        .configurationDisplayName(L10n.Widgets.chatsTitle)
        .description(L10n.Widgets.chatsDescription)
        .supportedFamilies(Self.families)
        .contentMarginsDisabled()
    }

    static var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        #else
        [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}

struct FeedPostsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKindID.posts.rawValue, provider: SnapshotProvider()) { entry in
            PostsWidgetView(entry: entry)
        }
        .configurationDisplayName(L10n.Widgets.postsTitle)
        .description(L10n.Widgets.postsDescription)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct NextEventsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKindID.events.rawValue, provider: EventsProvider()) { entry in
            EventsWidgetView(entry: entry)
        }
        .configurationDisplayName(L10n.Widgets.eventsTitle)
        .description(L10n.Widgets.eventsDescription)
        .supportedFamilies(Self.families)
        .contentMarginsDisabled()
    }

    static var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline]
        #else
        [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
}
