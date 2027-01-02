// Chats section: one list of all chats (no profile sections), "Recent chats from the past
// week" and "Chats from the last month. Maybe a good idea to follow up?" as rounded cards
// (67pt portrait, name, time, two-line excerpt, unread badge); wide screens use a two-column
// grid. The shared filter button opens the chats filter (search; All, Close friends, People
// you've met, Groups; Unread only — `ChatFilter` in the kit, evaluated on this device). An
// active filter shows "Filtered: … · Clear" above the list and a count on the filter button
// (Shell/FloatingButtons.swift). The add button opens the "Say hello to someone" chooser.
// Chat list actions: swipe rows (ChatSwipeRow), the "⋯" / long-press menu,
// delete/mute/remind dialogs, pinned first, "Archived chats". On a new device the transfer banner
// "Transferring chats and media from your other device · 34 %" sits at the top (media sync).
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx, ChatsPage.css,
// frontend/src/lib/chat-filter.ts, frontend/src/lib/components/ChatListItem.tsx, ChatListItem.css,
// frontend/src/lib/components/CommunityChatRow.tsx, CommunityChatRow.css,
// frontend/src/lib/components/MediaTransferBanner.tsx (transfer banner)
// (filter panel: Common/FilterPanel.swift ↔ components/FilterPanel.tsx, FilterPanel.css)
import SwiftUI
import SocialHubKit

