// One conversation: "‹ Chats" back link, the partner’s linked avatar and name, the
// "Demo conversation · saved on this device" note, message bubbles (incoming on surface,
// mine on accent-soft, stickers without a bubble) and the composer pinned above the bottom
// bar. Works full screen (phone, iPad portrait: under the 80pt top bar, above the bottom bar)
// and inside the context pane (wide screens). A request chat (RequestChats.swift, someone you
// haven't met) has the hint above a text-only composer, then "Request sent · waiting for …" in the
// header and in place of the composer; no calls, chat info or message actions. "…" opens chat
// info in place of the chat (ChatInfoView.swift); a blocked one-to-one chat shows a note and
// Unblock instead of the composer, and no call button.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (conversation section, panel-only
// layout), ChatsPage.css, frontend/src/lib/components/MessageBubble.tsx, MessageBubble.css,
// frontend/src/lib/components/RequestComposer.tsx, RequestComposer.css,
// frontend/src/lib/components/ChatInfo.tsx, frontend/src/lib/disappearing.ts (top line, timer glyph)
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#endif

struct ChatScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.inContextPane) private var inPane
    @Environment(\.scrollChrome) private var chrome
    let conversationId: String
    /// Group info (GroupViews.swift), opened from the header of a group chat.
    @State private var groupInfoOpen = false
    /// Chat info (ChatInfoView.swift), "…" in the header: in place of the chat.
    @State private var infoOpen = false
    /// Disappearing messages picker (DisappearingPickerView.swift): from chat info or the line
    /// at the top of the chat.
    @State private var disappearingOpen = false
    /// The full-screen viewer of a chat photo or video (ChatMediaViews.swift).
    @State private var viewer: ChatMediaViewerTarget?
    @State private var privateViewer: String?
    private struct PresentedControls {
        var id = UUID()
        let panel: MessageControlPanel
    }
    @State private var activeControls: PresentedControls?
    private var controls: MessageControlPanel? { activeControls?.panel }

    private func closeDialogs() {
        infoOpen = false
        groupInfoOpen = false
        viewer = nil
        textSelection = nil
        selection = nil
        disappearingOpen = false
        showControls(nil)
    }

    private func showControls(_ panel: MessageControlPanel?) {
        // A long-press with the keyboard up: close the keyboard first (the draft stays in the composer),
        // then lift the message, so the preview and the menu get the whole screen, not the strip above the keyboard.
        if case .actions? = panel, chrome.keyboardOpen {
            dismissKeyboardForCall()
            Task { @MainActor in
                for _ in 0..<14 where chrome.keyboardOpen { try? await Task.sleep(for: .milliseconds(50)) }
                activeControls = PresentedControls(panel: panel!)
            }
            return
        }
        activeControls = panel.map { PresentedControls(panel: $0) }
    }
    @State private var reply: Message?
    @State private var selection: Set<String>?
    @State private var textSelection: String?
    /// The message whose report dialog is open (web `state.reporting`).
    @State private var reporting: Message?
    @State private var pinIndex = 0
    @State private var jumpId: String?
    @State private var jumpCount = 0
    @State private var firstUnread: String?
    @State private var openingUnreadCount = 0
    @State private var openingUnreadEnd: ReadAloud.UnreadEnd?
    @State private var unreadRequested = false
    @State private var unreadSpoken = false
    private let readAloud = ReadAloudPlayer.shared

    private var notification: NotificationChatPresentation? {
        guard let notification = model.notificationChat, notification.destination.chat == conversationId else { return nil }
        return notification
    }

    private var chatLoaded: Bool {
        model.conversation(conversationId).map { $0.previewOnly != true } ?? false
    }

    private struct UnreadLookup: Equatable { let open: String?; let loaded: Bool; let tap: UUID? }
    private struct UnreadBoundary: Equatable { let through: Int?; let loaded: Bool }
    private struct OpenRequest: Equatable { let chat: String; let tap: UUID? }

    private var notificationMessage: String? {
        guard let id = notification?.destination.messageId,
              model.conversation(conversationId)?.messages.contains(where: { $0.id == id }) == true else { return nil }
        return id
    }

    private var focusedMessage: String? {
        if case .actions(let id)? = controls { return id }
        return nil
    }

    var body: some View {
        ZStack {
            chatBody
                .offlineBanner(model.offlineChatNotice(conversationId))
                .overlayPreferenceValue(MessageBubbleBounds.self) { anchors in
                    GeometryReader { proxy in
                        #if os(macOS)
                        if controls == nil, selection == nil, textSelection == nil, let chat = model.conversation(conversationId), chat.request == nil {
                            MessageSecondaryClick { point in
                                guard let log = anchors[MessageBubbleBounds.log], proxy[log].contains(point),
                                      let message = chat.messages.first(where: { message in
                                    anchors[message.id].map { proxy[$0].contains(point) } == true
                                }) else { return false }
                                // A call card's menu holds only "Summarize": none without an on-device model.
                                if message.callTranscript != nil && OnDeviceSummary.model == nil { return false }
                                showControls(.actions(message.id))
                                return true
                            }
                            // It listens through an event monitor and covers the whole chat: taking part in
                            // hit testing it kept clicks from the message field, an AppKit view below it.
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                        #endif
                        if let id = textSelection {
                            let bubble = anchors[id].map { proxy[$0].insetBy(dx: -8, dy: -10) }
                            Color.clear
                                .contentShape(OutsideChatSelection(bubble: bubble), eoFill: true)
                                .onTapGesture { textSelection = nil }
                                .accessibilityHidden(true)
                        }
                        if let id = focusedMessage, let controls, let chat = model.conversation(conversationId) {
                            let bubble = anchors[id].map { proxy[$0] }
                            // An unsent message's status line (Sending…, Not sent · Retry) lifts with it and
                            // the menu clears both (web FocusMenu messageAnchor.status).
                            let status = anchors[MessageBubbleBounds.status(id)].map { proxy[$0] }
                            let target = bubble.map { box in status.map { box.union($0) } ?? box }
                            messageControls(controls, chat: chat, anchor: target,
                                            area: menuArea(proxy, log: anchors[MessageBubbleBounds.log].map { proxy[$0] }),
                                            preview: bubble.flatMap { box in
                                                menuPreview(id, chat: chat, width: box.width,
                                                            statusGap: status.map { $0.minY - box.maxY })
                                            },
                                            hasVoiceTranscript: anchors[MessageBubbleBounds.transcript(id)] != nil)
                                .id(activeControls?.id)
                        }
                    }
                }
            if let controls, focusedMessage == nil, let chat = model.conversation(conversationId) {
                messageControls(controls, chat: chat)
                    .id(activeControls?.id)
                    .transition(.opacity.combined(with: .scale(scale: reduced ? 1 : 0.96)))
                    .zIndex(3)
            }
            if readAloud.confirmation, readAloud.requestingChat == conversationId { ReadAloudDownloadDialog().zIndex(4) }
            if readAloud.details, readAloud.requestingChat == conversationId, let progress = readAloud.download {
                ReadAloudDownloadDetails(progress: progress, close: readAloud.hideDownloadDetails,
                                         cancel: readAloud.cancelDownload).zIndex(4)
            }
            if groupInfoOpen {
                GroupInfoView(conversationId: conversationId, close: { animate(reduced, Motion.small(reduced:)) { groupInfoOpen = false } })
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .environment(\.chatTextSelection, textSelection)
        .environment(\.chatMenuMessage, focusedMessage)
        .animation(Motion.small(reduced: reduced), value: controls)
    }

    /// The region the message menu and its preview stay in: below the chat header, above the tab
    /// bar, the home indicator and an open keyboard (web FocusMenu `visibleArea`).
    private func menuArea(_ proxy: GeometryProxy, log: CGRect?) -> CGRect {
        let navReserve: CGFloat = chrome.keyboardOpen || inPane || !chrome.navShown ? 0 : BottomNav.height + 8
        var bottom = proxy.size.height - proxy.safeAreaInsets.bottom - navReserve - 8
        if let keyboard = chrome.keyboardTop { bottom = min(bottom, keyboard - proxy.frame(in: .global).minY - 8) }
        let top = max(proxy.safeAreaInsets.top + 8, (log?.minY ?? 0) + 4)
        return CGRect(x: 8, y: top, width: max(0, proxy.size.width - 16), height: max(0, bottom - top))
    }

    /// A non-interactive copy of the message for the lifted preview behind the menu.
    private func menuPreview(_ id: String, chat: Conversation, width: CGFloat, statusGap: CGFloat? = nil) -> AnyView? {
        guard let message = chat.messages.first(where: { $0.id == id }) else { return nil }
        let own = message.authorId == "me"
        let groupSender = GroupChats.isGroup(chat) && !own
        let quote = message.details?.replyTo.flatMap { reply in chat.messages.first { $0.id == reply } }
        return AnyView(MessageBubble(message: message, own: own,
                                     authorName: groupSender ? chatSenderName(model.person(message.authorId)) : nil,
                                     authorColorSlot: groupSender ? chatSenderColors(chat)[message.authorId] : nil,
                                     maxWidth: width + 1, chat: chat, playInlineVideo: false, quote: quote)
            .environment(\.chatMenuMessage, nil)
            .frame(width: width)
            .overlay(alignment: .bottomTrailing) {
                if let statusGap, let phase = message.upload?.phase {
                    Group {
                        if phase == .failed { MessageStatusLine(state: .failed, reason: message.upload?.error) }
                        else { MessageStatusLine(state: .sending) }
                    }
                    .fixedSize()
                    .alignmentGuide(.bottom) { $0[.top] - statusGap }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing))
    }

    private func messageControls(_ panel: MessageControlPanel, chat: Conversation, anchor: CGRect? = nil,
                                 area: CGRect? = nil, preview: AnyView? = nil,
                                 hasVoiceTranscript: Bool = false) -> some View {
        let presentation = activeControls?.id
        return ChatMessageControlSheet(panel: panel, chat: chat, anchor: anchor, area: area, preview: preview,
                                       hasVoiceTranscript: hasVoiceTranscript,
                                close: { if activeControls?.id == presentation { showControls(nil) } },
                                show: { if activeControls?.id == presentation { showControls($0) } },
                                reply: { reply = $0 }, select: { toggleSelected($0.id) }, selectText: { textSelection = $0.id },
                                report: { reporting = $0 },
                                react: sendReaction, submit: { action in
            try await model.runMessageAction(action, in: conversationId)
            if case .hide = action { selection = nil }
            // Cleared from chat info: back to the (now empty) chat.
            if case .clear = action { infoOpen = false }
            if case .delete = action { selection = nil }
        }, forward: { messages, destinations in
            for destination in model.state.conversations where destinations.contains(destination.id) {
                for message in messages {
                    try await model.forwardChatMessage(message, from: conversationId, to: destination.id)
                }
            }
            selection = nil
        })
    }

    private var chatBodyLayout: some View {
        GeometryReader { proxy in
            // The shell can retain its full height while a docked keyboard covers the bottom.
            let miniPadding = VoiceMiniPlayer.visible() ? VoiceMiniPlayer.height + VoiceMiniPlayer.gap : 0
            let navPadding: CGFloat = chrome.keyboardOpen ? 0 : (inPane || !chrome.navShown ? 8 : BottomNav.height + 8 + miniPadding)
            let bottomPadding = chrome.keyboardTop.map { max(0, proxy.frame(in: .global).maxY - $0) } ?? navPadding
            VStack(spacing: 0) {
                if infoOpen, let chat = model.conversation(conversationId) {
                    ChatInfoView(chat: chat, back: closeInfo, openProfile: viewProfile, openMedia: openMedia,
                                 clear: { showControls(.clear) }, disappearing: { disappearingOpen = true })
                        .transition(.opacity)
                } else if let chat = model.conversation(conversationId) {
                    ChatHeader(conversation: chat, partner: model.chatPartner(chat), backTitle: model.breadcrumbTitle,
                               blocked: model.chatBlocked(chat), wide: proxy.size.width >= 700, back: back, viewProfile: viewProfile,
                               showInfo: chat.request == nil ? openInfo : nil)
                        .blur(radius: focusedMessage == nil ? 0 : 7)
                        // The locked call button's hint hangs below the header, over the messages.
                        .zIndex(1)
                    if let community = chat.community, let policy = community.moderation, policy.tier == .cloudReview {
                        VStack(alignment: .leading, spacing: 4) {
                            CommunityReviewNotice(tier: policy.tier, scope: policy.scope)
                            Button(L10n.Groups.communityReviewManage) { model.communitySheet = .detail(community.id) }
                                .buttonStyle(.pressable)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                    }
                    if let selection {
                        selectionBar(chat, selection)
                    }
                    pinBar(chat).blur(radius: focusedMessage == nil ? 0 : 7)
                    if readAloud.requestingChat == chat.id, let progress = readAloud.download {
                        ReadAloudDownloadButton(progress: progress, action: readAloud.showDownloadDetails)
                    }
                    if let error = readAloud.errorFor(chat: chat.id) {
                        Text(error).font(.lexend(11.2)).foregroundStyle(theme.ink)
                    }
                    ChatMessageLog(conversation: chat, width: proxy.size.width,
                                   playInlineVideo: viewer == nil, openMedia: openMedia,
                                   // A request chat is not on the server: nothing to reply to, edit or react.
                                   showActions: { message in if chat.request == nil { showControls(.actions(message.id)) } },
                                   showReaction: showReaction, expireMedia: expireMedia,
                                   selection: selection, focusedMessage: focusedMessage, onSelect: toggleSelected,
                                   jumpId: jumpId, jumpCount: jumpCount, jump: jump, firstUnread: firstUnread,
                                   unreadCount: openingUnreadCount, speakUnread: unreadAction(chat),
                                   notificationMessage: notificationMessage,
                                   notificationTap: notificationMessage == nil ? nil : notification?.id,
                                   openSettings: openInfo, openProfile: viewProfile,
                                   openDisappearing: { disappearingOpen = true })
                        .id(chat.id)
                        .onPinchClose(enabled: true, back)
                    if let notification, notificationMessage == nil {
                        notificationPreview(notification)
                    }
                    if let reply {
                        HStack(spacing: 8) {
                            ChatMessageQuote(original: reply, replyDraft: true, jump: { jump(reply.id) })
                            ChatControlButton(title: "×") { self.reply = nil }.accessibilityLabel(L10n.Chats.a11yDismissReply)
                            Spacer()
                        }.padding(.horizontal, 12).padding(.vertical, 4)
                            .frame(maxWidth: RefinedDesign.isOn ? 664 : .infinity)
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    }
                    // A reply to their profile picture (docs/specs/profile-picture-history.md):
                    // the picture quoted above the composer, ✕ drops it.
                    if chat.request?.state != .pending, !model.chatBlocked(chat), selection == nil,
                       let draft = model.waitingPictureReply(in: chat) {
                        HStack(spacing: 8) {
                            PictureReplyQuote(reply: draft.reply, draftName: draft.name)
                            ChatControlButton(title: "×") { model.pictureReplyDraft = nil }
                                .accessibilityLabel(ProfilePictureCopy.dropReply)
                                .accessibilityIdentifier("picture-reply-drop")
                            Spacer()
                        }.padding(.horizontal, 12).padding(.vertical, 4)
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    }
                    if chat.request == nil, !model.chatBlocked(chat), selection == nil {
                        LeaveMessagePrompt(chatId: chat.id)
                    }
                    if chat.request == nil, !model.chatBlocked(chat), selection == nil {
                        ProtectAccountLayer(messageCount: chat.messages.filter {
                            $0.authorId == model.state.me.id && $0.system == nil && $0.call == nil && !$0.isUnsent
                        }.count)
                    }
                    if let request = chat.request, request.scan == true {
                        ScanComposer(chat: chat, personId: request.personId)
                            .id(chat.id)
                    } else if let request = chat.request {
                        RequestComposer(chat: chat, state: request.state)
                            .id(chat.id)
                    } else if model.chatBlocked(chat) {
                        // Blocked (chat info → Block): a note and Unblock instead of the composer.
                        ChatBlockedNote(chat: chat)
                    } else if selection == nil {
                        MessageComposer(onSend: send, onSticker: sendSticker,
                                        mentionCandidates: { query in
                                            ChatMentions.candidates(query, spaces: model.catalogSpaces, events: model.catalogEvents,
                                                                    projects: model.projects(of: "me"),
                                                                    meId: model.state.me.id, here: model.hereCenter)
                                        },
                                        onSendMentions: { text, preview, mentions in send(text, preview: preview, mentions: mentions) },
                                        onSharePlace: sharePlace,
                                        attachLockedReason: model.filesLocked ? L10n.Chats.attachLockedGuest : nil,
                                        onLockedAttachment: model.filesLocked ? { model.guest.signupForChatFiles() } : nil,
                                        onSendFile: model.guest.isLive ? sendFile : nil,
                                        onSendMedia: { text, sources, prepared, files in
                                            Haptics.tap()
                                            model.sendChatMedia(text, sources: sources, prepared: prepared, attachments: files, replyTo: reply?.id, in: conversationId)
                                            reply = nil
                                            askAfterSend()
                                        },
                                        onSendVoice: { voice in
                                            Haptics.tap()
                                            model.sendChatMedia("", sources: [], attachments: [voice], in: conversationId)
                                            askAfterSend()
                                        },
                                        voiceChat: (id: chat.id, title: chat.title), voiceSession: model.voice,
                                        draftChatID: chat.id,
                                        onSchedule: { text, date, preview, mentions in
                                            if let live = model.guest.live, model.guest.isLive {
                                                try await live.scheduleMessage(in: conversationId, text: text,
                                                    due: date, replyTo: reply?.id, preview: preview?.wire, mentions: mentions.map(\.wire))
                                            } else {
                                                model.saveDemoSchedule(chat: conversationId, text: text, date: date)
                                            }
                                            reply = nil
                                        },
                                        prepareMedia: { source, progress in try await model.prepareChatItem(source, progress: progress) },
                                        discardMedia: { model.discardChatItem($0) },
                                        onSendEditedMedia: { text, sources, prepared, files, expiry in
                                            model.sendChatMedia(text, sources: sources, prepared: prepared, attachments: files, expiry: expiry, replyTo: reply?.id, in: conversationId)
                                            reply = nil
                                            askAfterSend()
                                        })
                            .id(chat.id)
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    }
                } else if let notification, notification.loading || notification.preview != nil {
                    VStack(alignment: .leading, spacing: 16) {
                        Breadcrumb(title: model.breadcrumbTitle, action: back)
                        notificationPreview(notification)
                        Spacer(minLength: 0)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    missing
                }
            }
            // Phones: no global top bar over a chat; the header, the field and the tab bar stay.
            .padding(.top, inPane || chrome.chatOwnsTop ? 0 : TopBar.height - 10)
            .padding(.bottom, bottomPadding)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
    }

    /// What happens around the layout, apart from it: as one expression the compiler gives up.
    private var chatBody: some View {
        chatBodyLayout
        .background(theme.page)
        .onAppear(perform: openConversation)
        // A call transcript still without its AI summary: this device writes it when it can
        // (docs/specs/voice-transcription.md "Summaries"; web: the first capable app that opens it).
        // Again once a cold start has loaded the chat, and for each notification tap.
        .task(id: UnreadLookup(open: model.guest.live?.openChatId, loaded: chatLoaded, tap: notification?.id)) {
            guard let live = model.guest.live, live.openChatId == conversationId else { return }
            if live.openingReadThrough == nil,
               let unread = try? await live.historyPage(conversationId, unreadFromDevice: true, limit: 1),
               !Task.isCancelled, live.openChatId == conversationId, live.openingReadThrough == nil {
                firstUnread = unread.first?.id
                updateUnreadEnd()
            }
            _ = try? await live.historyPage(conversationId, pinned: true)
        }
        .task(id: model.conversation(conversationId)?.messages.count) { await model.summarizeMissingCalls(conversationId) }
        // On-device voice summaries: this chat first; again when messages arrive or the chat changes.
        .task(id: "\(conversationId)/\(model.conversation(conversationId)?.messages.count ?? 0)/\(OnDeviceSummary.model ?? "")") {
            model.queueVoiceSummaries(open: conversationId)
        }
        // Another chat in the same pane, or a notification tap (also for the chat on screen).
        .onChange(of: OpenRequest(chat: conversationId, tap: notification?.id)) { previous, next in
            if previous.chat != next.chat {
                showControls(nil)
                textSelection = nil
                // What plays goes on (the mini-player shows it).
                VoicePlaybackModel.shared.hiding(previous.chat)
                VoicePlaybackModel.shared.showing(next.chat)
            } else if next.tap == nil {
                return
            } else {
                closeDialogs()
            }
            openConversation()
        }
        .task(id: UnreadBoundary(through: model.guest.live?.openingReadThrough, loaded: chatLoaded)) {
            let through = model.guest.live?.openingReadThrough
            guard let through, model.guest.live?.openChatId == conversationId,
                  let chat = model.conversation(conversationId) else { return }
            if let live = model.guest.live,
               let rows = try? await live.historyPage(conversationId, unreadAfter: through, limit: 1), !Task.isCancelled {
                firstUnread = rows.first?.id
                updateUnreadEnd()
            } else if !Task.isCancelled {
                firstUnread = ChatUnread.first(in: chat.messages, count: openingUnreadCount, through: through)
            }
        }
        .onChange(of: readAloud.currentChat) { _, chat in
            if unreadRequested && chat == conversationId { unreadSpoken = true }
        }
        .onChange(of: readAloud.requestingChat) { _, chat in
            if chat == nil && readAloud.currentChat != conversationId { unreadRequested = false }
        }
        .onChange(of: model.dismissRequests) { closeDialogs() }
        // Voice messages and read-aloud keep playing when the chat closes, its info opens or you
        // switch tabs (Marco, 15 Dec 2026); the mini-player above the tab bar shows them meanwhile.
        .onAppear {
            VoicePlaybackModel.shared.showing(conversationId)
            if let jump = VoicePlaybackModel.shared.pendingJump, jump.chatId == conversationId {
                VoicePlaybackModel.shared.pendingJump = nil
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    self.jump(jump.messageId)
                }
            }
        }
        .onDisappear {
            VoicePlaybackModel.shared.hiding(conversationId)
            showControls(nil)
            textSelection = nil
            if model.guest.live?.openChatId == conversationId { model.setOpenLiveChat(nil) }
            if notification != nil, model.topRoute != .chat(conversationId) { model.notificationChat = nil }
        }
        .postViewerPresentation(item: $viewer, onDismiss: closeViewer) { target in
            ChatMediaViewer(chatId: conversationId, start: target, close: closeViewer)
        }
        .coverPresentation(isPresented: reportOpen) { reportDialog }
        .disappearingPicker(isPresented: $disappearingOpen, chat: model.conversation(conversationId), model: model, theme: theme)
        // Disappearing messages: stamp (demo) and drop expired messages once a second.
        .disappearingTick()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-screen")
    }

    private var reportOpen: Binding<Bool> {
        Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } })
    }
    /// On its own: inside `body` the compiler gave up on the type (Mac, 2 Jan 2027).
    @ViewBuilder private var reportDialog: some View {
        if let message = reporting {
            ReportPostDialog(kind: .message, encrypted: true, close: { reporting = nil }) { reason, note in
                try await model.reportMessage(message, chatId: conversationId, reason: reason, note: note)
                model.notify(L10n.Requests.reported)
            }
            .environment(model)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
            .presentationBackground(.clear)
        }
    }

    private func openConversation() {
        firstUnread = nil
        openingUnreadCount = 0
        openingUnreadEnd = nil
        unreadRequested = false
        unreadSpoken = false
        if let chat = model.conversation(conversationId) {
            openingUnreadCount = chat.unread
            if chat.previewOnly != true && openingUnreadCount > 0 {
                firstUnread = ChatUnread.first(in: chat.messages, count: openingUnreadCount)
            }
        }
        updateUnreadEnd()
        model.markChatRead(conversationId)
        if !RequestChats.isRequestChat(conversationId) {
            model.setOpenLiveChat(conversationId, load: notification == nil)
        }
        NotificationSync.shared.run(model)
        askOnOpen()
    }

    private func updateUnreadEnd() {
        guard firstUnread != nil, let chat = model.conversation(conversationId) else { return }
        if openingUnreadEnd == nil {
            openingUnreadEnd = chat.messages.last(where: ChatUnread.isIncoming).map(ReadAloud.UnreadEnd.init)
        }
        if openingUnreadCount == 0, let firstUnread, let start = chat.messages.firstIndex(where: { $0.id == firstUnread }) {
            openingUnreadCount = chat.messages[start...].filter(ChatUnread.isIncoming).count
        }
    }

    private func unreadAction(_ chat: Conversation) -> (() -> Void)? {
        guard chat.request == nil, let firstUnread, let openingUnreadEnd, !unreadSpoken,
              ReadAloud.hasSpeakableUnread(in: chat.messages, from: firstUnread, through: openingUnreadEnd) else { return nil }
        return {
            guard !readAloud.blocked else { return }
            unreadRequested = true
            model.speak(startingAt: firstUnread, in: chat.id, unreadEnd: openingUnreadEnd)
            if readAloud.currentChat == chat.id { unreadSpoken = true }
        }
    }

    @ViewBuilder private func notificationPreview(_ notification: NotificationChatPresentation) -> some View {
        if notification.loading || notification.preview != nil {
            VStack(alignment: .leading, spacing: 6) {
                if let preview = notification.preview {
                    Text(preview.group ?? preview.from)
                        .font(.lexend(12, .semibold))
                    if let text = preview.text {
                        Text(text).font(.lexend(14))
                    }
                }
                if notification.loading {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel(L10n.Chats.a11yLoadingLast)
                        .accessibilityIdentifier("notification-chat-loading")
                }
            }
            .foregroundStyle(theme.ink)
            .padding(12)
            .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .accessibilityIdentifier("notification-chat-preview")
        }
    }

    private var missing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Breadcrumb(title: model.breadcrumbTitle, action: back)
            Text(L10n.Chats.chatNoLongerOnDevice)
                .font(.lexend(16)).foregroundStyle(theme.muted)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Actions

    private func openInfo() {
        showControls(nil)
        selection = nil
        textSelection = nil
        animate(reduced, Motion.small(reduced:)) { infoOpen = true }
    }

    private func closeInfo() {
        animate(reduced, Motion.small(reduced:)) { infoOpen = false }
    }

    private func back() {
        animate(reduced, Motion.page(reduced:)) { model.pop() }
    }

    private func viewProfile() {
        if let chat = model.conversation(conversationId), GroupChats.isGroup(chat) {
            animate(reduced, Motion.small(reduced:)) { groupInfoOpen = true }
            return
        }
        guard let id = model.conversation(conversationId)?.personIds.first else { return }
        animate(reduced, Motion.page(reduced:)) { model.push(.person(id)) }
    }

    private func jump(_ id: String) { jumpId = id; jumpCount += 1 }

    private func toggleSelected(_ id: String) {
        var next = selection ?? []
        if next.contains(id) { next.remove(id) } else if next.count < 100 { next.insert(id) }
        selection = next
    }

    private func selectionBar(_ chat: Conversation, _ ids: Set<String>) -> some View {
        let messages = chat.messages.filter { ids.contains($0.id) }
        let texts = messages.filter { $0.details?.expiry == nil && $0.details?.deleted != true && !$0.text.isEmpty }.map(\.text)
        return HStack(spacing: 5) {
            ChatControlButton(title: L10n.Common.cancel) { selection = nil }
            Text(L10n.Chats.selectedCount(count: messages.count)).font(.lexend(12, .bold)).lineLimit(1)
            ChatControlButton(title: L10n.Chats.forward) { showControls(.forward(messages.map(\.id))) }
                .disabled(messages.isEmpty || !messages.allSatisfy(\.mayForward))
            ChatControlButton(title: L10n.Common.copy) {
                if Pasteboard.copy(texts.joined(separator: "\n")) { selection = nil; model.notify("Copied") }
            }.disabled(texts.isEmpty)
            ChatControlButton(title: L10n.Common.delete) { showControls(.delete(messages.map(\.id))) }.disabled(messages.isEmpty)
        }
        .padding(6).accessibilityIdentifier("chat-message-selection")
    }

    @ViewBuilder private func pinBar(_ chat: Conversation) -> some View {
        let pins = chat.messages.filter { $0.details?.pinnedAt != nil }.sorted { ($0.details?.pinnedAt ?? 0) > ($1.details?.pinnedAt ?? 0) }
        let refined = RefinedDesign.isOn
        let corner: CGFloat = refined ? 18 : 12
        if !pins.isEmpty {
            let position = pinIndex % pins.count
            let message = pins[position]
            Button {
                pinIndex = (position + 1) % pins.count
                jump(pins[pinIndex].id)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "pin").font(.system(size: 16)).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.Chats.pinnedMessage).font(.lexend(12, .bold))
                        Text(message.text.isEmpty ? "Media" : message.text)
                            .font(.lexend(13)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if pins.count > 1 {
                        Text("\(position + 1)/\(pins.count)").font(.lexend(12)).foregroundStyle(theme.muted)
                    }
                }
                .foregroundStyle(theme.ink).padding(.horizontal, 11).padding(.vertical, 7)
                .background {
                    RoundedRectangle(cornerRadius: corner).fill(theme.surface)
                        .overlay(alignment: .leading) { Rectangle().fill(theme.accent).frame(width: 3) }
                        .clipShape(RoundedRectangle(cornerRadius: corner))
                        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(refined ? .clear : theme.line))
                }
            }
            .buttonStyle(.pressable)
            .padding(.horizontal, refined ? 16 : 5).padding(.top, 6).padding(.bottom, 3)
            .accessibilityLabel(L10n.Chats.a11yJumpToPinned)
            .accessibilityValue(message.text.isEmpty ? "Media" : message.text)
            .accessibilityIdentifier("chat-message-pin")
        }
    }

    private func openMedia(_ message: Message, _ index: Int) {
        guard selection == nil else { toggleSelected(message.id); return }
        guard let expiry = message.details?.expiry else {
            viewer = ChatMediaViewerTarget(messageId: message.id, index: index)
            return
        }
        guard !expiry.expired(at: Date()), expiry.status == .unopened || expiry.status == .opened else { return }
        Task { @MainActor in
            do {
                if expiry.status == .unopened { try await model.runMessageAction(.openMedia(message.id), in: conversationId) }
                if expiry.policy.kind == .once { privateViewer = message.id }
                viewer = ChatMediaViewerTarget(messageId: message.id, index: index)
            } catch { model.notify(CoreErrors.message(error, fallback: L10n.Chats.mediaUnavailable)) }
        }
    }

    private func showReaction(_ message: Message, _ reaction: ChatReaction) {
        if reaction.mine {
            sendReaction(message, reaction.emoji, false)
        } else {
            showControls(.reaction(message.id, reaction.emoji))
        }
    }

    private func sendReaction(_ message: Message, _ emoji: String, _ active: Bool) {
        Task { @MainActor in
            do { try await model.runMessageAction(.react(message.id, emoji, active), in: conversationId) }
            catch {
                model.notify(CoreErrors.message(error, fallback: active ? L10n.Chats.messagesUpdateError : L10n.Chats.reactionRemoveFailed))
            }
        }
    }

    private func expireMedia(_ id: String) {
        if viewer?.messageId == id { viewer = nil }
        ChatMediaCache.shared.forget(conversationId, id)
        if let index = model.state.conversations.firstIndex(where: { $0.id == conversationId }) {
            model.state.conversations[index].applyFixtureAction(.closeMedia(id))
        }
    }

    private func closeViewer() {
        viewer = nil
        guard let id = privateViewer else { return }
        privateViewer = nil
        ChatMediaCache.shared.forget(conversationId, id)
        if let index = model.state.conversations.firstIndex(where: { $0.id == conversationId }) {
            model.state.conversations[index].applyFixtureAction(.closeMedia(id))
        }
        if model.guest.isLive {
            Task { @MainActor in try? await model.runMessageAction(.closeMedia(id), in: conversationId) }
        }
    }

    private func send(_ text: String, preview: ChatLinkPreview?) { send(text, preview: preview, mentions: []) }

    private func send(_ text: String, preview: ChatLinkPreview?, mentions: [ChatMention]) {
        model.guest.require(.chat) {
            Haptics.tap()
            // A waiting reply to their profile picture travels with this message.
            let pictureReply = model.conversation(conversationId).flatMap { model.waitingPictureReply(in: $0) }?.reply
            withAnimation(Motion.small(reduced: reduced)) {
                model.sendChatMessage(text, in: conversationId, replyTo: reply?.id, linkPreview: preview, mentions: mentions,
                                      pictureReply: pictureReply)
            }
            if pictureReply != nil { model.pictureReplyDraft = nil }
            reply = nil
            askAfterSend()
        }
    }

    /// Writing back means the conversation was read: no unread line and no "speak new messages".
    private func readAfterOwnSend() {
        firstUnread = nil
        openingUnreadCount = 0
        unreadSpoken = true
        model.markChatRead(conversationId)
    }

    private func sharePlace(_ place: ChatPlace) {
        model.guest.require(.chat) {
            Haptics.tap()
            withAnimation(Motion.small(reduced: reduced)) {
                model.sendChatMessage(place.fallbackText, in: conversationId, replyTo: reply?.id, place: place)
            }
            reply = nil
            askAfterSend()
        }
    }

    /// Accounts in live mode: a picked file goes through the core with the text.
    private func sendFile(_ text: String, _ file: URL) {
        guard !model.filesLocked else { model.guest.signupForChatFiles(); return }
        Haptics.tap()
        model.sendLive(text, in: conversationId, file: file, replyTo: reply?.id)
        reply = nil
        askAfterSend()
    }

    /// A chat showing a message from someone else is the `message` moment for notification permission.
    private func askOnOpen() {
        if let chat = model.conversation(conversationId) { NotificationAskFlow.shared.chatOpened(chat, meId: model.state.me.id) }
    }

    /// The first message sent is the `message` moment for notification permission
    /// (docs/specs/notification-permission.md; NotificationAskFlow decides whether a card shows).
    private func askAfterSend() {
        readAfterOwnSend()
        NotificationAskFlow.shared.messageSent(in: model.conversation(conversationId))
    }

    private func sendSticker(_ sticker: MessageSticker) {
        if sticker.own != nil && model.guest.active {
            model.guest.signupForChatFiles()
            return
        }
        model.guest.require(.chat) {
            Haptics.tap()
            withAnimation(Motion.small(reduced: reduced)) { model.sendSticker(sticker, in: conversationId) }
            askAfterSend()
        }
    }
}

