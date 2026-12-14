// The widgets' views (docs/specs/widgets.md "Layout"): the app's palette, Lexend Deca, the design
// tokens' colours and the app's icons. Names, pictures, previews, post text and event details are
// privacy-sensitive: on a locked device the system redacts them on the Lock Screen and in StandBy.
// While app lock is on, or signed out, only a short line shows.
//
// Web counterpart: none (widgets are native-only). Visual references: the chat list row
// (ChatsScreen.swift), the post card (PostCard.swift) and the event card (GatheringCard.swift).
import AppIntents
import SocialHubKit
import SwiftUI
import WidgetKit

// MARK: Shared parts

/// The palette the app uses, light or dark like the system.
private struct ThemedWidget<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let snapshot: WidgetSnapshot
    @ViewBuilder var content: () -> Content

    var body: some View {
        let theme = Theme.resolve(palette: snapshot.palette, dark: scheme == .dark)
        content()
            .environment(\.theme, theme)
            .foregroundStyle(theme.ink)
            .tint(theme.accent)
            .containerBackground(for: .widget) { theme.surface }
    }
}

/// A round picture: the record's JPEG, else initials on the person's colours.
struct WidgetAvatar: View {
    @Environment(\.redactionReasons) private var redaction
    let picture: Data?
    let seed: String
    let name: String
    var size: CGFloat