struct ChatsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.reducedMotion) private var reduced

    @State private var chooserOpen = false
    /// "New group" (from the chooser; GroupViews.swift).
    @State private var newGroupOpen = false
    @State private var joinedCommunities: [ChatCommunity] = []
    /// Chat actions: the archived view, the one open swipe row, the "⋯" menu, an open dialog.
    @State private var showArchived = false
    @State private var openRow: String?
    @State private var menuChat: String?
    @State private var dialog: ChatActionDialog?

    private var search: String { model.searches[.chats] ?? "" }

    /// Filtered, then pinned first; archived chats only in the "Archived chats" view.
    private var conversations: [Conversation] {
        // An unsent request chat stays out of the list until its first message goes (RequestChats.swift).
        var open: String?
        if case .chat(let id)? = model.topRoute { open = id }
        let filtered = ChatList.filter(RequestChats.listed(model.state.conversations, openId: open), search: search, filter: model.chatFilter,
                                       person: { model.person($0) }, met: { model.chatMet($0) })
        return ChatActions.listOrder(filtered, archived: showArchived)
    }

    private var archivedCount: Int { model.state.conversations.filter { $0.archived == true }.count }

    /// Wide list without a context pane: larger headings, two columns.
    private var large: Bool { metrics.wide }

    var body: some View {
        let all = conversations
        let entries = ChatList.rows(all)
        let now = Date()
        let recent = entries.filter { !ChatList.isEarlier($0.chat, now: now) }
        let earlier = entries.filter { ChatList.isEarlier($0.chat, now: now) }
        ZStack(alignment: .bottomLeading) {
            SectionScroll(identifier: "chats-list", topGap: large ? 0 : 9) {
                VStack(spacing: 0) {
                    // A new device or reinstall: the transfer from the other device (media sync).
                    if let transfer = model.mediaSync.transfer, transfer.active { MediaTransferBanner(status: transfer) }
                    listHeading
                    // "Notifications are off" after the permission card (NotificationAskCard.swift).
                    NotificationsOffBanner()
                    // Signed in on a new device: bring the chat history (Features/Settings).
                    if model.historyBannerDue, model.history != nil, !showArchived { HistoryBannerView() }
                    filteredHint
                    archiveBar
                    if RefinedDesign.isOn {
                        refinedSections(ChatSections(entries, archived: showArchived, now: now), now: now)
                    } else {
                        rows(recent, now: now)
                        if !earlier.isEmpty {
                            olderHeading
                            rows(earlier, now: now)
                        }
                    }
                    if !showArchived && !model.chatFilter.isActive {
                        ForEach(joinedCommunities.filter { community in
                            !model.state.conversations.contains { $0.community?.id == community.id }
                        }, id: \.id) { community in
                            CommunityChatRow(community: community, unread: 0, initiallyExpanded: false,
                                             open: { model.communitySheet = .detail(community.id) }) { EmptyView() }
                        }
                    }
                    // No rows yet and no sync confirmed the list: skeleton rows, never "no chats".
                    if model.chatListLoading { ChatListSkeleton(large: large) } else if all.isEmpty { emptyState }
                }
                // A tap on empty list space closes an open row (web: a tap anywhere else).
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { closeOpenRow() })
            }
            .overlayPreferenceValue(ChatMenuAnchorKey.self) { anchor in
                if let anchor, let id = menuChat, let chat = model.conversation(id) {
                    GeometryReader { proxy in menu(chat, row: proxy[anchor], in: proxy.size, now: now) }
                }
            }

            if model.overlay == .filter && RefinedDesign.isOn {
                RefinedChatFilter()
                    .holdsSectionModal()
                    .zIndex(1)
            } else if model.overlay == .filter {
                FilterPanel(section: .chats, onReset: clearFilter) {
                    ChatsFilterOptions(count: entries.count)
                }
                    .holdsSectionModal()
                    .zIndex(1)
            }
            if chooserOpen {
                NewChatChooser(close: closeChooser, newGroup: openNewGroup, newCommunity: model.guest.live?.canCreateGroups == true ? {
                    closeChooser()
                    if model.mayPublish(.community) { model.communitySheet = .create(space: nil) }
                } : nil)
                    .transition(.opacity)
                    .zIndex(2)
            }
            if newGroupOpen {
                NewGroupView(close: { animate(reduced, Motion.small(reduced:)) { newGroupOpen = false } })
                    .transition(.opacity)
                    .zIndex(2)
            }
            if let dialog, let chat = model.conversation(dialog.chatId) {
                dialogView(dialog.kind, chat: chat, now: now)
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .onChange(of: model.dismissRequests) {
            chooserOpen = false
            newGroupOpen = false
            dialog = nil
            menuChat = nil
        }
        .task(id: model.state.conversations.count + model.communityRevision) {
            guard let live = model.guest.live, live.isSignedIn else { return }
            if let rows = try? await live.joinedCommunities() {
                joinedCommunities = rows.compactMap { row in
                    guard let id = row["id"].text, let title = row["title"].text else { return nil }
                    return ChatCommunity(id: id, title: title)
                }
            }
        }
        .coverPresentation(isPresented: Binding(get: { model.historySetupOpen && model.history != nil },
                                                set: { model.historySetupOpen = $0 })) {
            if let history = model.history {
                HistorySetupView(history: history, close: { model.historySetupOpen = false })
                    .environment(model)
                    .environment(\.theme, theme)
                    .presentationBackground(.clear)
            }
        }
        .onAppear { ChatReminders.shared.start(model) }
        // Granted in the system settings meanwhile: the banner goes.
        .task { await NotificationAskFlow.shared.refreshPermission() }
        // Disappearing messages: expired messages leave the list previews too (web ChatsPage tick).
        .disappearingTick()
        .onAppear(perform: takePendingAdd)
        .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
    }

    // MARK: Headings

    @ViewBuilder private var listHeading: some View {
        if RefinedDesign.isOn {
            // Only for VoiceOver.
            Color.clear.frame(height: 1)
                .accessibilityElement()
                .accessibilityLabel(L10n.Chats.listHeading)
                .accessibilityAddTraits(.isHeader)
        } else {
            currentListHeading
        }
    }

    private var currentListHeading: some View {
        Text(L10n.Chats.listHeading)
            .font(.lexend(22, .bold, relativeTo: .title2))
            .lineSpacing(0)
            .foregroundStyle(theme.ink)
            .frame(width: 240, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, large ? 90 : 0)
            .padding(.bottom, large ? 41 : 19)
            .accessibilityAddTraits(.isHeader)
    }

    private var olderHeading: some View {
        Text(L10n.Chats.olderHeading)
            .font(.lexend(large ? 22 : 17.6, .bold, relativeTo: .title3))
            .lineSpacing(large ? 1.5 : 2)
            .foregroundStyle(theme.ink)
            .frame(width: large ? 367 : max(200, (metrics.contentWidth - 30) * 0.85), alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, large ? 88 : 32)
            .padding(.bottom, large ? 28 : 21)
            .accessibilityAddTraits(.isHeader)
    }

    /// "Filtered: Close friends · Clear" while a chat filter is on (web `.filtered-hint`).
    @ViewBuilder
    private var filteredHint: some View {
        if model.chatFilter.isActive {
            HStack(spacing: 2) {
                Text(L10n.Chats.filteredHint(filters: model.chatFilter.label))
                    .accessibilityIdentifier("chats-filtered-label")
                Text(" · ").accessibilityHidden(true)
                Button(action: clearFilter) {
                    Text(L10n.Chats.clearFilter).font(.lexend(13, .bold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Chats.clearFilter)
                .accessibilityIdentifier("chats-filter-clear")
                Spacer(minLength: 0)
            }
            .font(.lexend(13))
            .foregroundStyle(theme.muted)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chats-filtered-hint")
        }
    }

    // MARK: Rows

    /// Pinned chats, "Your turn", this week and earlier (web ChatsPage, refined).
    @ViewBuilder
    private func refinedSections(_ sections: ChatSections, now: Date) -> some View {
        if !sections.pinned.isEmpty {
            refinedRows(sections.pinned, spacing: 10, now: now).padding(.top, large ? 16 : 8)
        }
        if !sections.yourTurn.isEmpty {
            sectionHeader(.reply, L10n.Chats.yourTurn, first: sections.pinned.isEmpty)
            refinedRows(sections.yourTurn, turn: true, spacing: 10, now: now)
        }
        if !sections.recent.isEmpty {
            if !showArchived {
                sectionHeader(.messageCircle, L10n.Shell.thisWeek, first: sections.pinned.isEmpty && sections.yourTurn.isEmpty)
            }
            refinedRows(sections.recent, now: now)
        }
        if !sections.earlier.isEmpty {
            sectionHeader(.history, L10n.Shell.earlier, first: false)
            refinedRows(sections.earlier, now: now)
        }
    }

    private func sectionHeader(_ icon: LucideIcon, _ title: String, first: Bool) -> some View {
        let above: CGFloat = large ? 30 : 24
        return RefinedSectionHeader(icon: icon, title: title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, first ? (large ? 16 : 8) : above)
            .padding(.bottom, large ? 14 : 10)
    }

    @ViewBuilder
    private func refinedRows(_ chats: [ChatList.Row], turn: Bool = false, spacing: CGFloat = 0, now: Date) -> some View {
        if large {
            let column = GridItem(.flexible(), spacing: 16, alignment: .top)
            LazyVGrid(columns: [column, column], spacing: 14) {
                ForEach(chats) { entry in listRow(entry, now: now, turn: turn) }
            }
        } else {
            LazyVStack(spacing: spacing) {
                ForEach(chats) { entry in listRow(entry, now: now, turn: turn) }
            }
        }
    }

    @ViewBuilder
    private func rows(_ chats: [ChatList.Row], now: Date) -> some View {
        if large {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 22.8), GridItem(.flexible(), spacing: 22.8)], spacing: 25.6) {
                ForEach(chats) { entry in listRow(entry, now: now) }
            }
        } else {
            LazyVStack(spacing: 11.2) {
                ForEach(chats) { entry in listRow(entry, now: now) }
            }
        }
    }

    @ViewBuilder
    private func listRow(_ entry: ChatList.Row, now: Date, turn: Bool = false) -> some View {
        if let community = entry.chat.community {
            let unread = entry.channels.reduce(0) { $0 + $1.unread }
            CommunityChatRow(community: community, unread: unread, initiallyExpanded: isOpen(entry.channels),
                             photo: entry.channels.first { $0.title == "General" }?.group?.photo,
                             preview: entry.chat.messages.last?.text, time: entry.chat.messages.last?.time,
                             open: model.guest.isLive ? { model.communitySheet = .detail(community.id) } : nil) {
                ForEach(entry.channels) { channel in row(channel, now: now) }
            }
        } else {
            row(entry.chat, now: now, turn: turn)
        }
    }

    private func isOpen(_ channels: [Conversation]) -> Bool {
        guard case .chat(let id)? = model.topRoute else { return false }
        return channels.contains { $0.id == id }
    }

    private func row(_ chat: Conversation, now: Date, turn: Bool = false) -> some View {
        let muted = ChatActions.isMuted(chat, now: now)
        return ChatSwipeRow(
            chat: chat, now: now, isOpen: openRow == chat.id,
            cornerRadius: RefinedDesign.isOn ? RefinedChatRow.radius(turn: turn) : 23,
            onOpenChange: { open in
                if open { openRow = chat.id } else if openRow == chat.id { openRow = nil }
            },
            onDragBegan: {
                menuChat = nil
                if let open = openRow, open != chat.id { openRow = nil }
            },
            onAction: { action in act(action, on: chat.id) },
            onMenu: {
                openRow = nil
                animate(reduced, Motion.small(reduced:)) { menuChat = chat.id }
            },
            menuShown: menuChat == chat.id
        ) {
            ChatListItem(conversation: chat, partner: model.chatPartner(chat),
                         selected: model.topRoute == .chat(chat.id), large: large, muted: muted, inCall: model.calls?.callRunning(in: chat.id) ?? false, turn: turn) {
                // While a row is open or the menu shows, a tap only closes them.
                if openRow != nil { closeOpenRow(); return }
                if menuChat != nil { return }
                Haptics.tap()
                animate(reduced, Motion.page(reduced:)) { model.openChat(chat.id) }
            }
            .overlay(alignment: .bottomLeading) {
                if let reminder = chat.reminder {
                    ReminderChip(label: ChatActions.reminderLabel(reminder, now: now)) { act(.remind, on: chat.id) }
                        .padding(.leading, turn ? 80 : 12).padding(.bottom, turn ? 9 : 6)
                }
            }
            .overlay(alignment: .trailing) {
                if turn { replyButton(chat) }
            }
        }
        .anchorPreference(key: ChatMenuAnchorKey.self, value: .bounds) { menuChat == chat.id ? $0 : nil }
        .zIndex(openRow == chat.id ? 1 : 0)
    }

    /// "Your turn": opens the chat with the message field ready.
    private func replyButton(_ chat: Conversation) -> some View {
        RefinedRoundButton(icon: .reply, label: L10n.Chats.a11yReplyTo(name: chat.title), tone: .primary, size: 48, iconSize: 22,
                           identifier: "chat-reply-\(chat.id)") {
            if openRow != nil { closeOpenRow(); return }
            Haptics.tap()
            model.widgetComposeChat = chat.id
            animate(reduced, Motion.page(reduced:)) { model.openChat(chat.id) }
        }
        .padding(.trailing, large ? 14 : 12)
    }

    // MARK: Chat actions

    /// "Archived chats" entry (with archived chats) or, inside the archive, "‹ Chats" + title.
    @ViewBuilder
    private var archiveBar: some View {
        if showArchived {
            HStack(spacing: 12) {
                Button {
                    Haptics.tap()
                    switchArchive(false)
                } label: {
                    Text("‹ " + L10n.Common.chats).font(.lexend(16, .bold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .frame(minHeight: 40)
                        .background(Capsule().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("‹ " + L10n.Common.chats)
                .accessibilityIdentifier("archived-back")
                Text(L10n.Chats.archivedChats).font(.lexend(17.6, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .padding(.bottom, 10)
        } else if archivedCount > 0 {
            Button {
                Haptics.tap()
                switchArchive(true)
            } label: {
                HStack(spacing: 12) {
                    StrokeGlyph(path: ChatActionStyle.archive, size: 20)
                    Text(L10n.Chats.archivedChats).font(.lexend(16, .bold))
                    Spacer(minLength: 0)
                    Text("\(archivedCount)").font(.lexend(16, .semibold)).foregroundStyle(theme.muted)
                }
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .padding(.bottom, 10)
            .accessibilityLabel(L10n.Chats.a11yArchivedCount(count: archivedCount))
            .accessibilityIdentifier("archived-chats")
        }
    }

    private func switchArchive(_ archived: Bool) {
        openRow = nil
        menuChat = nil
        animate(reduced, Motion.small(reduced:)) { showArchived = archived }
    }

    private func closeOpenRow() {
        if openRow != nil { openRow = nil }
        if menuChat != nil { animate(reduced, Motion.small(reduced:)) { menuChat = nil } }
    }

    /// One chat action from a swipe, a revealed button, the menu or the reminder chip.
    private func act(_ action: ChatAction, on id: String) {
        openRow = nil
        menuChat = nil
        var next: ChatActionDialog.Kind?
        animate(reduced, Motion.small(reduced:)) { next = model.chatAction(action, on: id) }
        if let next {
            animate(reduced, Motion.small(reduced:)) { dialog = ChatActionDialog(kind: next, chatId: id) }
        }
    }

    private func closeDialog() {
        animate(reduced, Motion.small(reduced:)) { dialog = nil }
    }

    @ViewBuilder
    private func dialogView(_ kind: ChatActionDialog.Kind, chat: Conversation, now: Date) -> some View {
        switch kind {
        case .delete:
            DeleteChatDialog(chat: chat, everywhere: model.deletesEverywhere(chat.id), close: closeDialog) {
                closeDialog()
                animate(reduced, Motion.small(reduced:)) { model.deleteChat(chat.id) }
            }
        case .mute:
            MuteChatDialog(chat: chat, close: closeDialog) { choice in
                closeDialog()
                model.muteChat(chat.id, choice)
            }
        case .remind:
            RemindChatDialog(chat: chat, now: now, close: closeDialog, apply: { date in
                closeDialog()
                model.setChatReminder(chat.id, at: date)
            }, invalid: { model.notify(L10n.Chats.reminderPast) })
        }
    }

    /// The actions menu under the row's "⋯" (right-aligned to the row, kept on screen); a tap
    /// outside closes it.
    private func menu(_ chat: Conversation, row: CGRect, in size: CGSize, now: Date) -> some View {
        let width: CGFloat = 220
        let height = ChatActionsMenu.height
        let x = min(max(8, row.maxX - 8 - width), size.width - width - 8)
        let below = row.midY + 20
        let y = below + height + 8 <= size.height ? below : max(8, row.minY - height + 20)
        return ZStack(alignment: .topLeading) {
            OverlayBackdrop(close: closeOpenRow)
            ChatActionsMenu(chat: chat, now: now) { action in act(action, on: chat.id) }
                .offset(x: x, y: y)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Only "Unread only" is on: nothing unread is a good thing.
    private var caughtUp: Bool { (model.chatFilter.unread || model.chatFilter.unanswered) && model.chatFilter.who == .all }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text(caughtUp ? L10n.Chats.emptyCaughtUp : L10n.Chats.emptyNoMatch)
                .font(.lexend(17.6, .bold))
                .foregroundStyle(theme.ink)
            Text(caughtUp && model.chatFilter.unanswered ? L10n.Chats.emptyUnansweredBody
                 : caughtUp ? L10n.Chats.emptyUnreadBody
                 : model.chatFilter.isActive ? L10n.Chats.emptyFilteredBody : L10n.Chats.emptySearchBody)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chats-empty")
    }

    // MARK: Actions

    /// Back to All (the hint's Clear and the panel's Reset filters).
    private func clearFilter() {
        animate(reduced, Motion.small(reduced:)) { model.chatFilter.clear() }
    }

    private func takePendingAdd() {
        guard model.pendingAdd == .chats else { return }
        model.pendingAdd = nil
        animate(reduced, Motion.small(reduced:)) { chooserOpen = true }
    }

    private func closeChooser() {
        animate(reduced, Motion.small(reduced:)) { chooserOpen = false }
    }

    private func openNewGroup() {
        animate(reduced, Motion.small(reduced:)) {
            chooserOpen = false
            newGroupOpen = true
        }
    }
}

// MARK: - List item

/// One conversation card (web `ChatListItem`).
/// The new device's transfer (docs/specs/media-sync.md §3): text and a progress bar; it carries
/// on in the background and goes when the core says the transfer is done.
struct MediaTransferBanner: View {
    @Environment(\.theme) private var theme
    let status: MediaTransferStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(status.text).font(.lexend(13.6, .medium)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("media-transfer-text")
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.line)
                    Capsule().fill(theme.accent).frame(width: max(6, proxy.size.width * CGFloat(status.percent) / 100))
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.text)
        .accessibilityValue(L10n.Verification.a11yPercent(percent: L10nFormat.number(status.percent)))
        .accessibilityIdentifier("media-transfer-banner")
    }
}

private struct CommunityChatRow<Channels: View>: View {
    @Environment(\.theme) private var theme
    @State private var expanded: Bool
    let community: ChatCommunity
    let unread: Int
    let photo: Data?
    let preview: String?
    let time: String?
    let open: (() -> Void)?
    @ViewBuilder let channels: () -> Channels

    init(community: ChatCommunity, unread: Int, initiallyExpanded: Bool,
         photo: Data? = nil, preview: String? = nil, time: String? = nil, open: (() -> Void)? = nil,
         @ViewBuilder channels: @escaping () -> Channels) {
        self.community = community
        self.unread = unread
        self.channels = channels
        self.photo = photo
        self.preview = preview
        self.time = time
        self.open = open
        _expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(spacing: 8) {
            Button { if let open { open() } else { expanded.toggle() } } label: {
                HStack(spacing: 12) {
                    Group {
                        if let image = PlatformImage.image(photo) { image.resizable().scaledToFill() }
                        else { IconView(.people, width: 26, height: 26) }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(community.title).font(.lexend(16, .semibold))
                        if let preview { Text(preview).font(.lexend(12)).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let time { Text(time).font(.lexend(11)).foregroundStyle(theme.muted) }
                    if unread > 0 {
                        Text(unread, format: .number)
                            .font(.lexend(12, .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .frame(minWidth: 22)
                            .background(theme.accent, in: Capsule())
                            .accessibilityLabel(L10n.Chats.a11yRowUnread(count: unread))
                    }
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 15)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 60)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: theme.shadow, radius: 9, y: 5)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityValue(expanded ? L10n.Spaces.a11yExpanded : L10n.Spaces.a11yCollapsed)
            .accessibilityIdentifier("community-chat-" + community.id)
            if expanded && open == nil {
                VStack(spacing: 8, content: channels)
                    .padding(.leading, 12)
            }
        }
    }
}

struct ChatListItem: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let conversation: Conversation
    let partner: Person?
    var selected = false
    var large = false
    /// Indicators from the chat actions (web `pinned`/`muted` props).
    var muted = false
    /// A call is running in this chat (web `.row-call`).
    var inCall = false
    /// Refined list, "Your turn": a card with room for the round reply button beside it.
    var turn = false
    let open: () -> Void

    /// Someone else wrote last: a slim bar on the leading edge and a reply arrow by the time, in
    /// the palette's calm success colour (web `.chat-item.unanswered`), apart from the unread badge.
    private var unanswered: Bool { ReplyReminders.isUnanswered(conversation) }

    /// The last message's line; a voice message shows its transcript ("🎤 0:07 · Hey, are we…",
    /// docs/specs/voice-transcription.md "Previews"), else "Voice message · 0:07".
    private var previewText: String {
        ChatList.preview(conversation, name: { model.person($0)?.name ?? L10n.Chats.someone },
                         transcript: { model.transcript(for: $0, index: $1)?.text })
    }

    private var voiceKey: String? {
        ChatList.lastVoiceIndex(conversation).flatMap { index in MessageSummaries.lastVisible(conversation.messages).map { "\($0.id)/\(index)" } }
    }

    private func loadVoiceTranscript() async {
        guard let index = ChatList.lastVoiceIndex(conversation), let last = MessageSummaries.lastVisible(conversation.messages),
              model.transcript(for: last, index: index) == nil else { return }
        await TranscriptStore.shared.load(conversation.id, live: model.guest.live)
        model.ensureTranscript(for: last, index: index)
    }

    var body: some View {
        Button(action: open) {
            if RefinedDesign.isOn { refined } else { current }
        }
        .buttonStyle(.pressableFlat)
        .onPinchOpen(open)
        .accessibilityLabel(ChatList.accessibilityLabel(conversation, muted: muted) + (inCall ? L10n.Chats.a11yRowCall : ""))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        // The last message's line (web `aria-describedby` on the excerpt).
        .accessibilityValue(ChatList.previewLoading(conversation) ? "" : previewText)
        .accessibilityIdentifier("chat-\(conversation.id)")
    }

    private var refined: some View {
        RefinedChatRow(conversation: conversation, partner: partner, preview: previewText, selected: selected, large: large,
                       muted: muted, unanswered: unanswered, inCall: inCall, turn: turn)
            .padding(.bottom, turn && conversation.reminder != nil ? 26 : 0)
            .background(turn ? theme.surface : .clear, in: RoundedRectangle(cornerRadius: RefinedChatRow.radius(turn: turn), style: .continuous))
            .task(id: voiceKey) { await loadVoiceTranscript() }
            .onChange(of: previewText) { model.scheduleChatListSave() }
    }

    private var current: some View {
        HStack(spacing: large ? 14.4 : 12) {
            if GroupChats.isGroup(conversation) {
                GroupAvatar(conversation: conversation, size: large ? 80.4 : 67)
            } else {
                Avatar(path: partner?.avatar, size: large ? 80.4 : 67, id: partner?.id, name: partner?.name)
                    .overlay(alignment: .bottomTrailing) { if inCall { ChatRowCallIndicator() } }
            }
            copy
        }
        .padding(.vertical, large ? 14 : 12)
        .padding(.horizontal, large ? 14 : 13.6)
        .frame(maxWidth: .infinity, minHeight: large ? 111.6 : 93, alignment: .leading)
        .background(card)
        .overlay(alignment: .bottomTrailing) { badge }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 5.6) {
            HStack(alignment: .firstTextBaseline, spacing: 6.4) {
                Text(conversation.title)
                    .font(.lexend(large ? 19.2 : 14.4, .bold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if conversation.pinned == true {
                    SVGShape(ChatActionStyle.pin, viewBox: CGSize(width: 24, height: 24))
                        .fill(Color.hex(0xe07b1a))
                        .frame(width: 14, height: 14)
                        .accessibilityHidden(true)
                        .accessibilityIdentifier("row-flag-pinned")
                }
                if muted {
                    StrokeGlyph(path: ChatActionStyle.mute, size: 14, lineWidth: 2)
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("row-flag-muted")
                }
                if unanswered {
                    StrokeGlyph(path: ChatActionStyle.reply, size: 14, lineWidth: 2.2)
                        .foregroundStyle(theme.success)
                        .accessibilityIdentifier("row-flag-waiting")
                }
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(ChatList.time(conversation, now: context.date))
                        .accessibilityIdentifier("chat-list-time")
                }
                    .font(.lexend(large ? 14 : 10.72))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
                    .fixedSize()
            }
            if ChatList.previewLoading(conversation) {
                SkeletonBar(width: 0.8, height: 12.8, shimmer: false)
                    .padding(.top, 3.2)
                    .accessibilityLabel(L10n.Chats.a11yLoadingLast)
                    .accessibilityIdentifier("chat-preview-loading")
            } else {
                Text(previewText)
                    .font(conversation.messages.last?.details?.deleted == true ? .system(size: 16).italic() : .lexend(16))
                    .foregroundStyle(theme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .padding(.trailing, 6.4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A voice message without its own transcript: this account's saved one, or
                    // the fallback made on this device; the line updates once it exists.
                    .task(id: voiceKey) { await loadVoiceTranscript() }
                    .onChange(of: previewText) { model.scheduleChatListSave() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        return shape
            .fill(selected ? theme.accentSoft : theme.surface)
            .overlay(alignment: .leading) {
                if unanswered {
                    Rectangle().fill(theme.success).frame(width: 3)
                        .accessibilityIdentifier("row-waiting-bar")
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(selected ? theme.accent : Color.clear, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
    }

    @ViewBuilder
    private var badge: some View {
        if conversation.unread > 0 {
            Text("\(conversation.unread)")
                .font(.lexendFixed(10.4, .bold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 5)
                .frame(minWidth: 19.2, minHeight: 19.2)
                .background(Capsule().fill(theme.accent))
                .padding(11.4)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Filter options

/// The chats options inside the shared filter panel: whose chats (All, Close friends, People
/// you've met, Groups), "N conversations" and the "Unread only" toggle (web `.chat-who` tabs
/// and `.filter-row`). The choice lives in `AppModel.chatFilter`.
struct ChatsFilterOptions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let count: Int

    private var unread: Bool { model.chatFilter.unread }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            whoOptions
            unreadRow
        }
    }

    private var whoOptions: some View {
        FilterOptionGroup {
            ForEach(ChatFilter.Who.allCases, id: \.self) { who in
                FilterChip(title: who.label, selected: model.chatFilter.who == who, identifier: "chats-who-\(who.rawValue)") {
                    model.chatFilter.who = who
                }
            }
        }
        .accessibilityLabel(L10n.Chats.a11yShowChatsWith)
    }

    /// "N conversations" and the toggles on one row; the toggles wrap below when narrow (web
    /// `.filter-row` with `.filter-toggles`).
    private var unreadRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                countLabel
                Spacer(minLength: 0)
                toggles
            }
            VStack(alignment: .trailing, spacing: 10) {
                countLabel.frame(maxWidth: .infinity, alignment: .leading)
                toggles
            }
        }
    }

    private var countLabel: some View {
        Text(L10n.Chats.conversationCount(count: count)).font(.lexend(11.2)).foregroundStyle(theme.muted)
            .lineLimit(1).fixedSize()
    }

    private var toggles: some View {
        HStack(spacing: 6) {
            toggle("Unread only", on: unread, identifier: "chats-unread-toggle") {
                IconView(.chatFilter, size: 20).opacity(0.7)
            } action: { model.chatFilter.unread.toggle() }
            // Waiting for your reply (web `.unanswered-filter`).
            toggle("Unanswered", on: model.chatFilter.unanswered, identifier: "chats-unanswered-toggle") {
                StrokeGlyph(path: ChatActionStyle.reply, size: 16, lineWidth: 2).opacity(0.7)
            } action: { model.chatFilter.unanswered.toggle() }
        }
        .fixedSize()
    }

    private func toggle<Icon: View>(_ title: String, on: Bool, identifier: String, @ViewBuilder icon: () -> Icon,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                icon()
                Text(title).font(.lexend(12.8)).lineLimit(1)
            }
            .foregroundStyle(on ? theme.accent : theme.ink)
            .padding(.horizontal, 10).padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(toggleBackground(on))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    private func toggleBackground(_ on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return shape.fill(on ? theme.accentSoft : theme.surfaceSoft)
            .overlay(shape.strokeBorder(on ? theme.accent : Color.clear, lineWidth: 1))
    }
}

// MARK: - New chat chooser

/// "Say hello to someone": search your people and open (or start) a one-to-one chat.
struct NewChatChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void
    /// Opens "New group" (web: the chooser's first entry).
    var newGroup: (() -> Void)? = nil
    var newCommunity: (() -> Void)? = nil
    @FocusState private var directSearchFocused: Bool
    @State private var choosingDirect = false
    @State private var query = ""

    /// Real connections only (no demo filler), the newest not-yet-chatted first (ChatCandidates.swift,
    /// web lib/chat-candidates.ts).
    private var people: [Person] {
        ChatCandidates.order(model.state.people, chats: model.state.conversations, search: query,
                             live: model.guest.isLive, now: Date())
    }

    var body: some View {
        chooser
            .holdsSectionModal()
            .task { await model.guest.live?.refreshPlanLimits() }
    }

    private func communityChooserEntry(_ title: String, icon: ShIcon, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconView(icon, width: 22, height: 22)
                    .foregroundStyle(theme.accent)
                    .frame(width: 44.8, height: 44.8)
                    .background(Circle().fill(theme.page))
                Text(title).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                Spacer(minLength: 0)
            }
            .padding(11.2)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.accentSoft))
        }
        .buttonStyle(.pressable)
        .padding(.bottom, 12)
    }

    private var chooser: some View {
        BottomSheet(maxWidth: 448, close: close) { dialog }
    }

    private var dialog: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.Chats.chooserTitle).font(.lexend(19.2, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("×").font(.lexend(24)).foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Chats.a11yCloseChooser)
                .accessibilityIdentifier("close-chooser")
            }
            .padding(.bottom, 24)
            if newCommunity != nil && !choosingDirect {
                communityChooserEntry(L10n.Groups.communityNewChat, icon: .chats) {
                    choosingDirect = true
                    directSearchFocused = true
                }
            }
            if let newGroup, model.canStartGroups, !choosingDirect {
                Button {
                    Haptics.tap()
                    newGroup()
                } label: {
                    HStack(spacing: 12) {
                        StrokeGlyph(path: "M9 4.8a3.2 3.2 0 1 0 0 6.4 3.2 3.2 0 1 0 0-6.4M3.5 19c.6-3.2 2.9-5 5.5-5s4.9 1.8 5.5 5M18 8v6M15 11h6", size: 22, lineWidth: 1.8)
                            .foregroundStyle(theme.accent)
                            .frame(width: 44.8, height: 44.8)
                            .background(Circle().fill(theme.page))
                        VStack(alignment: .leading, spacing: 3.2) {
                            Text(L10n.Groups.newGroup).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                            Text(L10n.Groups.newGroupHint).font(.lexend(11.2)).foregroundStyle(theme.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(11.2)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Groups.newGroup)
                .accessibilityIdentifier("chooser-new-group")
                .padding(.bottom, 16)
            } else if newGroup != nil && !model.canStartGroups {
                Text(L10n.Groups.newGroupLocked)
                    .font(.lexend(12)).foregroundStyle(theme.muted)
                    .padding(.bottom, 16)
                    .accessibilityIdentifier("chooser-new-group-locked")
            }
            if let newCommunity, !choosingDirect {
                communityChooserEntry(L10n.Groups.newCommunity, icon: .people, action: newCommunity)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Chats.searchPeople).font(.lexend(12)).foregroundStyle(theme.ink)
                TextField("", text: $query, prompt: Text(L10n.Chats.searchPlaceholder).foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel(L10n.Chats.searchPeople)
                    .accessibilityIdentifier("chooser-search")
                    .focused($directSearchFocused)
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    if people.isEmpty {
                        Text(L10n.Chats.noPeopleMatch).font(.lexend(12.8)).foregroundStyle(theme.muted)
                            .frame(maxWidth: .infinity).padding(.vertical, 16)
                    }
                    ForEach(people) { person in option(person) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .padding(.top, 16)
        }
        .padding(24)
        .frame(maxHeight: 640)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.page))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("new-chat-chooser")
    }

    private func option(_ person: Person) -> some View {
        Button {
            Haptics.tap()
            close()
            animate(reduced, Motion.page(reduced:)) { model.startChat(with: person.id) }
        } label: {
            HStack(spacing: 12) {
                PersonPhoto(person: person, size: 44.8)
                VStack(alignment: .leading, spacing: 3.2) {
                    Text(person.name).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                    Text("@\(person.handle)").font(.lexend(11.2)).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
                Text("↗").font(.lexend(16)).foregroundStyle(theme.accent).accessibilityHidden(true)
            }
            .padding(11.2)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Chats.a11yChatWith(name: person.name))
        .accessibilityIdentifier("chooser-\(person.id)")
    }
}

/// The chat list while the first sync runs and this device has no cached list yet
/// (docs/specs/chat-list.md; web ChatListSkeleton): rows with the real rows' footprint.
struct ChatListSkeleton: View {
    @Environment(\.theme) private var theme
    var large = false
    var rows = 6

    var body: some View {
        LazyVStack(spacing: 11.2) {
            ForEach(0..<rows, id: \.self) { index in
                HStack(spacing: 12) {
                    Circle().fill(theme.muted.opacity(0.2)).modifier(SkeletonShimmer())
                        .frame(width: large ? 80.4 : 67, height: large ? 80.4 : 67)
                    VStack(alignment: .leading, spacing: 9.6) {
                        SkeletonBar(width: 0.44 + Double((index * 17) % 30) / 100, height: 15.2)
                        SkeletonBar(width: 0.62 + Double((index * 23) % 30) / 100, height: 13.6)
                    }
                }
                .padding(.vertical, large ? 14 : 12)
                .padding(.horizontal, large ? 14 : 13.6)
                .frame(maxWidth: .infinity, minHeight: large ? 111.6 : 93, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 23, style: .continuous).fill(theme.surface)
                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Chats.loadingChats)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("chats-loading")
    }
}

/// A rounded placeholder line, `width` as a share of the space it gets.
struct SkeletonBar: View {
    @Environment(\.theme) private var theme
    var width: Double
    var height: CGFloat
    /// The row's pending last-message line stays still (web `.excerpt-pending`).
    var shimmer = true

    var body: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                .fill(theme.muted.opacity(0.2))
                .modifier(SkeletonShimmer(enabled: shimmer))
                .frame(width: proxy.size.width * width, height: height)
        }
        .frame(height: height)
    }
}

/// The sweep across skeleton shapes (web `@keyframes chat-skeleton`, 1.4 s); none with reduced motion.
struct SkeletonShimmer: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    var enabled = true

    func body(content: Content) -> some View {
        if reduced || !enabled {
            content
        } else {
            content.overlay {
                TimelineView(.animation) { context in
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                    GeometryReader { proxy in
                        LinearGradient(colors: [.clear, theme.surface.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.4)
                            .offset(x: (phase * 1.4 - 0.4) * proxy.size.width)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}