// MARK: - Request chat composer

/// The composer of a request chat (web RequestComposer.tsx): the hint above the regular composer,
/// text only, whose first message is sent as the message request; once sent, a short line takes
/// the composer's place until they accept. Errors use the request wording (`MessageRequestCopy.error`).
struct RequestComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let chat: Conversation
    let state: ChatRequest.State

    var body: some View {
        if state == .pending {
            Text(MessageRequestCopy.requestWaiting(chat.title))
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(16)
                .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("request-chat-waiting")
        } else {
            VStack(spacing: 0) {
                Text(MessageRequestCopy.requestHint(chat.title))
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("request-chat-hint")
                // Text only: no stickers, files, photos or voice (web `attachLockedReason`).
                MessageComposer(onSend: { text, _ in send(text) },
                                onSticker: { _ in model.notify(MessageRequestCopy.textOnly) },
                                attachLockedReason: MessageRequestCopy.textOnly, draftChatID: chat.id, recipient: chat.title)
            }
        }
    }

    private func send(_ text: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        Haptics.tap()
        let id = chat.id
        // A reply to their profile picture: the request carries its reference.
        let pictureReply = model.waitingPictureReply(in: chat)?.reply
        Task { @MainActor in
            do {
                try await model.sendRequestChat(id, text: body, pictureReply: pictureReply)
                if pictureReply != nil { model.pictureReplyDraft = nil }
                Haptics.success()
                AccessibilityNotification.Announcement(MessageRequestCopy.requestWaiting(chat.title)).post()
            } catch {
                // No plan: the upgrade sheet opens over the chat.
                if PlanStore.shared.handle(error, reason: .message) != nil { return }
                // The core refuses in lockdown and sends nothing (docs/specs/lockdown.md LD-24).
                if (error as? CoreError)?.raw.contains("lockdown_message_request") == true {
                    model.lockdownNotice = .request
                    return
                }
                let message = MessageRequestCopy.error((error as? CoreError)?.raw ?? String(describing: error))
                model.notify(message)
            }
        }
    }
}

