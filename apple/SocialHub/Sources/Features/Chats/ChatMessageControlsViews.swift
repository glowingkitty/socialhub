// Web counterparts: ChatMessageActions.tsx, ChatMessageActions.css, MessageBubble.tsx.
import SwiftUI
import SocialHubKit
#if os(macOS)
import AppKit
#endif

enum MessageControlPanel: Hashable {
    case actions(String), edit(String), forward([String]), delete([String]), clear, reaction(String, String)
}

struct ChatControlButton: View {
    @Environment(\.theme) private var theme
    let title: String
    var emphasized = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.lexend(13, .medium)).lineLimit(1)
                .foregroundStyle(emphasized ? theme.inverse : theme.ink)
                .padding(.horizontal, 12).frame(minHeight: 36)
                .background(Capsule().fill(emphasized ? theme.accent : theme.surfaceStrong))
                .overlay(Capsule().strokeBorder(theme.line))
        }
        .buttonStyle(.pressable)
    }
}

struct ChatMessageQuote: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let original: Message?
    var replyDraft = false
    var jump: () -> Void

    var body: some View {
        Button(action: jump) {
            HStack(spacing: 8) {
                if let original, original.details?.expiry == nil,
                   let media = original.media?.first, let image = PlatformImage.image(ChatMediaImaging.data(media.blur)) {
                    image.resizable().scaledToFill().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    if let original {
                        let name = original.authorId == "me" ? L10n.Calls.groupSelf : model.person(original.authorId)?.name ?? L10n.Chats.someone
                        Text(replyDraft ? (original.authorId == "me" ? L10n.Chats.replyToYou : L10n.Chats.replyTo(name: name)) : name).font(.lexend(12, .bold)).lineLimit(1)
                        Text(original.text.isEmpty ? "Media" : String(original.text.split(separator: "\n").first ?? ""))
                            .font(.lexend(12)).lineLimit(1)
                    } else { Text(L10n.Chats.quoteUnavailable).font(.lexend(12)) }
                }
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.surfaceStrong))
        }
        .buttonStyle(.pressable)
        .disabled(original == nil)
        .accessibilityIdentifier(replyDraft ? "chat-reply-preview" : "chat-reply-quote")
    }
}

struct ChatExpiryIndicator: View {
    let message: Message
    var open: (() -> Void)? = nil
    var expire: (() -> Void)? = nil

    var body: some View {
        if let expiry = message.details?.expiry {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let once = expiry.policy.kind == .once
                if expiry.expired(at: context.date) {
                    Label(once ? L10n.Chats.mediaViewed : L10n.Chats.mediaExpired, systemImage: once ? "flame.fill" : "timer")
                        .font(.lexend(12)).accessibilityIdentifier("chat-media-expired")
                        .task { expire?() }
                } else if expiry.status == .opened {
                    if !once, let end = expiry.endsAt {
                        Label(ChatMediaLogic.clock(ceil(end.timeIntervalSince(context.date))), systemImage: "timer")
                            .font(.lexend(12)).accessibilityIdentifier("chat-media-countdown")
                    }
                } else {
                    Button(action: { open?() }) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.22))
                            if let image = PlatformImage.image(ChatMediaImaging.data(message.media?.first?.blur)) {
                                image.resizable().scaledToFill().blur(radius: 12).brightness(-0.2)
                            }
                            Label(once ? L10n.Chats.viewOnce : L10n.Chats.timedMedia, systemImage: once ? "flame.fill" : "timer")
                                .font(.lexend(14, .bold)).foregroundStyle(.white)
                        }
                        .frame(width: 164, height: 82).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.pressable)
                    .disabled(expiry.status == .sent || open == nil)
                    .accessibilityIdentifier(once ? "chat-media-view-once" : "chat-media-timed")
                }
            }
        }
    }
}