    var body: some View {
        Group {
            if redaction.contains(.privacy) || redaction.contains(.placeholder) {
                Circle().fill(Color.secondary.opacity(0.3))
            } else if let image = Self.image(picture) {
                image.resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill()
            } else {
                let colors = DemoMedia.avatarColors(seed)
                LinearGradient(colors: [Color.hex(colors.0), Color.hex(colors.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        Text(DemoMedia.initials(name))
                            .font(.lexendFixed(size * 0.36, .semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    static func image(_ data: Data?) -> Image? {
        guard let data else { return nil }
        #if canImport(UIKit)
        return UIImage(data: data).map { Image(uiImage: $0) }
        #else
        return NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}

/// The unread count bubble (the chat list's accent badge).
private struct UnreadBadge: View {
    @Environment(\.theme) private var theme
    let count: Int
    var body: some View {
        Text(count > 99 ? "99+" : "\(count)") // i18n-ignore: number
            .font(.lexendFixed(11, .semibold))
            .foregroundStyle(theme.inverse)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(theme.accent))
            .widgetAccentable()
            .accessibilityLabel(L10n.Widgets.unread(count: count))
    }
}

/// A widget's title row: the section's icon from the app's icon set and its name.
private struct WidgetHeading: View {
    @Environment(\.theme) private var theme
    let icon: String
    let title: String
    var body: some View {
        HStack(spacing: 6) {
            Image(icon).renderingMode(.template).resizable().scaledToFit().frame(width: 15, height: 15)
                .foregroundStyle(theme.accent)
                .widgetAccentable()
            Text(title).font(.lexendFixed(12.5, .semibold)).foregroundStyle(theme.muted).lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// App lock on, signed out or nothing to show: one short line and the app's link.
private struct WidgetNotice: View {
    @Environment(\.theme) private var theme
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(icon).renderingMode(.template).resizable().scaledToFit().frame(width: 24, height: 24)
                .foregroundStyle(theme.accent)
                .widgetAccentable()
            Text(text).font(.lexendFixed(12.5)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private enum Icons {
    // The app's icon set (Assets.xcassets/Figma, ShIcon in Components.swift).
    static let chats = "figma-people-imgBiChatDotsFill"
    static let posts = "figma-people-imgFamiconsGlobeOutline"
    static let events = "figma-people-imgBoxiconsCalendarEventFilled"
}

/// The status line instead of content, or nil when the lists may show.
private func notice(_ snapshot: WidgetSnapshot, empty: Bool, emptyText: String) -> String? {
    switch snapshot.status {
    case .locked: L10n.Widgets.locked
    case .signedOut: L10n.Widgets.signedOut
    case .ready: empty ? emptyText : nil
    }
}

private func widgetInset(_ family: WidgetFamily) -> CGFloat { family == .systemSmall ? 14 : 16 }

// MARK: Recent chats

struct ChatsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SocialHubEntry

    var body: some View {
        #if os(iOS)
        if family == .accessoryCircular {
            ChatsCircular(snapshot: entry.snapshot)
        } else if family == .accessoryInline {
            ChatsInline(snapshot: entry.snapshot)
        } else if family == .accessoryRectangular {
            ChatsRectangular(snapshot: entry.snapshot)
        } else {
            system
        }
        #else
        system
        #endif
    }

    private var system: some View {
        let snapshot = entry.snapshot
        return ThemedWidget(snapshot: snapshot) {
                if let text = notice(snapshot, empty: snapshot.chats.isEmpty, emptyText: L10n.Widgets.chatsEmpty) {
                    WidgetNotice(icon: Icons.chats, text: text)
                        .widgetURL(WidgetLink.section(.chats).url)
                } else if family == .systemSmall, let chat = snapshot.chats.first {
                    SmallChat(chat: chat, others: Array(snapshot.chats.dropFirst().prefix(3)))
                        .padding(widgetInset(family))
                        .widgetURL(WidgetLink.chat(chat.id).url)
                } else {
                    let rows = family == .systemLarge ? 6 : 3
                    VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 6) {
                        if family == .systemLarge { WidgetHeading(icon: Icons.chats, title: L10n.Widgets.chatsTitle) }
                        ForEach(snapshot.chats.prefix(rows)) { chat in ChatRow(chat: chat) }
                        Spacer(minLength: 0)
                    }
                    .padding(widgetInset(family))
                }
            }
            .redacted(reason: entry.placeholder ? .placeholder : [])
    }
}

/// One chat: picture, name, the preview line (or the unread count), and Message and Call.
private struct ChatRow: View {
    @Environment(\.theme) private var theme
    let chat: WidgetSnapshot.Chat

    var body: some View {
        HStack(spacing: 10) {
            Link(destination: WidgetLink.chat(chat.id).url) {
                HStack(spacing: 10) {
                    WidgetAvatar(picture: chat.picture, seed: chat.avatarSeed, name: chat.title, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(chat.title).font(.lexendFixed(14, chat.unread > 0 ? .semibold : .medium)).lineLimit(1)
                            .privacySensitive()
                        if let preview = chat.preview {
                            Text(preview).font(.lexendFixed(12)).foregroundStyle(theme.muted).lineLimit(1)
                                .privacySensitive()
                        }
                    }
                    Spacer(minLength: 4)
                    if chat.unread > 0 { UnreadBadge(count: chat.unread) }
                }
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            ChatActionButtons(chat: chat, size: 30)
        }
    }
}

/// Message (opens the chat with the composer) and, for a one-to-one chat, Call (App Intent).
private struct ChatActionButtons: View {
    @Environment(\.theme) private var theme
    let chat: WidgetSnapshot.Chat
    var size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Link(destination: WidgetLink.compose(chat.id).url) {
                circle(Image(Icons.chats).renderingMode(.template).resizable().scaledToFit().frame(width: size * 0.48, height: size * 0.48))
            }
            .accessibilityLabel(L10n.Widgets.message(name: chat.title))
            if let personId = chat.personId, chat.callable {
                Button(intent: WidgetCallIntent(personId: personId)) {
                    circle(Image(systemName: "phone.fill").font(.system(size: size * 0.42, weight: .semibold)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Widgets.call(name: chat.title))
            }
        }
    }

    private func circle<Glyph: View>(_ glyph: Glyph) -> some View {
        glyph
            .foregroundStyle(theme.accent)
            .frame(width: size, height: size)
            .background(Circle().fill(theme.accentSoft))
            .widgetAccentable()
    }
}

/// Small: the newest chat large, the next three as small pictures, and Call.
private struct SmallChat: View {
    @Environment(\.theme) private var theme
    let chat: WidgetSnapshot.Chat
    let others: [WidgetSnapshot.Chat]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                WidgetAvatar(picture: chat.picture, seed: chat.avatarSeed, name: chat.title, size: 46)
                Spacer(minLength: 0)
                if let personId = chat.personId, chat.callable {
                    Button(intent: WidgetCallIntent(personId: personId)) {
                        Image(systemName: "phone.fill").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(theme.accentSoft))
                            .widgetAccentable()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Widgets.call(name: chat.title))
                }
            }
            HStack(spacing: 6) {
                Text(chat.title).font(.lexendFixed(14, .semibold)).lineLimit(1).privacySensitive()
                if chat.unread > 0 { UnreadBadge(count: chat.unread) }
            }
            if let preview = chat.preview {
                Text(preview).font(.lexendFixed(12)).foregroundStyle(theme.muted).lineLimit(2).privacySensitive()
            }
            Spacer(minLength: 0)
            HStack(spacing: -6) {
                ForEach(others) { other in
                    WidgetAvatar(picture: other.picture, seed: other.avatarSeed, name: other.title, size: 22)
                        .overlay(Circle().strokeBorder(theme.surface, lineWidth: 1.5))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(iOS)
/// Lock Screen: the unread count around the chats icon.
private struct ChatsCircular: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(Icons.chats).renderingMode(.template).resizable().scaledToFit().frame(width: 16, height: 16)
                Text("\(snapshot.unreadTotal)").font(.lexendFixed(15, .semibold)) // i18n-ignore: number
                    .minimumScaleFactor(0.6)
            }
        }
        .widgetURL(WidgetLink.section(.chats).url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Widgets.unread(count: snapshot.unreadTotal))
        .containerBackground(for: .widget) { Color.clear }
    }
}

private struct ChatsInline: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        Label(L10n.Widgets.unreadShort(count: snapshot.unreadTotal), systemImage: "bubble.left.and.bubble.right.fill")
            .widgetURL(WidgetLink.section(.chats).url)
            .containerBackground(for: .widget) { Color.clear }
    }
}

/// Lock Screen: the unread count and who wrote (names hidden while the device is locked).
private struct ChatsRectangular: View {
    let snapshot: WidgetSnapshot
    var body: some View {
        let unread = snapshot.chats.filter { $0.unread > 0 && !$0.muted }
        VStack(alignment: .leading, spacing: 1) {
            Label(L10n.Widgets.unreadShort(count: snapshot.unreadTotal), systemImage: "bubble.left.and.bubble.right.fill")
                .font(.lexendFixed(13, .semibold))
                .widgetAccentable()
            ForEach(unread.prefix(2)) { chat in
                Text(chat.title).font(.lexendFixed(13)).lineLimit(1).privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(unread.first.map { WidgetLink.chat($0.id).url } ?? WidgetLink.section(.chats).url)
        .containerBackground(for: .widget) { Color.clear }
    }
}
#endif

// MARK: Posts

struct PostsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SocialHubEntry

    var body: some View {
        let snapshot = entry.snapshot
        ThemedWidget(snapshot: snapshot) {
            if let text = notice(snapshot, empty: snapshot.posts.isEmpty, emptyText: L10n.Widgets.postsEmpty) {
                WidgetNotice(icon: Icons.posts, text: text)
                    .widgetURL(WidgetLink.section(.posts).url)
            } else if family == .systemSmall, let post = snapshot.posts.first {
                SmallPost(post: post)
                    .widgetURL(WidgetLink.post(post.id).url)
            } else {
                let rows = family == .systemLarge ? 4 : 2
                VStack(alignment: .leading, spacing: 10) {
                    WidgetHeading(icon: Icons.posts, title: L10n.Widgets.postsTitle)
                    ForEach(snapshot.posts.prefix(rows)) { post in
                        Link(destination: WidgetLink.post(post.id).url) { PostRow(post: post, large: family == .systemLarge) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(widgetInset(family))
            }
        }
        .redacted(reason: entry.placeholder ? .placeholder : [])
    }
}

/// Author, a short text and the photo or video thumbnail on the right.
private struct PostRow: View {
    @Environment(\.theme) private var theme
    let post: WidgetSnapshot.Post
    let large: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            WidgetAvatar(picture: post.authorPicture, seed: post.authorId, name: post.authorName, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(post.authorName).font(.lexendFixed(13, .semibold)).lineLimit(1).privacySensitive()
                Text(post.text.isEmpty ? (post.video ? L10n.Widgets.video : L10n.Widgets.photo) : post.text)
                    .font(.lexendFixed(12.5)).foregroundStyle(theme.muted)
                    .lineLimit(large ? 3 : 2)
                    .privacySensitive()
            }
            Spacer(minLength: 0)
            if let image = WidgetAvatar.image(post.thumbnail) {
                PostThumbnail(image: image, video: post.video, size: large ? 64 : 48)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PostThumbnail: View {
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.theme) private var theme
    let image: Image
    let video: Bool
    let size: CGFloat
    var body: some View {
        Group {
            if redaction.contains(.privacy) {
                theme.surfaceStrong
            } else {
                image.resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if video {
                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .padding(4).background(Circle().fill(.black.opacity(0.45))).padding(4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Small: the newest post's photo filling the widget (text over a shade), or its text.
private struct SmallPost: View {
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.theme) private var theme
    let post: WidgetSnapshot.Post

    var body: some View {
        let photo = redaction.contains(.privacy) ? nil : WidgetAvatar.image(post.thumbnail)
        ZStack(alignment: .bottomLeading) {
            if let photo {
                photo.resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 4) {
                if photo == nil {
                    Text(post.text.isEmpty ? (post.video ? L10n.Widgets.video : L10n.Widgets.photo) : post.text)
                        .font(.lexendFixed(13)).lineLimit(5).privacySensitive()
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    WidgetAvatar(picture: post.authorPicture, seed: post.authorId, name: post.authorName, size: 22)
                    Text(post.authorName).font(.lexendFixed(12.5, .semibold)).lineLimit(1).privacySensitive()
                }
            }
            .foregroundStyle(photo == nil ? theme.ink : .white)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Events

struct EventsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SocialHubEntry

    private var upcoming: [WidgetSnapshot.Event] {
        entry.snapshot.events.filter { event in event.over.map { $0 > entry.date } ?? true }
    }

    var body: some View {
        #if os(iOS)
        if family == .accessoryRectangular {
            EventRectangular(event: upcoming.first, snapshot: entry.snapshot, now: entry.date)
        } else if family == .accessoryInline {
            EventInline(event: upcoming.first, snapshot: entry.snapshot)
        } else {
            system
        }
        #else
        system
        #endif
    }

    private var system: some View {
        let snapshot = entry.snapshot
        let upcoming = self.upcoming
        return ThemedWidget(snapshot: snapshot) {
                if let text = notice(snapshot, empty: upcoming.isEmpty, emptyText: L10n.Widgets.eventsEmpty) {
                    WidgetNotice(icon: Icons.events, text: text)
                        .widgetURL(WidgetLink.section(.events).url)
                } else if family == .systemSmall, let event = upcoming.first {
                    SmallEvent(event: event, now: entry.date)
                        .padding(widgetInset(family))
                        .widgetURL(WidgetLink.event(event.id).url)
                } else {
                    let rows = family == .systemLarge ? 5 : 2
                    VStack(alignment: .leading, spacing: 10) {
                        WidgetHeading(icon: Icons.events, title: L10n.Widgets.eventsTitle)
                        ForEach(upcoming.prefix(rows)) { event in
                            Link(destination: WidgetLink.event(event.id).url) { EventRow(event: event, now: entry.date) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(widgetInset(family))
                }
            }
            .redacted(reason: entry.placeholder ? .placeholder : [])
    }
}

/// "Now" while the event runs, else its date.
private func whenLabel(_ event: WidgetSnapshot.Event, now: Date) -> String {
    if let start = event.startsAt, start <= now { return L10n.Widgets.now }
    return event.dateLabel
}

/// An accent bar, the title, date and time, and the place.
private struct EventRow: View {
    @Environment(\.theme) private var theme
    let event: WidgetSnapshot.Event
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(theme.accent).frame(width: 4).widgetAccentable()
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.lexendFixed(14, .semibold)).lineLimit(1).privacySensitive()
                Text([whenLabel(event, now: now), event.timeLabel].filter { !$0.isEmpty }.joined(separator: " · ")) // i18n-ignore: separator
                    .font(.lexendFixed(12.5, .medium)).foregroundStyle(theme.accent).lineLimit(1)
                if !event.place.isEmpty {
                    Text(event.place).font(.lexendFixed(12)).foregroundStyle(theme.muted).lineLimit(1).privacySensitive()
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// Small (and StandBy): the next event with its date chip.
private struct SmallEvent: View {
    @Environment(\.theme) private var theme
    let event: WidgetSnapshot.Event
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(Icons.events).renderingMode(.template).resizable().scaledToFit().frame(width: 14, height: 14)
                Text(whenLabel(event, now: now)).font(.lexendFixed(12, .semibold)).lineLimit(1)
            }
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(theme.accentSoft))
            .widgetAccentable()
            Text(event.title).font(.lexendFixed(15, .semibold)).lineLimit(3).privacySensitive()
            Spacer(minLength: 0)
            if !event.timeLabel.isEmpty {
                Text(event.timeLabel).font(.lexendFixed(12.5, .medium)).lineLimit(1)
            }
            if !event.place.isEmpty {
                Text(event.place).font(.lexendFixed(12)).foregroundStyle(theme.muted).lineLimit(1).privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#if os(iOS)
/// Lock Screen: "Next event", its title, and when and where.
private struct EventRectangular: View {
    let event: WidgetSnapshot.Event?
    let snapshot: WidgetSnapshot
    let now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(L10n.Widgets.nextEvent, systemImage: "calendar").font(.lexendFixed(12, .semibold)).widgetAccentable()
            if let event, snapshot.status == .ready {
                Text(event.title).font(.lexendFixed(13.5, .semibold)).lineLimit(1).privacySensitive()
                Text([whenLabel(event, now: now), event.timeLabel].filter { !$0.isEmpty }.joined(separator: " · ")) // i18n-ignore: separator
                    .font(.lexendFixed(12.5)).lineLimit(1)
            } else {
                Text(snapshot.status == .ready ? L10n.Widgets.eventsEmpty : L10n.Widgets.locked)
                    .font(.lexendFixed(12.5)).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(event.map { WidgetLink.event($0.id).url } ?? WidgetLink.section(.events).url)
        .containerBackground(for: .widget) { Color.clear }
    }
}

private struct EventInline: View {
    let event: WidgetSnapshot.Event?
    let snapshot: WidgetSnapshot
    var body: some View {
        Group {
            if let event, snapshot.status == .ready {
                Label([event.dateLabel, event.timeLabel].filter { !$0.isEmpty }.joined(separator: " ") , systemImage: "calendar") // i18n-ignore: separator
            } else {
                Label(L10n.Widgets.eventsEmpty, systemImage: "calendar")
            }
        }
        .widgetURL(event.map { WidgetLink.event($0.id).url } ?? WidgetLink.section(.events).url)
        .containerBackground(for: .widget) { Color.clear }
    }
}
#endif