// MARK: - Header

struct ChatHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scrollChrome) private var chrome
    let conversation: Conversation
    let partner: Person?
    /// Where Back goes: "Chats" from the list, the person when opened from their profile
    /// (route stack; web ChatsPage `chatBackLabel`).
    var backTitle = "Chats"
    /// A one-to-one chat with someone you blocked: no call button.
    var blocked = false
    /// Refined: from an upright iPad on, Back is a pill with a name.
    var wide = false
    let back: () -> Void
    let viewProfile: () -> Void
    /// "…": the chat info page (ChatInfoView.swift).
    var showInfo: (() -> Void)? = nil

    /// "Active today" … for someone met in person (LastSeen.swift; web ChatsPage `headerLastSeen`).
    private var lastSeen: String? { model.chatLastSeen(conversation) }

    var body: some View {
        if RefinedDesign.isOn {
            RefinedChatHeader(conversation: conversation, partner: partner, lastSeen: lastSeen, backTitle: backTitle, wide: wide,
                              back: back, viewProfile: viewProfile, showInfo: showInfo) { callControls }
        } else {
            current
        }
    }

    private var current: some View {
        // One line, vertically centred: back link, avatar and name, call button.
        HStack(alignment: .center, spacing: 16) {
            Button(action: back) {
                HStack(spacing: 6.4) {
                    IconView(.back, width: 13.5, height: 24)
                    Text(backTitle).font(.lexend(12.8))
                }
                .foregroundStyle(theme.accent)
                .padding(.vertical, 7.2)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(backTitle == "Chats" ? L10n.Chats.a11yBackToChats : L10n.Chats.a11yBackTo(name: backTitle))
            .accessibilityIdentifier("breadcrumb")

            Button(action: viewProfile) {
                HStack(spacing: 10.4) {
                    if GroupChats.isGroup(conversation) {
                        GroupAvatar(conversation: conversation, size: 41.6)
                    } else if let partner {
                        PersonPhoto(person: partner, size: 41.6)
                    } else {
                        Avatar(path: nil, size: 41.6)
                    }
                    // Rough last seen under the name (docs/specs/last-seen.md; web `.partner-text`,
                    // `.chat-last-seen`: 0.72rem muted, one line): one-to-one chats only.
                    VStack(alignment: .leading, spacing: 0) {
                        Text(conversation.title)
                            .font(.lexend(14.4, .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        if let lastSeen {
                            Text(lastSeen)
                                .font(.lexend(11.5))
                                .foregroundStyle(theme.muted)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            // Left-aligned right next to the back link, not floating towards the middle (Marco,
            // 30 Nov 2026; web `.chat-header .partner { margin: 0 }`).
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(GroupChats.isGroup(conversation) ? L10n.Groups.a11yInfoFor(name: conversation.title) : conversation.title)
            .accessibilityIdentifier(GroupChats.isGroup(conversation) ? "group-info-open" : "view-profile")
            // The name stays the accessible name; the line describes it (web `aria-describedby`).
            .accessibilityValue(lastSeen ?? "")
            // Top right (owner, 5 Dec 2026, like Telegram; web ChatsPage): "…" opens the chat
            // info page, then the one call button, rightmost (tap: voice, hold: video).
            if let showInfo, conversation.request == nil {
                Button(action: showInfo) {
                    Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(theme.surface))
                        .overlay(Circle().strokeBorder(theme.line))
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Chats.a11yChatInfo)
                .accessibilityIdentifier("chat-info-open")
            }
            callControls
        }
        .padding(20)
        .frame(minHeight: 74)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    /// Group chats call the whole group (mesh, up to 6; docs/specs/calls.md "Group calls"):
    /// while a group call runs that you're not in, the header offers Join (web ChatsPage).
    @ViewBuilder private var callControls: some View {
        if conversation.request == nil && (GroupChats.isGroup(conversation) ? conversation.group?.pending != true : !blocked) {
            if GroupChats.isGroup(conversation), let calls = model.calls, calls.minimizedCall?.chatId != conversation.id,
               let running = calls.joinable(conversation.id) {
                JoinCallButton(call: running, title: conversation.title) { media in model.joinCall(conversation.id, media: media) }
            } else {
                ChatCallButton(conversation: conversation)
            }
        }
    }
}

// MARK: - Messages

/// The scrolling message log; stays at the newest message when one arrives.
struct MessageBubbleBounds: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static let log = "chat-log-viewport"
    static func status(_ id: String) -> String { "status/\(id)" }
    static func transcript(_ id: String) -> String { "transcript/\(id)" }

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

private struct ChatRowOffsets: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Where the message log's rows and its scroll offset are. Nothing is drawn from it, so it is a plain
/// object and not view state: every layout pass measures again, and as state each measurement asked
/// for another pass inside the running one. After a send that never ended and froze the app
/// (main thread at 100 % in one layout; found 24 Dec 2026).
@MainActor private final class LogMeasurements {
    var rowFrames: [String: CGFloat] = [:]
    var currentTop: CGFloat = 0
    var lastDistance: CGFloat = 0
    var nearBottom = true
    var repinning = false
}

struct ChatMessageLog: View {
    @Environment(\.chatTextSelection) private var textSelection
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scrollChrome) private var chrome
    let conversation: Conversation
    let width: CGFloat
    var playInlineVideo = true
    /// Opens the viewer at a photo or video of a message.
    var openMedia: (Message, Int) -> Void = { _, _ in }
    var showActions: (Message) -> Void = { _ in }
    var showReaction: (Message, ChatReaction) -> Void = { _, _ in }
    var expireMedia: (String) -> Void = { _ in }
    var selection: Set<String>? = nil
    var focusedMessage: String? = nil
    var onSelect: (String) -> Void = { _ in }
    var jumpId: String? = nil
    var jumpCount = 0
    var jump: (String) -> Void = { _ in }
    var firstUnread: String? = nil
    var unreadCount = 0
    var speakUnread: (() -> Void)? = nil
    var notificationMessage: String? = nil
    var notificationTap: UUID? = nil
    /// The settings on the chat start card open the chat info page.
    var openSettings: () -> Void = {}
    var openProfile: () -> Void = {}
    /// Disappearing messages: the line at the top of a group's history opens the picker.
    var openDisappearing: () -> Void = {}
    @State private var highlighted: String?
    @State private var showLatest = false
    @State private var viewportHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition()
    @State private var started = false
    /// The first seconds after opening: a replaced message list re-issues the opening scroll.
    @State private var holdOpening = false
    @State private var resumedTabScroll = false
    @State private var handledNotificationTap: UUID?

    // A nil selection follows the newest page as new messages arrive. A reader elsewhere
    // retains stable message IDs across polls, edits and changes in measured row heights.
    @State private var companions: [Message] = []
    @State private var companionIDs: [String] = []
    @State private var pageIDs: [String]?
    @State private var exhaustedBefore: String?
    @State private var exhaustedAfter: String?
    @State private var loadingPage = false
    @State private var showPageWait = false
    @State private var measured = LogMeasurements()
    @State private var retainedAnchor: (id: String, y: CGFloat)?
    @State private var scrollRequest = 0
    @State private var pendingScroll: (id: String, anchor: UnitPoint)?
    @State private var loadTask: Task<Void, Never>?
    @State private var stickingUntil = Date.distantPast
    // Following the newest message: set when the chat opens at the bottom or after a send, cleared
    // by the reader's own scrolling. While set, any change of the content height (an audio bubble
    // loading its waveform or transcript, a summary, an image) keeps the bottom in view.
    @State private var pinnedToBottom = false

    private var page: [Message] {
        guard let pageIDs else { return Array(conversation.messages.suffix(40)) }
        let ids = Set(pageIDs)
        return conversation.messages.filter { ids.contains($0.id) }
    }

    private func requestScroll(_ id: String, _ anchor: UnitPoint) {
        pendingScroll = (id, anchor)
        scrollRequest += 1
    }

    /// A sent or newly arrived latest message: back to the newest window, no half-finished paging
    /// anchor, and the bottom again once the swapped rows have measured (one early scroll lands
    /// in a not yet laid out list and shows a blank viewport).
    private func stickToBottom() {
        loadTask?.cancel()
        loadingPage = false
        retainedAnchor = nil
        pageIDs = nil
        // While the swapped rows settle, a transient scroll offset near the top must not page
        // older rows in (that dropped the newest rows, the sent one included, from the window).
        stickingUntil = Date().addingTimeInterval(1.2)
        pinnedToBottom = true
        requestScroll(Self.bottomId, .bottom)
        Task { @MainActor in
            for delay in [60, 200, 450, 900] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, pageIDs == nil, retainedAnchor == nil else { return }
                // The same edge request twice is no change to the binding and does nothing, so
                // an offset left past the shrunk content (blank log) would stay: reset it first.
                scrollPosition = ScrollPosition()
                await Task.yield()
                scrollPosition.scrollTo(edge: .bottom)
            }
        }
    }

    /// The opening position (first unread, else the bottom) is asked again after layout and
    /// whenever the loaded list is replaced, until the reader has had time to scroll on their own.
    private func settleOpening() {
        holdOpening = true
        Task { @MainActor in
            for delay in [80, 300] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, holdOpening else { return }
                reissueOpening()
            }
            try? await Task.sleep(for: .milliseconds(3700))
            holdOpening = false
        }
    }

    private func reissueOpening() {
        guard holdOpening, retainedAnchor == nil else { return }
        if let firstUnread {
            if page.contains(where: { $0.id == firstUnread }) { requestScroll(rowID(for: firstUnread, in: page), .top) }
        } else if pageIDs == nil {
            scrollPosition.scrollTo(edge: .bottom)
        }
    }

    private func rowID(for id: String, in rows: [Message]) -> String {
        for entry in CallCards.entries(rows) {
            if case .call(let card) = entry, [card.started?.id, card.ended?.id, card.transcript?.id, card.summary?.id].contains(id) {
                return entry.id
            }
        }
        return id
    }

    private func reveal(_ id: String, anchor: UnitPoint = .center) {
        loadTask?.cancel()
        loadingPage = false
        retainedAnchor = nil
        if page.contains(where: { $0.id == id }) {
            requestScroll(rowID(for: id, in: page), anchor)
            return
        }
        let live = model.guest.live
        loadTask = Task { @MainActor in
            let rows: [Message]
            if let live {
                guard let fetched = try? await live.historyPage(conversation.id, around: id),
                      fetched.contains(where: { $0.id == id }) else { return }
                rows = fetched
            } else {
                let messages = conversation.messages
                guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
                let start = max(0, min(messages.count - 40, index - 20))
                rows = Array(messages.dropFirst(start).prefix(40))
            }
            guard !Task.isCancelled else { return }
            pageIDs = rows.map(\.id)
            requestScroll(rowID(for: id, in: rows), anchor)
        }
    }

    private func loadAdjacent(older: Bool, fillingViewport: Bool = false) {
        let visible = page
        guard !loadingPage, let cursor = (older ? visible.first : visible.last)?.id,
              (older ? exhaustedBefore : exhaustedAfter) != cursor,
              older || cursor != conversation.messages.last?.id else { return }
        loadingPage = true
        loadTask = Task { @MainActor in
            defer { if !Task.isCancelled { loadingPage = false } }
            let rows: [Message]
            if let live = model.guest.live {
                do {
                    rows = try await live.historyPage(conversation.id, before: older ? cursor : nil, after: older ? nil : cursor)
                } catch { return }
            } else {
                let messages = conversation.messages
                guard let index = messages.firstIndex(where: { $0.id == cursor }) else { return }
                rows = Array(older ? messages[..<index].suffix(40) : messages[(index + 1)...].prefix(40))
            }
            guard !Task.isCancelled else { return }
            if rows.count < 40 {
                if older { exhaustedBefore = rows.first?.id ?? cursor }
                else { exhaustedAfter = rows.last?.id ?? cursor }
            }
            guard !rows.isEmpty else { return }
            if let lead = measured.rowFrames.filter({ $0.value >= 0 }).min(by: { $0.value < $1.value }) {
                retainedAnchor = (lead.key, lead.value)
            }
            let joined = older ? rows + visible : visible + rows
            // A window that ends at the newest message keeps its tail: dropping it would hide
            // the latest (just sent) messages behind a "load newer" page.
            let followsNewest = visible.last?.id == conversation.messages.last?.id
            let capacity = fillingViewport || followsNewest ? joined.count : max(120, visible.count)
            pageIDs = (older ? joined.prefix(capacity) : joined.suffix(capacity)).map(\.id)
            // The anchor row may not be mounted, or a call card may have taken its older
            // packet's ID. Jump back to it and release the anchor, or paging stops for good.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let anchor = retainedAnchor else { return }
            retainedAnchor = nil
            let shown = page
            if let cursorRow = (older ? shown.first(where: { $0.id == anchor.id }) : shown.last(where: { $0.id == anchor.id })) {
                requestScroll(rowID(for: cursorRow.id, in: shown), .top)
            } else {
                requestScroll(rowID(for: cursor, in: shown), .top)
            }
        }
    }

    private struct LogGeometry: Equatable {
        var top: CGFloat
        var distanceFromBottom: CGFloat
        var underfilled: Bool
    }

    /// The refined column is at most 640 wide.
    private var sidePadding: CGFloat { RefinedDesign.isOn ? max(16, ((width - 640) / 2).rounded()) : (width * 0.08).rounded() }
    private var bubbleWidth: CGFloat {
        let row = width - sidePadding * 2 - (selection == nil ? 0 : 40)
        return RefinedDesign.isOn ? min(448, max(120, row * 0.8)) : min(560, max(120, row * 0.86))
    }
    private var rowSpace: CGFloat { RefinedDesign.isOn ? 4 : 3.2 }

    private static let unreadDivider = "chat-unread-divider"

    private var playingMessage: String? {
        let readAloud = ReadAloudPlayer.shared
        if readAloud.currentChat == conversation.id { return readAloud.currentMessage }
        let voice = VoicePlaybackModel.shared.current
        return voice?.chatId == conversation.id ? voice?.messageId : nil
    }

    private var unreadDivider: some View {
        HStack(spacing: 10) {
            Rectangle().fill(theme.line).frame(height: 1)
            Text(unreadCount > 0 ? L10n.Chats.unreadMessages(count: unreadCount) : L10n.Chats.actionUnread)
                .font(RefinedDesign.isOn ? RefinedText.small : .lexend(11.5)).foregroundStyle(theme.muted)
            Rectangle().fill(theme.line).frame(height: 1)
        }
        .padding(.top, 7).padding(.bottom, 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(Self.unreadDivider)
    }

    var body: some View {
        let visibleRows = page
        let visibleIDs = visibleRows.map(\.id)
        let entries = ChatPageProjection.ordered(visibleRows, companions: companionIDs == visibleIDs ? companions : [])
        let unreadRow = firstUnread.map { rowID(for: $0, in: entries) }
        let senderColors = chatSenderColors(conversation)
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    let atStart = visibleRows.first?.id == conversation.messages.first?.id
                        && (model.guest.live == nil || visibleRows.count < 40 || exhaustedBefore == visibleRows.first?.id)
                    if !atStart {
                        olderRow(visibleRows.first?.id)
                    }
                    if atStart {
                    if conversation.group == nil, conversation.personIds.count == 1 {
                        ChatStartCard(conversation: conversation, openProfile: openProfile, openSettings: openSettings)
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    } else if conversation.community?.moderation?.tier != .cloudReview {
                        let pq = conversation.postQuantum == true
                        VStack(spacing: 3) {
                            Text(model.guest.isLive ? EncryptionLabel.sentence(.chat, postQuantum: pq) : L10n.Chats.demoNote)
                            if model.guest.isLive, !pq, conversation.request == nil {
                                Text(EncryptionLabel.upgradeHint).frame(maxWidth: 352).opacity(0.85)
                            }
                        }
                        .font(.lexend(9.6))
                        .foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4.8)
                        .padding(.bottom, 24)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("chat-encryption")
                        .accessibilityValue(model.guest.isLive ? EncryptionLabel.state(postQuantum: pq) : "demo")
                    }
                    if conversation.group?.pending == true {
                        Text(L10n.Groups.devicePending)
                            .font(.lexend(11.2, .medium)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                            .padding(.bottom, 16)
                            .accessibilityIdentifier("group-pending")
                    } else if conversation.enrolling == true {
                        // Web ChatsPage `.group-pending` (direct chats).
                        Text(L10n.Chats.enrolling(name: conversation.title))
                            .font(.lexend(11.2, .medium)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                            .padding(.bottom, 16)
                            .accessibilityIdentifier("chat-enrolling")
                    }
                    // A chat that started through a profile link (LinkChatTop.swift; web ChatsPage):
                    // the owner's "We've met in person" until you're connected, or for a guest the SocialHub card.
                    if conversation.group == nil, let linked = conversation.personIds.first,
                       conversation.link != nil, model.person(linked)?.connected != true,
                       model.incomingMetRequest(linked) != nil || conversation.link == "received" || model.guest.active {
                        LinkChatTop(conversation: conversation)
                            .padding(.horizontal, 12).padding(.bottom, 16)
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    }
                    // Admins: "Invite people" and join requests at the top of the history (GroupChatTop.swift).
                    if conversation.group != nil, GroupChats.isAdmin(conversation) {
                        GroupChatTop(conversation: conversation)
                            .padding(.horizontal, 12).padding(.bottom, 16)
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    }
                    // Disappearing messages (docs/specs/disappearing-messages.md; web `.disappearing-top`).
                    if conversation.request == nil, conversation.group != nil || conversation.personIds.count != 1 {
                        disappearingTop
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                    }
                    if conversation.messages.isEmpty {
                        welcome
                    }
                    }
                    let notice = model.voiceTranscriptionNotice(in: conversation.id)
                    let firstAfterNotice = notice.flatMap { date in
                        visibleRows.first(where: { ($0.sentAt ?? .distantPast) >= date })?.id
                    }
                    // One card per connected call (Marco, 13 Dec 2026; SocialHubKit `CallCards`).
                    let shown = CallCards.entries(entries)
                    let days: [String: String] = RefinedDesign.isOn ? ChatDays.headings(shown) : [:]
                    ForEach(shown) { entry in
                      VStack(spacing: 0) {
                      if let day = days[entry.id] {
                          RefinedChatDay(day: day).blur(radius: focusedMessage == nil ? 0 : 7)
                      }
                      if entry.id == unreadRow {
                          unreadDivider.id(Self.unreadDivider)
                          if let speakUnread {
                              SpeakNewMessagesButton(action: speakUnread)
                                  .disabled(ReadAloudPlayer.shared.blocked || ReadAloudPlayer.shared.confirmation)
                                  .padding(.top, 2).padding(.bottom, 7)
                          }
                      }
                      switch entry {
                      case .call(let card):
                        // A card with a transcript opens the message menu with only "Summarize" (web `summaryOnly`),
                        // through its transcript message.
                        let transcript = card.transcript
                        let cardMenu = transcript != nil && OnDeviceSummary.model != nil && selection == nil && textSelection == nil && conversation.request == nil
                        CallCardView(card: card, chatId: conversation.id, otherName: GroupChats.isGroup(conversation) ? nil : conversation.title,
                                     name: { model.person($0)?.name ?? L10n.Chats.someone }, person: { model.person($0) })
                            .padding(.vertical, rowSpace)
                            .anchorPreference(key: MessageBubbleBounds.self, value: .bounds) { anchor in
                                transcript.map { [$0.id: anchor] } ?? [:]
                            }
                            .blur(radius: focusedMessage == nil || focusedMessage == transcript?.id ? 0 : 7)
                            #if os(iOS)
                            .gesture(ChatTouchHold(enabled: cardMenu, open: { if let transcript { showActions(transcript) } }))
                            #endif
                            .accessibilityAction(named: Text(L10n.Chats.messageActions)) {
                                if cardMenu, let transcript { showActions(transcript) }
                            }
                      case .message(let message):
                        if message.id == firstAfterNotice { voiceTranscriptionNote }
                        if message.call != nil {
                            CallLineView(message: message, by: GroupChats.isGroup(conversation) ? model.person(message.authorId)?.name : nil)
                                // The same spacing as message bubbles (Marco, 6 Dec 2026; web `.call-line` margin).
                                .padding(.vertical, rowSpace)
                                .blur(radius: focusedMessage == nil ? 0 : 7)
                        } else if let system = message.system {
                            // Group events and the clear line: a centred line (web `.system-line`).
                            HStack(spacing: 6) {
                                Text(GroupChats.systemText(system, authorId: message.authorId, connected: { model.person($0)?.connected == true }) { model.person($0)?.name ?? L10n.Chats.someone })
                                // "Marco cleared the chat · 17:20" (web `[data-system="cleared"]`).
                                Text(system.type == .cleared ? "· \(ChatMessages.sentTime(message))" : ChatMessages.sentTime(message)).opacity(0.75)
                            }
                            .font(.lexend(11.5))
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12.8).padding(.vertical, 5.6)
                            .background(Capsule().fill(theme.surfaceSoft))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.4)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("system-line")
                            .blur(radius: focusedMessage == nil ? 0 : 7)
                        } else {
                            messageRow(message, authorColor: senderColors[message.authorId])
                                .padding(.vertical, rowSpace)
                                .blur(radius: focusedMessage == nil || focusedMessage == message.id ? 0 : 7)
                                .accessibilityHidden(focusedMessage != nil && focusedMessage != message.id)
                                .transition(message.authorId == "me" ? .identity : reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                      }
                      }
                      .id(entry.id)
                      .background {
                          GeometryReader { proxy in
                              Color.clear.preference(key: ChatRowOffsets.self,
                                  value: [entry.id: proxy.frame(in: .named("chat-message-log")).minY])
                          }
                      }
                    }
                    if notice != nil && firstAfterNotice == nil { voiceTranscriptionNote }
                    Color.clear.frame(height: 1).id(Self.bottomId)
                }
                .scrollTargetLayout()
                .padding(.horizontal, sidePadding)
                .padding(.top, RefinedDesign.isOn ? 8 : 16)
                .padding(.bottom, 16)
                // AI summaries shared by anyone in the chat show on their message (MessageSummaries.swift).
                .environment(\.sharedSummaries, OnDeviceSummary.visible ? MessageSummaries.shared(entries) : [:])
                .environment(\.summaryChatId, conversation.id)
            }
            // No scroll-hide in a chat (AppRoute.allowsScrollChrome); movement still restarts the
            // shell's idle timer like every scroller.
            .scrollPosition($scrollPosition)
            // Refined: a few messages stand at the bottom, beside the message field.
            .defaultScrollAnchor(RefinedDesign.isOn ? .bottom : .top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            // The keyboard, the composer growing and rotation resize the log: keep the newest message
            // at the bottom edge instead of leaving the offset where the old height put it.
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .task(id: visibleIDs) {
                guard !visibleRows.isEmpty else { return }
                let related: [Message]
                if let live = model.guest.live {
                    related = (try? await live.companions(for: visibleIDs, in: conversation.id)) ?? []
                } else {
                    let source = conversation.messages
                    related = await Task.detached(priority: .utility) {
                        ChatPageProjection.companions(of: visibleRows, in: source)
                    }.value
                }
                guard !Task.isCancelled else { return }
                companions = related
                companionIDs = visibleIDs
            }
            .task(id: loadingPage) {
                showPageWait = false
                guard loadingPage else { return }
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { showPageWait = true }
            }
            .overlay(alignment: .top) {
                if showPageWait { ProgressView().controlSize(.small).padding(5).allowsHitTesting(false) }
            }
            .onPreferenceChange(ChatRowOffsets.self) { offsets in
                measured.rowFrames = offsets
                guard let anchor = retainedAnchor, let now = offsets[anchor.id] else { return }
                let shift = now - anchor.y
                retainedAnchor = nil
                if abs(shift) > 0.5 { scrollPosition.scrollTo(y: max(0, measured.currentTop + shift)) }
            }
            .task(id: scrollRequest) {
                guard let request = pendingScroll else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                reader.scrollTo(request.id, anchor: request.anchor)
            }
            .onChange(of: pageIDs) { _, ids in
                var keep = Set(ids ?? [])
                keep.formUnion(selection ?? [])
                keep.formUnion(page.compactMap { $0.details?.replyTo })
                model.guest.live?.retainHistory(keep, in: conversation.id)
            }
            .onDisappear { loadTask?.cancel() }
            .onChange(of: jumpCount) { _, _ in
                guard let jumpId else { return }
                highlighted = jumpId
                reveal(jumpId)
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    if highlighted == jumpId { withAnimation { highlighted = nil } }
                }
            }
            .task(id: notificationTap) {
                guard let tap = notificationTap, let id = notificationMessage else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                handledNotificationTap = tap
                highlighted = id
                if let firstUnread { reveal(firstUnread, anchor: .top) } else { reveal(id) }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled && highlighted == id { withAnimation { highlighted = nil } }
            }
            .onChange(of: firstUnread) { _, id in
                // The unread boundary can arrive after a notification tap: it wins.
                if let id, !resumedTabScroll || notificationTap != nil {
                    reveal(id, anchor: .top)
                }
            }
            .onChange(of: playingMessage) { _, id in
                guard let id else { return }
                reveal(id)
            }
            .scrollDisabled(focusedMessage != nil)
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .coordinateSpace(name: "chat-message-log")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { old, new in
                viewportHeight = new
                // Keyboard open/close and a growing composer change the viewport height over an animation:
                // follow the newest message through it (no ScrollPosition reset: that jumps to the top first).
                guard started, old > 0, abs(new - old) > 1, pinnedToBottom || measured.nearBottom, retainedAnchor == nil else { return }
                pinnedToBottom = true
                Task { @MainActor in
                    for delay in [0, 150, 400] {
                        try? await Task.sleep(for: .milliseconds(delay))
                        guard !Task.isCancelled, pinnedToBottom else { return }
                        scrollPosition.scrollTo(edge: .bottom)
                        reader.scrollTo(Self.bottomId, anchor: .bottom)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                if conversation.id == LongChatBenchmark.chatID, !LongChatBenchmark.shared.result.isEmpty {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("benchmark-sample").accessibilityLabel(LongChatBenchmark.shared.result)
                }
            }
            .overlay(alignment: .topTrailing) {
                if conversation.id == LongChatBenchmark.chatID, ProcessInfo.processInfo.arguments.contains("-SHLongChatPrepend") {
                    Button("Page") { loadAdjacent(older: true) } // i18n-ignore: UI test fixture
                        .accessibilityIdentifier("benchmark-prepend")
                        .accessibilityValue(Text(verbatim: visibleRows.first?.id ?? ""))
                }
            }
            .accessibilityIdentifier("chat-messages")
            .transformAnchorPreference(key: MessageBubbleBounds.self, value: .bounds) { $0[MessageBubbleBounds.log] = $1 }
            .onAppear {
                if let notificationMessage {
                    if let firstUnread { reveal(firstUnread, anchor: .top) } else { reveal(notificationMessage) }
                } else if model.returningToTab, let saved = model.chatScrolls[conversation.id] {
                    resumedTabScroll = true
                    if saved.atBottom { scrollPosition.scrollTo(edge: .bottom); pinnedToBottom = true }
                    else if let id = saved.message { reveal(id, anchor: .top) }
                    else { scrollPosition.scrollTo(y: saved.top) }
                } else if let firstUnread {
                    reveal(firstUnread, anchor: .top)
                    settleOpening()
                } else {
                    reader.scrollTo(Self.bottomId, anchor: .bottom)
                    pinnedToBottom = true
                    settleOpening()
                }
                started = true
            }
            .onChange(of: conversation.messages.first?.id) { _, _ in reissueOpening() }
            .onChange(of: conversation.messages.count) { _, _ in reissueOpening() }
            // A new message keeps you at the newest only when you were there or sent it; reading
            // older messages is never interrupted (web ChatsPage `stick`).
            .onScrollGeometryChange(for: LogGeometry.self) { g in
                LogGeometry(top: max(0, g.contentOffset.y + g.contentInsets.top),
                            distanceFromBottom: g.contentSize.height - g.visibleRect.maxY,
                            underfilled: g.containerSize.height > 0 && g.contentSize.height <= g.containerSize.height + 1)
            } action: { _, geometry in
                measured.currentTop = geometry.top
                measured.lastDistance = geometry.distanceFromBottom
                // The content grew or shrank under a reader who follows the newest message (a
                // negative distance is an offset past the end: the blank viewport).
                if pinnedToBottom, started, retainedAnchor == nil, !measured.repinning, abs(geometry.distanceFromBottom) > 2,
                   visibleRows.last?.id == conversation.messages.last?.id {
                    measured.repinning = true
                    Task { @MainActor in
                        defer { measured.repinning = false }
                        for delay in [0, 120] {
                            try? await Task.sleep(for: .milliseconds(delay))
                            guard pinnedToBottom, !Task.isCancelled else { return }
                            scrollPosition = ScrollPosition()
                            await Task.yield()
                            scrollPosition.scrollTo(edge: .bottom)
                        }
                    }
                }
                let atLatest = visibleRows.last?.id == conversation.messages.last?.id
                measured.nearBottom = atLatest && geometry.distanceFromBottom < 120
                let latest = !atLatest || geometry.distanceFromBottom > 24
                if showLatest != latest { showLatest = latest }
                if geometry.underfilled && !visibleRows.isEmpty && notificationMessage == nil && firstUnread == nil {
                    loadAdjacent(older: true, fillingViewport: true)
                } else if started && retainedAnchor == nil && Date() >= stickingUntil {
                    // Any way of scrolling pages: a Mac wheel or scrollbar reports no drag phase.
                    if geometry.top < 360 { loadAdjacent(older: true) }
                    else if geometry.distanceFromBottom < 360 && !atLatest { loadAdjacent(older: false) }
                }
                if started {
                    let first = measured.rowFrames.filter { $0.value >= 0 }.min { $0.value < $1.value }?.key
                    model.chatScrolls[conversation.id] = (geometry.top, atLatest && geometry.distanceFromBottom <= 2, first)
                }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { pinnedToBottom = false }
                else if phase == .idle { pinnedToBottom = measured.lastDistance < 24 && visibleRows.last?.id == conversation.messages.last?.id }
            }
            .onChange(of: conversation.messages.last?.id) { old, new in
                guard playingMessage == nil, notificationTap == handledNotificationTap,
                      new != old, measured.nearBottom || conversation.messages.last?.authorId == "me" else { return }
                stickToBottom()
            }
            .overlay(alignment: .bottomTrailing) {
                if showLatest {
                    Button {
                        loadTask?.cancel()
                        loadingPage = false
                        pageIDs = nil
                        retainedAnchor = nil
                        requestScroll(Self.bottomId, .bottom)
                    } label: {
                        if RefinedDesign.isOn {
                            RefinedIcon(.chevronDown, size: 22)
                                .foregroundStyle(theme.ink)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surfaceStrong).refinedFloat())
                        } else {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(theme.surface))
                                .overlay(Circle().strokeBorder(theme.line))
                        }
                    }
                    .buttonStyle(.pressable)
                    .padding(9.6)
                    .accessibilityLabel(L10n.Chats.a11yJumpToLatest)
                    .accessibilityIdentifier("chat-jump-latest")
                }
            }
        }
    }

    static let bottomId = "chat-bottom"

    /// "Sent" goes under the newest own message the server has.
    private var lastOwnSent: String? {
        conversation.messages.last { $0.authorId == "me" && $0.system == nil && $0.call == nil
            && ($0.upload == nil || $0.upload?.phase == .sent) }?.id
    }

    /// The small centred line at the top of the history: the current setting with a tap to
    /// change it, or read-only with "Only admins can change this." for group members who aren't
    /// admins (web ChatsPage `.disappearing-top`).
    /// Shown until the first message is on screen. It loads the next page whenever the reader
    /// is at the top, and a tap asks again.
    private func olderRow(_ first: String?) -> some View {
        Button { loadAdjacent(older: true) } label: {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(L10n.Chats.loadingOlder).font(.lexend(11.2)).foregroundStyle(theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .task(id: "\(first ?? "")|\(loadingPage)") {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled && started && measured.currentTop < 200 { loadAdjacent(older: true) }
        }
        .accessibilityIdentifier("older-messages")
    }

    @ViewBuilder private var disappearingTop: some View {
        let on = (conversation.disappearing ?? 0) != 0
        let line = DisappearingTimer.topLine(conversation.disappearing)
        if DisappearingTimer.canChange(conversation) {
            Button(action: openDisappearing) {
                (Text(line + " ") + Text(DisappearingTimer.tapToChange).fontWeight(.semibold).foregroundStyle(theme.accent))
                    .font(.lexend(11.5))
                    .foregroundStyle(on ? theme.ink : theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12.8).padding(.vertical, 4.8)
                    .contentShape(Capsule())
            }
            .buttonStyle(.pressableFlat)
            .frame(maxWidth: .infinity)
            .padding(.top, 3.2).padding(.bottom, 9.6)
            .accessibilityLabel("\(line) \(DisappearingTimer.tapToChange)")
            .accessibilityValue(on ? "on" : "off")
            .accessibilityIdentifier("disappearing-top")
        } else {
            Text("\(line) \(DisappearingTimer.adminsOnly)")
                .font(.lexend(11.5))
                .foregroundStyle(on ? theme.ink : theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12.8).padding(.vertical, 4.8)
                .frame(maxWidth: .infinity)
                .padding(.top, 3.2).padding(.bottom, 9.6)
                .accessibilityValue(on ? "on" : "off")
                .accessibilityIdentifier("disappearing-top")
        }
    }

    @ViewBuilder private func messageRow(_ message: Message, authorColor: Int?) -> some View {
        let own = message.authorId == "me"
        let groupSender = GroupChats.isGroup(conversation) && !own
        let author = groupSender ? model.person(message.authorId) : nil
        let quote = message.details?.replyTo.flatMap { id in conversation.messages.first { $0.id == id } }
        let menuEnabled = selection == nil && textSelection == nil && conversation.request == nil
        VStack(spacing: 3) {
            HStack(alignment: .bottom, spacing: groupSender ? 8 : 4) {
                if groupSender { Color.clear.frame(width: 32, height: 32) }
                MessageBubble(message: message, own: own, authorName: groupSender ? chatSenderName(author) : nil,
                              authorColorSlot: authorColor, maxWidth: bubbleWidth,
                              chat: conversation, playInlineVideo: playInlineVideo, openMedia: { openMedia(message, $0) }, quote: quote,
                              jump: { if let id = message.details?.replyTo { jump(id) } },
                              expire: { expireMedia(message.id) },
                              onAuthor: groupSender ? { openAuthor(message.authorId) } : nil,
                              onMention: { openMention($0) },
                              onSharedPost: { openSharedPost($0) })
                    .task(id: message.details?.replyTo) {
                        if quote == nil, let reply = message.details?.replyTo, let live = model.guest.live {
                            _ = try? await live.historyPage(conversation.id, around: reply, limit: 1)
                        }
                    }
                    .modifier(OutgoingMessageMotion(id: message.id))
                    .allowsHitTesting(selection == nil)
            }
            .overlay(alignment: .leading) {
                if groupSender {
                    GeometryReader { proxy in
                        let frame = proxy.frame(in: .named("chat-message-log"))
                        let bottom = viewportHeight > 0 ? min(frame.maxY, viewportHeight - 8) : frame.maxY
                        let center = max(16, bottom - frame.minY - 16)
                        // The photo opens their profile too (web `.message-author-avatar-button`,
                        // hidden from assistive tech: the name is the accessible control).
                        Button { openAuthor(message.authorId) } label: {
                            ChatSenderAvatar(person: author, id: message.authorId)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityHidden(true)
                        .accessibilityIdentifier("message-author-avatar")
                        .position(x: 16, y: center)
                    }
                    .allowsHitTesting(selection == nil)
                }
            }
            if let reactions = message.details?.reactions, !reactions.isEmpty, selection == nil {
                FlowLayout(spacing: 5, alignTrailing: own) {
                    ForEach(reactions) { reaction in
                        ChatControlButton(title: reaction.emoji + " " + L10nFormat.number(reaction.people.count)) { showReaction(message, reaction) }
                            .accessibilityLabel(reaction.mine ? L10n.Chats.a11yRemoveYourReaction(emoji: reaction.emoji, count: L10nFormat.number(reaction.people.count))
                                                              : L10n.Chats.reactionCount(count: reaction.people.count, emoji: reaction.emoji))
                            .accessibilityIdentifier("chat-reaction-\(reaction.emoji)")
                    }
                }
                .padding(.leading, groupSender ? 40 : 0)
            }
            // Where an own message is (docs/specs/chat-sending.md; web MessageStatus). Photos,
            // videos and files show their progress and retry in the grid.
            if own, model.guest.isLive || (AppModel.chatMessageStateFixture != nil && message.isUnsent), selection == nil {
                let phase = message.upload?.phase
                if phase == .failed, message.media?.isEmpty ?? true {
                    MessageStatusLine(state: .failed, reason: message.upload?.error) { model.retryLive(message.id, in: conversation.id) }
                        .opacity(focusedMessage == message.id ? 0 : 1)
                        .anchorPreference(key: MessageBubbleBounds.self, value: .bounds) { [MessageBubbleBounds.status(message.id): $0] }
                } else if phase == .sending, message.media?.isEmpty ?? true {
                    MessageStatusLine(state: .sending)
                        .opacity(focusedMessage == message.id ? 0 : 1)
                        .anchorPreference(key: MessageBubbleBounds.self, value: .bounds) { [MessageBubbleBounds.status(message.id): $0] }
                } else if phase == nil || phase == .sent, message.id == lastOwnSent {
                    // Delivered and Read from the receipts (ChatReceipts.swift; docs/specs/chat-receipts.md).
                    MessageStatusLine(state: .sent, label: phase == .sent ? L10n.Chats.statusSent : ChatReceiptsLogic.label(conversation, message))
                }
            }
        }
        .overlay {
            if selection != nil {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { onSelect(message.id) }
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, selection == nil ? 0 : 40)
        .overlay(alignment: .topLeading) {
            if selection != nil { selectionCheck(message) }
        }
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 8).fill(
            highlighted == message.id || selection?.contains(message.id) == true ? theme.accentSoft : Color.clear
        ))
        #if os(iOS)
        // ChatTouchHold recognizes simultaneously (its delegate), so inner swipe and tap gestures don't swallow the hold.
        .gesture(ChatTouchHold(enabled: menuEnabled, open: { showActions(message) }))
        #endif
        // With a mouse (Mac) the menu opens only by right-click (MessageSecondaryClick): no hover
        // button on messages (Marco, 15 Dec 2026). VoiceOver uses the named action below.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-message-row-\(message.id)")
        .accessibilityAddTraits(playingMessage == message.id ? .isSelected : [])
        .accessibilityAction(named: Text(L10n.Chats.messageActions)) {
            if menuEnabled { showActions(message) }
        }
    }

    private var voiceTranscriptionNote: some View {
        Text("🔒 " + L10n.Voice.deviceEncryptionNote)
            .font(.lexend(11.5))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12.8).padding(.vertical, 5.6)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.surfaceSoft))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.4)
            .accessibilityIdentifier("voice-transcription-notice")
            .blur(radius: focusedMessage == nil ? 0 : 7)
    }

    /// A group member's name or photo: their regular profile, as Group info opens it (web
    /// ChatsPage `openPersonProfile`; docs/specs/group-chats.md "Profiles from a group").
    /// A space or event named in a message (docs/specs/chat-mentions.md): its page, which says
    /// "not available" when this account can't see it.
    private func openMention(_ mention: ChatMention) {
        guard selection == nil else { return }
        Haptics.tap()
        animate(reduced, Motion.page(reduced:)) {
            switch mention.kind {
            case .space: model.push(.space(mention.id))
            case .event: model.push(.event(mention.id))
            case .project: model.push(.project(mention.id))
            }
        }
    }

    /// A post shared in the chat (docs/specs/chat-shared-items.md): the normal full-screen post view.
    private func openSharedPost(_ id: String) {
        guard selection == nil else { return }
        Haptics.tap()
        animate(reduced, Motion.page(reduced:)) { model.push(.post(id)) }
    }

    private func openAuthor(_ id: String) {
        guard id != "me", selection == nil else { return }
        Haptics.tap()
        animate(reduced, Motion.page(reduced:)) { model.push(.person(id)) }
    }

    private func selectionCheck(_ message: Message) -> some View {
        let checked = selection?.contains(message.id) == true
        return Button { onSelect(message.id) } label: {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(.system(size: 17))
                .foregroundStyle(checked ? theme.accent : theme.ink)
                .frame(width: 32, height: 32)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(theme.line) }
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Chats.a11ySelectMessage)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("chat-message-check")
    }

    private var welcome: some View {
        VStack(spacing: 8) {
            Text(L10n.Chats.welcomeTitle).font(.lexend(22, .bold)).foregroundStyle(theme.ink)
            Text(GroupChats.isGroup(conversation)
                 ? L10n.Chats.welcomeGroup(name: conversation.title)
                 : L10n.Chats.welcomeChat(name: conversation.title))
                .font(.lexend(12.8)).foregroundStyle(theme.ink)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 48).padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

func chatSenderName(_ person: Person?) -> String {
    guard let person else { return L10n.Chats.someone }
    return person.handle.isEmpty ? person.name : person.handle
}

func chatSenderColors(_ chat: Conversation) -> [String: Int] {
    guard GroupChats.isGroup(chat) else { return [:] }
    let authors = chat.messages.filter { $0.system == nil && $0.call == nil }.map(\.authorId)
    return ChatMessages.senderColorSlots((chat.personIds + authors).filter { $0 != "me" })
}

private struct OutgoingMessageMotion: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let id: String
    @State private var trigger = false

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: trigger) { bubble, scale in
                bubble.scaleEffect(scale, anchor: .bottomTrailing)
            } keyframes: { _ in
                MoveKeyframe(0.94)
                CubicKeyframe(1.0, duration: 0.21)
            }
            .task(id: id) {
                if model.takeOutgoingMessageAnimation(id), !reduced { trigger.toggle() }
            }
    }
}

