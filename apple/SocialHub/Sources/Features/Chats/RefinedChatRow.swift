// A chat in the refined list: flat, with one line of the last message. Under "Your turn" it is a card with
// two lines and room for the round reply button beside it.
// Web counterpart: frontend/src/lib/components/ChatListItem.tsx, ChatListItem.css (refined)
import SwiftUI
import SocialHubKit

struct RefinedChatRow: View {
    @Environment(\.theme) private var theme
    let conversation: Conversation
    let partner: Person?
    let preview: String
    var selected = false
    var large = false
    var muted = false
    var unanswered = false
    var inCall = false
    var turn = false

    private var unread: Bool { conversation.unread > 0 }
    private var deleted: Bool { conversation.messages.last?.details?.deleted == true }

    var body: some View {
        HStack(spacing: large ? 14 : 12) {
            portrait
            VStack(alignment: .leading, spacing: 1) {
                heading
                excerpt
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, vertical)
        .padding(.leading, leading)
        .padding(.trailing, turn ? leading + 60 : leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The page's colour: the swipe actions lie behind the row.
        .background(turn || selected ? theme.surface : theme.page, in: shape)
        .contentShape(Rectangle())
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.radius(turn: turn), style: .continuous) }
    private var vertical: CGFloat { turn ? (large ? 14 : 12) : (large ? 10 : 11) }
    private var leading: CGFloat { turn ? (large ? 14 : 12) : (large ? 6 : 4) }

    static func radius(turn: Bool) -> CGFloat { turn ? 22 : 18 }

    @ViewBuilder private var portrait: some View {
        let size: CGFloat = large ? 60 : 56
        if GroupChats.isGroup(conversation) {
            GroupAvatar(conversation: conversation, size: size)
        } else {
            Avatar(path: partner?.avatar, size: size, id: partner?.id, name: partner?.name)
                .overlay(alignment: .bottomTrailing) { if inCall { ChatRowCallIndicator() } }
        }
    }

    private var heading: some View {
        HStack(spacing: 6) {
            Text(conversation.title)
                .font(.lexend(large ? 17 : 16, .semibold))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 0)
            flags
            if !turn {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(ChatDays.rowTime(conversation, now: context.date))
                        .accessibilityIdentifier("chat-list-time")
                }
                .font(unread ? RefinedText.kicker : RefinedText.small)
                .foregroundStyle(unread ? theme.accent : theme.muted)
                .lineLimit(1)
                .fixedSize()
            }
        }
    }

    @ViewBuilder private var flags: some View {
        if conversation.pinned == true {
            SVGShape(ChatActionStyle.pin, viewBox: CGSize(width: 24, height: 24))
                .fill(theme.accent)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
        }
        if muted {
            StrokeGlyph(path: ChatActionStyle.mute, size: 14, lineWidth: 2).foregroundStyle(theme.muted)
        }
        if unanswered && !turn {
            StrokeGlyph(path: ChatActionStyle.reply, size: 14, lineWidth: 2.2).foregroundStyle(theme.accent)
        }
    }

    @ViewBuilder private var excerpt: some View {
        if ChatList.previewLoading(conversation) {
            SkeletonBar(width: 0.8, height: 12, shimmer: false)
                .padding(.vertical, 4)
                .accessibilityLabel(L10n.Chats.a11yLoadingLast)
        } else {
            HStack(spacing: 8) {
                Text(preview)
                    .font(excerptFont)
                    .foregroundStyle(unread || turn ? theme.ink : theme.muted)
                    .lineLimit(turn ? 2 : 1)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if unread && !turn { badge }
            }
        }
    }

    private var excerptFont: Font {
        if deleted { return .system(size: 15).italic() }
        return .lexend(15, unread || turn ? .medium : .regular)
    }

    private var badge: some View {
        Text(L10nFormat.number(conversation.unread))
            .font(RefinedText.smallStrong)
            .foregroundStyle(theme.inverse)
            .padding(.horizontal, 7)
            .frame(minWidth: 24, minHeight: 24)
            .background(theme.accent, in: Capsule())
            .accessibilityHidden(true)
    }
}

/// The filter of the refined chat list (web ChatsPage `FilterRow`).
struct RefinedChatFilter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    private enum Extra: Hashable { case unread, unanswered }

    var body: some View {
        RefinedFilterSheet(label: L10n.Shell.filterChats, showLabel: L10n.Shell.showResults, reset: reset, close: close) {
            // A phone has no other search until there is a search page.
            RefinedFilterSearch(label: L10n.Shell.searchChats, text: model.searchBinding(for: .chats), identifier: "filter-search")
            RefinedFilterRow(icon: .messageCircle, title: L10n.People.filterShow) {
                RefinedChoicePills(label: L10n.Chats.a11yShowChatsWith, choices: whos, selection: who)
                RefinedChoicePills(label: L10n.People.filterTitle, choices: extras, selections: chosen)
            }
        }
    }

    private func reset() {
        model.searches[.chats] = nil
        model.chatFilter.clear()
    }

    private var whos: [RefinedChoice<ChatFilter.Who>] {
        ChatFilter.Who.allCases.map { RefinedChoice(value: $0, title: $0.label, icon: Self.icon($0), identifier: "chats-who-\($0.rawValue)") }
    }

    private static func icon(_ who: ChatFilter.Who) -> LucideIcon {
        switch who {
        case .all: .messageCircle
        case .close: .heart
        case .met: .heartHandshake
        case .groups: .users
        }
    }

    private var extras: [RefinedChoice<Extra>] {
        [RefinedChoice(value: .unread, title: L10n.Chats.filterUnread, icon: .mail, identifier: "chats-unread-toggle"),
         RefinedChoice(value: .unanswered, title: L10n.Chats.filterUnanswered, icon: .reply, identifier: "chats-unanswered-toggle")]
    }

    private var who: Binding<ChatFilter.Who> {
        Binding(get: { model.chatFilter.who }, set: { model.chatFilter.who = $0 })
    }

    private var chosen: Binding<Set<Extra>> {
        Binding(get: {
            var on = Set<Extra>()
            if model.chatFilter.unread { on.insert(.unread) }
            if model.chatFilter.unanswered { on.insert(.unanswered) }
            return on
        }, set: { on in
            model.chatFilter.unread = on.contains(.unread)
            model.chatFilter.unanswered = on.contains(.unanswered)
        })
    }

    private func close() {
        animate(reduced, Motion.small(reduced:)) { model.overlay = .none }
    }
}