struct ChatMessageControlSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let panel: MessageControlPanel
    let chat: Conversation
    var anchor: CGRect?
    /// The visible region (below the header, above the tab bar and keyboard); MessageMenuLayout.
    var area: CGRect? = nil
    /// A copy of the message, lifted above the blur at most 40% of the area tall.
    var preview: AnyView? = nil
    var hasVoiceTranscript = false
    let close: () -> Void
    let show: (MessageControlPanel) -> Void
    let reply: (Message) -> Void
    let select: (Message) -> Void
    let selectText: (Message) -> Void
    let report: (Message) -> Void
    let react: (Message, String, Bool) -> Void
    let submit: (ChatMessageAction) async throws -> Void
    let forward: ([Message], Set<String>) async throws -> Void
    @State private var menuHeight: CGFloat = 340
    @State private var fadeTop = false
    @State private var fadeBottom = false
    @State private var edited = ""
    @State private var browseEmoji = false
    @State private var query = ""
    @State private var destinations: Set<String> = []
    @State private var busy = false
    @State private var error: String?
    #if os(macOS)
    @FocusState private var menuFocused: Bool
    #endif

    private let quick = [("❤️", L10n.Chats.reactionHeart), ("👍", L10n.Chats.reactionThumbsUp), ("😂", L10n.Chats.reactionLaugh), ("😮", L10n.Chats.reactionWow), ("😢", L10n.Chats.reactionSad)]
    private func message(_ id: String) -> Message? { chat.messages.first { $0.id == id } }
    private func messages(_ ids: [String]) -> [Message] { chat.messages.filter { ids.contains($0.id) } }

    var body: some View {
        ZStack {
            if let anchor {
                GeometryReader { proxy in
                    let size = proxy.size
                    let width = min(278, max(1, size.width - 16))
                    let visible = area ?? CGRect(x: 8, y: 8, width: max(0, size.width - 16), height: max(0, size.height - 16))
                    let own: Bool = { if case let .actions(id) = panel { return message(id)?.authorId == "me" }; return false }()
                    let hasMedia: Bool = {
                        if case let .actions(id) = panel { return message(id)?.media?.contains(where: ChatMediaLogic.isVisual) == true }
                        return false
                    }()
                    let layout = MessageMenuLayout.place(message: anchor, menuSize: CGSize(width: width, height: menuHeight),
                                                         in: visible, own: own, media: hasMedia)
                    OverlayBackdrop(tint: Color.black.opacity(0.15), close: close)
                    if let preview { lifted(preview, width: anchor.width, layout: layout) }
                    ScrollView {
                        measuredCard
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: [Bool].self) { geometry in
                        let offset = geometry.contentOffset.y + geometry.contentInsets.top
                        return [offset > 1, geometry.contentSize.height - geometry.visibleRect.maxY > 1]
                    } action: { _, edges in
                        fadeTop = edges[0]
                        fadeBottom = edges[1]
                    }
                    .mask { scrollFade(height: layout.menu.height, top: layout.menuScrolls && fadeTop, bottom: layout.menuScrolls && fadeBottom) }
                    .frame(width: layout.menu.width, height: layout.menu.height)
                    .contentShape(Rectangle())
                    // Offset (not position) keeps the buttons' accessibility frames where they are drawn;
                    // the outer frame has no content shape, so taps beside the card still reach the backdrop.
                    .offset(x: layout.menu.minX, y: layout.menu.minY)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                OverlayBackdrop(tint: Color.black.opacity(0.35), close: close)
                ViewThatFits(in: .vertical) {
                    card
                    ScrollView { card }.scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxWidth: 420, maxHeight: 390)
                .background(cardSurface)
                .padding(10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-message-dialog")
        .onAppear { if case let .edit(id) = panel { edited = message(id)?.text ?? "" } }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let down = value.translation.height
            if isActions && down > 48 && down > abs(value.translation.width) * 1.35 { close() }
        })
        .accessibilityAction(.escape, close)
        #if os(macOS)
        .focusable(isActions)
        .focusEffectDisabled()
        .focused($menuFocused)
        .onAppear { if isActions { menuFocused = true } }
        .onExitCommand(perform: close)
        #endif
        .onKeyPress(.escape) { close(); return .handled }
    }

    private var isActions: Bool { if case .actions = panel { return true }; return false }
    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: 16).fill(theme.surface)
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line))
            .shadow(color: theme.buttonShadow, radius: 5, y: 2)
    }

    /// The message copy above the blur: the start of a long message, fading out, never a hard slice.
    private func lifted(_ preview: AnyView, width: CGFloat, layout: MessageMenuLayout) -> some View {
        let height = layout.preview.height
        let fadeStart: CGFloat = layout.previewClipped ? max(0, 1 - 56 / max(height, 1)) : 1
        return preview
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, height: height, alignment: .top)
            .clipped()
            .mask {
                LinearGradient(stops: [
                    .init(color: .black, location: 0), .init(color: .black, location: fadeStart),
                    .init(color: layout.previewClipped ? .clear : .black, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .offset(x: layout.preview.minX, y: layout.preview.minY)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// A soft fade at each edge of the scrolling menu where more items are.
    private func scrollFade(height: CGFloat, top: Bool, bottom: Bool) -> some View {
        let edge = min(0.45, 40 / max(height, 1))
        return LinearGradient(stops: [
            .init(color: top ? .clear : .black, location: 0), .init(color: .black, location: top ? edge : 0),
            .init(color: .black, location: bottom ? 1 - edge : 1), .init(color: bottom ? .clear : .black, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }

    private var measuredCard: some View {
        card.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { menuHeight = $0 }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            contents
            if let error { Text(error).font(.lexend(13)).foregroundStyle(theme.ink) }
            if !isActions { ChatControlButton(title: L10n.Common.close, action: close).disabled(busy) }
        }
        .padding(isActions ? 6 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func title(_ text: String) -> some View { Text(text).font(.lexend(17, .bold)).foregroundStyle(theme.ink) }
    private func perform(_ job: @escaping @MainActor () async throws -> Void) {
        busy = true; error = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await job(); close() }
            catch { self.error = CoreErrors.message(error, fallback: L10n.Chats.messagesUpdateError) }
        }
    }

    @ViewBuilder private var contents: some View {
        switch panel {
        case let .actions(id):
            if let message = message(id) { actions(message) }
        case let .edit(id):
            title(L10n.Chats.editMessage)
            TextField(L10n.Chats.editMessage, text: $edited, axis: .vertical)
                .font(.lexend(16)).padding(8).background(theme.surfaceSoft).accessibilityIdentifier("chat-message-edit")
            ChatControlButton(title: L10n.Chats.saveEdit, emphasized: true) {
                perform { try await submit(.edit(id, edited.trimmingCharacters(in: .whitespacesAndNewlines))) }
            }.disabled(edited.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
        case let .forward(ids):
            title(L10n.Chats.forwardMessages)
            TextField(L10n.Chats.searchChats, text: $query).font(.lexend(16)).padding(8).background(theme.surfaceSoft)
            ForEach(model.state.conversations.filter { chat in
                chat.group?.pending != true && chat.request == nil && (query.isEmpty || chat.title.localizedCaseInsensitiveContains(query))
            }) { target in
                Button {
                    if destinations.contains(target.id) { destinations.remove(target.id) } else { destinations.insert(target.id) }
                } label: {
                    Label(target.title, systemImage: destinations.contains(target.id) ? "checkmark.circle.fill" : "circle")
                        .font(.lexend(14)).foregroundStyle(theme.ink).padding(.vertical, 4)
                }
                .buttonStyle(.pressable)
            }
            ChatControlButton(title: L10n.Chats.forward, emphasized: true) {
                perform { try await forward(messages(ids), destinations) }
            }.disabled(destinations.isEmpty || busy || !messages(ids).allSatisfy(\.mayForward))
        case let .delete(ids):
            title(L10n.Chats.deleteMessages)
            let unsent = !ids.isEmpty && messages(ids).allSatisfy(\.isUnsent)
            ChatControlButton(title: unsent ? L10n.Chats.deleteUnsent : L10n.Chats.deleteForMe) { perform { try await submit(.hide(ids)) } }.disabled(busy)
            if !ids.isEmpty && messages(ids).allSatisfy(\.mayDelete) {
                ChatControlButton(title: L10n.Chats.deleteForEveryone) {
                    perform { for id in ids { try await submit(.delete(id)) } }
                }.disabled(busy)
            }
        case .clear:
            title(L10n.Chats.clearChat)
            Text(L10n.Chats.clearConfirm).font(.lexend(14))
            ChatControlButton(title: L10n.Chats.clearForEveryone) {
                perform { try await submit(.clear(chat.messages.compactMap { $0.details?.sequence }.max() ?? 0)) }
            }.disabled(busy)
        case let .reaction(id, emoji):
            title("Reactions")
            if let message = message(id), let reaction = message.details?.reactions?.first(where: { $0.id == emoji }) {
                ForEach(reaction.people) { person in
                    Text("\(emoji) \(person.id == "me" ? "You" : model.person(person.id)?.name ?? person.name)")
                        .font(.lexend(14))
                }
                if reaction.mine {
                    ChatControlButton(title: L10n.Chats.removeMyReaction) {
                        close()
                        react(message, emoji, false)
                    }
                }
            }
        }
    }

    @ViewBuilder private func actions(_ message: Message) -> some View {
        if message.callTranscript != nil {
            // A call card: only "Summarize" (web `summaryOnly`).
            if let row = summarizeRow(message) {
                VStack(alignment: .leading, spacing: 0) { row }
                    .padding(4).frame(maxWidth: 320).background(cardSurface).frame(maxWidth: .infinity)
            }
        } else {
            messageActions(message)
        }
    }

    /// "Summarize" / "Summarize again" (Marco, 14 Dec 2026): only with an on-device model; while one is
    /// being made it is greyed out. The view holding the text starts the work (MessageSummaryStore).
    private func summarizeRow(_ message: Message) -> AnyView? {
        guard OnDeviceSummary.model != nil, !message.isUnsent, message.details?.deleted != true,
              message.details?.expiry == nil else { return nil }
        let key: String
        let again: Bool
        if let call = message.callTranscript?.call {
            key = MessageSummaryStore.key(chat.id, message.id, "call")
            again = chat.messages.contains { $0.callSummary?.model != "apple" && $0.callSummary?.call == call }
        } else if let part = MessageSummaries.part(of: message) {
            key = MessageSummaryStore.key(chat.id, message.id, part)
            again = MessageSummaries.shared(chat.messages)["\(message.id)/\(part)"] != nil
                || message.media?.contains { MessageSummaries.isPDF($0) && $0.summary?.isEmpty == false } == true
        } else {
            return nil
        }
        let store = MessageSummaryStore.shared
        let shown = again || { if case .done = store.state(key) { return true }; return false }()
        return AnyView(actionRow(shown ? L10n.Chats.actionSummarizeAgain : L10n.Chats.actionSummarize, icon: .summarize) {
            store.request(key)
            close()
        }
        .disabled(store.isWorking(key)))
    }

    /// Only when a name in its transcript was corrected on this device; above "Summarize again".
    private func restoreRow(_ message: Message) -> AnyView? {
        let keys = (message.media ?? []).indices.filter { index in
            let original = model.transcript(for: message, index: index)?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return original.map { NameCorrections.shared.corrected(TranscriptStore.key(message.id, index), original: $0) != nil } ?? false
        }.map { TranscriptStore.key(message.id, $0) }
        guard !keys.isEmpty else { return nil }
        return AnyView(actionRow(L10n.Voice.restoreOriginal, icon: .history) {
            keys.forEach(NameCorrections.shared.restore)
            close()
        })
    }

    @ViewBuilder private func messageActions(_ message: Message) -> some View {
        if !message.isUnsent && message.details?.deleted != true {
            HStack(spacing: 4) {
                ForEach(quick.indices, id: \.self) { index in
                    let (emoji, name) = quick[index]
                    let active = message.details?.reactions?.contains { $0.emoji == emoji && $0.mine } ?? false
                    Button { toggleReaction(message, emoji) } label: {
                        Text(emoji).font(.system(size: 22))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(active ? theme.surfaceStrong : Color.clear))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
                ChatControlButton(title: "+") { browseEmoji.toggle() }.accessibilityLabel(L10n.Chats.a11yMoreEmoji)
            }
            .padding(5)
            .frame(maxWidth: 320)
            .background(cardSurface)
            .frame(maxWidth: .infinity)
            if browseEmoji {
                VStack {
                    TextField(L10n.Chats.searchEmoji, text: $query).font(.lexend(16)).padding(8).background(theme.surfaceSoft)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 36))]) {
                            ForEach(Array(EmojiLookup.search(query, in: model.fixtures.emojiCategories).prefix(100)), id: \.char) { item in
                                ChatControlButton(title: item.char) { toggleReaction(message, item.char) }.accessibilityLabel(item.name)
                            }
                        }
                    }
                    .frame(maxHeight: 160)
                }
                .padding(6).frame(maxWidth: 320).background(cardSurface)
                .frame(maxWidth: .infinity)
            }
        }
        let visible = !message.isUnsent && message.details?.deleted != true && message.details?.expiry == nil
        VStack(alignment: .leading, spacing: 0) {
            if visible {
                actionRow(L10n.Chats.actionReply, icon: .reply) { reply(message); close() }
                if !message.text.isEmpty {
                    actionRow(L10n.Common.copy, icon: .copy) { Pasteboard.copy(message.text); close() }
                }
            }
            if message.mayEdit { actionRow(L10n.Common.edit, icon: .edit) { show(.edit(message.id)) } }
            if visible {
                let pinned = message.details?.pinnedAt != nil
                actionRow(pinned ? L10n.Chats.actionUnpin : L10n.Chats.actionPin, icon: pinned ? .unpin : .pin) { perform { try await submit(.pin(message.id, !pinned)) } }
            }
            if message.mayForward { actionRow(L10n.Chats.forward, icon: .forward) { show(.forward([message.id])) } }
            actionRow(L10n.Common.delete, icon: .delete, danger: true) { show(.delete([message.id])) }
            if chat.request == nil, message.mayReport {
                actionRow(L10n.Moderation.reportMessage, icon: .report, danger: true) { report(message); close() }
            }
            if !message.isUnsent {
                let hasBody = message.sticker == nil && message.callTranscript == nil && message.callSummary == nil
                    && !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                actionRow(L10n.Chats.actionSelectText, icon: .selectText) { selectText(message); close() }
                    .disabled(!visible || (!hasBody && !canSelectVoiceTranscript(in: message)))
                if chat.request == nil, ReadAloud.canStart(message) {
                    actionRow(L10n.Voice.speakMessage, icon: .speak) {
                        close()
                        model.speak(startingAt: message.id, in: chat.id)
                    }
                    .disabled(ReadAloudPlayer.shared.blocked)
                }
                if let restore = restoreRow(message) { restore }
                if let summarize = summarizeRow(message) { summarize }
                actionRow(L10n.Chats.actionSelectMessages, icon: .select) { select(message); close() }
            }
        }
        .padding(4)
        .frame(maxWidth: 320)
        .background(cardSurface)
        .frame(maxWidth: .infinity)
        .disabled(busy)
    }

    private func canSelectVoiceTranscript(in message: Message) -> Bool {
        if hasVoiceTranscript { return true }
        guard !CommunityReviewPolicy.protects(chat, message), let media = message.media else { return false }
        return media.enumerated().contains { index, item in
            guard item.kind == .audio else { return false }
            let slot = VoiceSlot(chatId: chat.id, messageId: message.id, index: index)
            let failure = VoicePlaybackModel.shared.failure(for: slot)
            guard failure != "expired", failure != "requested", failure != "unavailable" else { return false }
            return model.transcript(for: message, index: index) != nil
        }
    }

    private func actionRow(_ label: String, icon: MenuActionIcon, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                StrokeGlyph(path: icon.path, size: 20)
                Text(label)
            }
            .font(.lexend(14, .semibold))
            .foregroundStyle(danger ? Color.hex(theme.isDark ? 0xff8a80 : 0xc62f2f) : theme.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("message-action-\(icon.rawValue)")
    }

    private func toggleReaction(_ message: Message, _ emoji: String) {
        let own = message.details?.reactions?.contains { $0.emoji == emoji && $0.mine } ?? false
        close()
        react(message, emoji, !own)
    }
}

#if os(macOS)
/// The native secondary click opens the custom message menu on macOS.
struct MessageSecondaryClick: NSViewRepresentable {
    let action: (CGPoint) -> Bool
    func makeNSView(context: Context) -> Monitor { Monitor() }
    func updateNSView(_ view: Monitor, context: Context) { view.action = action }

    final class Monitor: NSView {
        override var isFlipped: Bool { true }
        var action: ((CGPoint) -> Bool)?
        private var token: Any?
        override func viewDidMoveToWindow() {
            if let token { NSEvent.removeMonitor(token); self.token = nil }
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard event.type == .rightMouseDown || event.modifierFlags.contains(.control),
                      let self, event.window === self.window else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(point), self.action?(point) == true else { return event }
                return nil
            }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
#endif