struct ChatSenderAvatar: View {
    let person: Person?
    let id: String

    var body: some View {
        Avatar(path: person?.avatar, size: 32, id: id, name: person?.name ?? L10n.Chats.someone)
    }
}

/// One message: a bubble with the time, or a sticker standing on its own.
struct MessageBubble: View {
    @Environment(\.chatTextSelection) private var textSelection
    @Environment(\.chatMenuMessage) private var menuMessage
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let message: Message
    let own: Bool
    var authorName: String?
    var authorColorSlot: Int? = nil
    let maxWidth: CGFloat
    /// Photos and videos (ChatMediaGridView) above the caption.
    var chat: Conversation? = nil
    var playInlineVideo = true
    var openMedia: (Int) -> Void = { _ in }
    var quote: Message? = nil
    var jump: () -> Void = {}
    var expire: () -> Void = {}
    /// Group chats: the author's name opens their profile (web MessageBubble `onAuthor`).
    var onAuthor: (() -> Void)? = nil
    /// A mentioned space or event opens its page (docs/specs/chat-mentions.md).
    var onMention: ((ChatMention) -> Void)? = nil
    /// A shared post opens in the full-screen post view (docs/specs/chat-shared-items.md).
    var onSharedPost: ((String) -> Void)? = nil
    private var selectingText: Bool { textSelection == message.id }

    private var speaking: Bool {
        ReadAloudPlayer.shared.currentChat == chat?.id && ReadAloudPlayer.shared.currentMessage == message.id
    }

    private var spokenOffset: Int? {
        let player = ReadAloudPlayer.shared
        guard player.progressChat == chat?.id, let progress = player.spoken[message.id],
              progress.text == message.text.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return progress.offset + (message.text.count - message.text.drop(while: { $0.isWhitespace }).count) - textRuns.skipped
    }

    private static let authorLight: [UInt32] = [0x9a4233, 0x126568, 0x855116, 0x6352a0, 0x346e42, 0x2f5d91, 0x9c3d66, 0x75501d]
    private static let authorDark: [UInt32] = [0xffa28f, 0x77d6d4, 0xffc776, 0xc0aeff, 0x95d8a2, 0x9fc9ff, 0xf8a5cc, 0xeac395]

    var body: some View {
        HStack(spacing: 0) {
            if own { Spacer(minLength: 0) }
            content
                .anchorPreference(key: MessageBubbleBounds.self, value: .bounds) { [message.id: $0] }
                .frame(maxWidth: maxWidth, alignment: own ? .trailing : .leading)
            if !own { Spacer(minLength: 0) }
        }
        .opacity(menuMessage == message.id ? 0 : 1)
        .environment(\.openURL, OpenURLAction { url in
            // "@Name" runs are links to socialhub-mention://space/<id> (see `messageText`).
            if url.scheme == Self.mentionScheme {
                if let mention = mentions.first(where: { Self.mentionURL($0) == url }) { onMention?(mention) }
                return .handled
            }
            guard GroupInvites.parse(url) != nil || SharedPostLink.postID(from: url) != nil || SharedPostLink.gathering(from: url) != nil || ShareLinks.target(url) != nil || ShortLinks.code(url) != nil
                    || PublicProfileShare.personId(url) != nil else { return .systemAction }
            model.openPostURL(url)
            return .handled
        })
        // Keep links and media controls independently reachable.
        .accessibilityElement(children: message.sticker == nil && linkAddress == nil && sharedItem == nil && message.callTranscript == nil && message.callSummary == nil
                              && onAuthor == nil && projectsOnTop.isEmpty && !messageText.runs.contains(where: { $0.link != nil }) ? .combine : .contain)
        .accessibilityIdentifier(own ? "message-own" : "message")
    }

    @ViewBuilder private func textBody() -> some View {
        if selectingText {
            ChatSelectableText(text: message.text, identifier: "selected-message-text")
        } else {
            ChatSpokenText(messageText, through: spokenOffset)
                .font(.lexend(Self.textSize))
                .lineSpacing(refined ? 3 : 2.4)
                .foregroundStyle(theme.ink)
                .tint(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(ChatMouseTextSelection())
                .background {
                    if message.id == LongChatBenchmark.lastID && chat?.id == LongChatBenchmark.chatID {
                        LongChatVisibilityProbe().allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("message-text")
        }
    }

    @ViewBuilder
    private var content: some View {
        if let sticker = message.sticker {
            VStack(alignment: own ? .trailing : .leading, spacing: 4) {
                if let authorName, !own {
                    authorLabel(authorName)
                }
                stickerView(sticker)
            }
        } else if projectsOnTop.isEmpty {
            bubble
                .background(bubbleShape.fill(own ? theme.accentSoft : theme.surface))
                .shadow(color: refined ? .clear : theme.ink.opacity(0.08), radius: 0.5, x: 0, y: 1)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if let authorName, !own {
                    authorLabel(authorName).padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
                }
                ForEach(projectsOnTop) { project in RefinedBubbleProject(mention: project, onOpen: onMention) }
                bubble
            }
            .frame(width: min(270, maxWidth), alignment: .leading)
            .background(own ? theme.accentSoft : theme.surface)
            .clipShape(bubbleShape)
        }
    }

    private var refined: Bool { RefinedDesign.isOn }
    private static var textSize: CGFloat { RefinedDesign.isOn ? 15 : DesignTokens.fontBody }

    private var bubble: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            if let authorName, !own, projectsOnTop.isEmpty {
                GridRow {
                    authorLabel(authorName)
                        .padding(.bottom, 4)
                }
            }
            // The first message of a chat an accepted message request opened (web MessageBubble).
            if message.details?.messageRequest == true {
                GridRow {
                    Text(MessageRequestCopy.chatLabel)
                        .font(.lexend(11))
                        .foregroundStyle(theme.muted)
                        .padding(.bottom, 4)
                        .accessibilityIdentifier("message-request-label")
                }
            }
            if message.details?.forwarded == true {
                GridRow { Text(L10n.Chats.forwarded).font(.lexend(11)).foregroundStyle(theme.muted).padding(.bottom, 4) }
            }
            if message.details?.deleted != true, message.details?.replyTo != nil {
                GridRow { ChatMessageQuote(original: quote, jump: jump).padding(.bottom, 4) }
            }
            // A reply to a profile picture (docs/specs/profile-picture-history.md).
            if let pictureReply = message.details?.pictureReply {
                GridRow { PictureReplyQuote(reply: pictureReply).padding(.bottom, 4) }
            }
            if let expiry = message.details?.expiry, expiry.status != .opened, message.upload == nil {
                GridRow { ChatExpiryIndicator(message: message, open: { openMedia(0) }) }
            } else if let chat, let media = message.media, media.contains(where: ChatMediaLogic.isVisual) {
                GridRow {
                    ChatMediaGridView(chat: chat, message: message, width: min(280, maxWidth * 0.8),
                                      playInlineVideo: playInlineVideo, open: openMedia)
                        .padding(.bottom, message.text.isEmpty ? 2 : 6)
                }
            }
            // Voice messages and files (docs/specs/chat-files.md).
            if let chat, !ChatFilesLogic.entries(message).isEmpty {
                GridRow {
                    ChatFilesView(chat: chat, message: message, width: message.media?.contains {
                        ChatFilesLogic.isPdf($0) && $0.thumbnail == true
                    } == true ? min(336, maxWidth * 0.86) : min(272, maxWidth * 0.78))
                        .padding(.bottom, message.text.isEmpty ? 2 : 6)
                }
            }
            if let expiry = message.details?.expiry, expiry.status == .opened, expiry.policy.kind == .timed {
                GridRow { ChatExpiryIndicator(message: message, expire: expire) }
            }
            if message.details?.deleted == true {
                GridRow {
                    Text(message.details?.copiesDiffer == true ? "⚠️ " + L10n.Chats.copiesDiffer : "🗑 " + L10n.Chats.thisMessageDeleted).font(.system(size: 16).italic())
                        .foregroundStyle(theme.ink.opacity(0.75))
                        .accessibilityIdentifier(message.details?.copiesDiffer == true ? "copies-differ" : "deleted-message")
                }
            } else if let attachment = message.attachment {
                GridRow {
                    if selectingText {
                        VStack(alignment: .leading) {
                            textBody()
                            Text(L10n.Chats.fileNamed(file: attachment))
                                .font(.lexend(Self.textSize)).foregroundStyle(theme.ink)
                        }
                    } else {
                        Text([message.text, L10n.Chats.fileNamed(file: attachment)].filter { !$0.isEmpty }.joined(separator: "\n"))
                            .font(.lexend(Self.textSize)).foregroundStyle(theme.ink)
                    }
                }
            } else if message.callTranscript == nil, message.callSummary == nil, !textRuns.runs.isEmpty, !message.text.isEmpty && (message.details?.expiry?.status == .opened || message.details?.expiry == nil || message.upload != nil) {

                GridRow {
                    // A shared post: its card; a shared event, space or project: the mention card
                    // (docs/specs/chat-shared-items.md). The link stays in the text for older apps.
                    if selectingText {
                        textBody()
                    } else if let place = message.chatPlace {
                        ChatPlaceCard(place: place, width: min(288, maxWidth * 0.9))
                    } else if let sharedItem, sharedItem.kind == .post {
                        SharedPostCardView(item: sharedItem, width: min(320, maxWidth * 0.82), onOpen: onSharedPost)
                            .padding(.bottom, 1.6)
                    } else if let sharedMention {
                        MentionCard(mention: sharedMention, onOpen: onMention)
                            .frame(width: min(300, maxWidth * 0.82))
                    } else if let linkAddress {
                        ChatLinkCard(url: linkAddress, preview: message.details?.linkPreview)
                    } else {
                        if chat != nil, message.details?.expiry == nil {
                            VoiceSummaryView(messageId: message.id, part: "text", text: message.text, followingPlayback: speaking, fullText: textBody)
                                .id(message.text)
                        } else {
                            textBody()
                        }
                    }
                }
                // Mentioned spaces and events: a compact card each (web `.mention-cards`).
                if mentions.count > projectsOnTop.count {
                    GridRow {
                        VStack(spacing: 5.6) {
                            ForEach(mentions.filter { !projectsOnTop.contains($0) }) { mention in MentionCard(mention: mention, onOpen: onMention) }
                        }
                        .frame(maxWidth: min(300, maxWidth * 0.82))
                        .padding(.top, 6.4).padding(.bottom, 1.6)
                    }
                }
            }
            GridRow {
                HStack(spacing: 4) {
                    // Disappearing messages (docs/specs/disappearing-messages.md): the timer glyph.
                    if let expiresAt = message.expiresAt { MessageTimerGlyph(expiresAt: expiresAt) }
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(refined ? ChatDays.editClock(message) : ChatMessages.editLabel(message, now: context.date))
                            .accessibilityIdentifier("message-sent-time")
                            .help(ChatMessages.editDate(message)?.formatted(date: .abbreviated, time: .shortened) ?? "")
                    }
                }
                    .font(.lexend(refined ? 12 : 11.2))
                    .foregroundStyle(theme.muted)
                    .padding(.top, refined ? 2 : 2.4)
                    .gridCellAnchor(.trailing)
            }
        }
        .padding(.top, refined ? 10 : 10.4)
        .padding(.horizontal, refined ? 14 : DesignTokens.bubblePaddingInline)
        .padding(.bottom, refined ? 10 : 5.6)
    }

    /// The author's name; in a group a button to their profile (web `.message-author-name`).
    @ViewBuilder private func authorLabel(_ name: String) -> some View {
        let label = Text(name).font(refined ? RefinedText.smallStrong : .lexend(11.2, .bold)).foregroundStyle(authorColor)
        if let onAuthor {
            Button(action: onAuthor) { label.contentShape(Rectangle()) }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(GroupProfiles.openProfileLabel(name))
                .accessibilityIdentifier("message-author-name")
        } else {
            label
        }
    }

    private var authorColor: Color {
        let palette = theme.isDark ? Self.authorDark : Self.authorLight
        let slot = authorColorSlot ?? Int(DemoMedia.hash(message.authorId) % 8)
        if slot < palette.count { return .hex(palette[slot]) }
        let hue = (Double(slot - 8) * 137.508).truncatingRemainder(dividingBy: 360) / 360
        // Convert the HSL values used by MessageBubble.css to SwiftUI's HSB values.
        let lightness = theme.isDark ? 0.73 : 0.34
        let saturation = theme.isDark ? 0.68 : 0.56
        let brightness = lightness + saturation * min(lightness, 1 - lightness)
        return Color(hue: hue, saturation: 2 * (1 - lightness / brightness), brightness: brightness)
    }

    private var messageText: AttributedString {
        textRuns.runs.reduce(into: AttributedString()) { text, run in
            if let mention = run.mention {
                // "@Name": highlighted and tappable (web `.mention-inline`).
                var segment = AttributedString(run.text)
                segment.font = .lexend(refined ? 15 : 16, .semibold)
                segment.backgroundColor = theme.accent.opacity(0.14)
                if onMention != nil { segment.link = Self.mentionURL(mention) }
                text += segment
                return
            }
            for part in ChatMessages.textParts(run.text) {
                var segment = AttributedString(part.text)
                if let url = part.url {
                    segment.link = url
                    segment.underlineStyle = .single
                }
                text += segment
            }
        }
    }

    /// Only mentions still named in the (possibly edited) text count.
    private var mentions: [ChatMention] {
        guard message.details?.deleted != true, message.sticker == nil else { return [] }
        return ChatMentions.inText(message.text, message.details?.mentions ?? [])
    }

    /// Refined: mentioned projects stand with picture and name on top of the bubble.
    private var projectsOnTop: [ChatMention] {
        guard refined, message.media?.isEmpty != false else { return [] }
        return mentions.filter { $0.kind == .project }
    }

    private var textRuns: (runs: [(text: String, mention: ChatMention?)], skipped: Int) {
        let runs = ChatMentions.parts(message.text, mentions)
        // Two statements: Xcode 27.3 (the TestFlight Mac) cannot compile the ?: form of these tuples.
        guard !projectsOnTop.isEmpty else { return (runs, 0) }
        return ChatMentions.withoutProjectsAtEnds(runs)
    }

    static let mentionScheme = "socialhub-mention"
    static func mentionURL(_ mention: ChatMention) -> URL? {
        var components = URLComponents()
        components.scheme = mentionScheme
        components.host = mention.kind.rawValue
        components.path = "/" + mention.id
        return components.url
    }

    /// The post, event, space or project shared in this message, or a bare link of this app to one.
    private var sharedItem: SharedItem? { SharedItems.messageShared(message) }

    /// A shared event, space or project as the mention card shows it: as this device has it, else
    /// the sender's snapshot (nil: only its link, which stays a link card).
    private var sharedMention: ChatMention? {
        guard let item = sharedItem, item.kind != .post else { return nil }
        return model.gatheringMention(kind: item.kind.rawValue, id: item.id) ?? item.mention
    }

    private var linkAddress: URL? {
        guard message.media?.isEmpty != false, message.details?.expiry == nil else { return nil }
        return ChatLinkPreview.address(message.text)
    }

    private var bubbleShape: UnevenRoundedRectangle {
        let corner: CGFloat = refined ? 20 : DesignTokens.radiusBubble
        let tail: CGFloat = refined ? 6 : DesignTokens.radiusBubbleTail
        return UnevenRoundedRectangle(topLeadingRadius: corner, bottomLeadingRadius: own ? corner : tail,
                                      bottomTrailingRadius: own ? tail : corner, topTrailingRadius: corner, style: .continuous)
    }

    private func stickerView(_ sticker: MessageSticker) -> some View {
        VStack(alignment: .trailing, spacing: 2.4) {
            StickerMessageView(sticker: sticker, messageId: message.id, chatId: chat?.id, own: own,
                               coverImported: chat.map { CommunityReviewPolicy.protects($0, message) } ?? false)
            HStack(spacing: 4) {
                if let expiresAt = message.expiresAt { MessageTimerGlyph(expiresAt: expiresAt) }
                Text(refined ? ChatDays.clock(message) : ChatMessages.sentTime(message))
            }
                .font(.lexend(refined ? 12 : 11.2))
                .foregroundStyle(theme.muted)
                .padding(.vertical, 1.6).padding(.horizontal, 7.2)
                .background(Capsule().fill(theme.surface.opacity(0.85)))
        }
        .accessibilityIdentifier("sticker-message")
    }
}

/// The small line under the sender's own bubble: "Sending…", "Sent", or "Not sent · Retry" with
/// the reason (docs/specs/chat-sending.md; web MessageStatus).
struct MessageStatusLine: View {
    enum State { case sending, sent, failed }
    @Environment(\.theme) private var theme
    let state: State
    var reason: String? = nil
    /// Sent messages: "Sent", "Delivered", "Read by 2 of 4" or "Read".
    var label = L10n.Chats.statusSent
    var retry: () -> Void = {}

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            switch state {
            case .failed:
                Button(action: retry) {
                    Text(L10n.Chats.notSentRetry).font(.lexend(11.5, .bold)).foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("message-retry")
                if let reason { Text(reason).font(.lexend(11)).foregroundStyle(theme.muted).multilineTextAlignment(.trailing) }
            case .sending:
                Text(L10n.Chats.sending).font(.lexend(11.5)).foregroundStyle(theme.muted).accessibilityIdentifier("message-sending")
            case .sent:
                Text(label).font(.lexend(11.5)).foregroundStyle(theme.muted).accessibilityIdentifier("message-sent")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 5.6)
    }
}
