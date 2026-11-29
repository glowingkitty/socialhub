// One conversation: "‹ Chats" back link, the partner (avatar, name, "View profile"), the
// "Demo conversation · saved on this device" note, message bubbles (incoming on surface,
// mine on accent-soft, stickers without a bubble) and the composer pinned above the bottom
// bar. Works full screen (phone, iPad portrait: under the 80pt top bar, above the bottom bar)
// and inside the context pane (wide screens).
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (conversation section, panel-only
// layout), ChatsPage.css, frontend/src/lib/components/MessageBubble.tsx, MessageBubble.css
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
    /// The full-screen viewer of a chat photo or video (ChatMediaViews.swift).
    @State private var viewer: ChatMediaViewerTarget?

    var body: some View {
        ZStack {
            chatBody
            if groupInfoOpen {
                GroupInfoView(conversationId: conversationId, close: { animate(reduced, Motion.small(reduced:)) { groupInfoOpen = false } })
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
    }

    private var chatBody: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                if let chat = model.conversation(conversationId) {
                    ChatHeader(conversation: chat, partner: model.chatPartner(chat), backTitle: model.breadcrumbTitle, back: back, viewProfile: viewProfile)
                    ChatMessageLog(conversation: chat, width: proxy.size.width) { message, index in
                        viewer = ChatMediaViewerTarget(messageId: message.id, index: index)
                    }
                        .onPinchClose(enabled: true, back)
                    // Files are for accounts: guests see the attach button dimmed with the reason.
                    MessageComposer(onSend: send, onSticker: sendSticker,
                                    attachLockedReason: model.guest.active ? "Create an account to send files" : nil,
                                    onSendFile: model.guest.isLive ? sendFile : nil,
                                    onSendMedia: { text, sources, prepared in
                                        Haptics.tap()
                                        model.sendChatMedia(text, sources: sources, prepared: prepared, in: conversationId)
                                    },
                                    prepareMedia: { source, progress in try await model.prepareChatItem(source, progress: progress) },
                                    discardMedia: { model.discardChatItem($0) })
                        .id(chat.id)
                } else {
                    missing
                }
            }
            // Phones: no global top bar over a chat; with the bars hidden the field moves down to
            // the bottom edge (above the home indicator), and comes back up with the tab bar.
            .padding(.top, inPane || chrome.chatOwnsTop ? 0 : TopBar.height - 10)
            .padding(.bottom, inPane ? 8 : chrome.hidden ? 8 : BottomNav.height + 8)
            .animation(Motion.chrome(reduced: reduced), value: chrome.hidden)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .background(theme.page)
        .onAppear {
            model.markChatRead(conversationId)
            model.setOpenLiveChat(conversationId)
        }
        .onDisappear {
            if model.guest.live?.openChatId == conversationId { model.setOpenLiveChat(nil) }
        }
        .coverPresentation(item: $viewer) { target in
            ChatMediaViewer(chatId: conversationId, start: target) { viewer = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-screen")
    }

    private var missing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Breadcrumb(title: model.breadcrumbTitle, action: back)
            Text("This conversation is no longer on this device.")
                .font(.lexend(16)).foregroundStyle(theme.muted)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Actions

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

    private func send(_ text: String) {
        model.guest.require(.chat) {
            Haptics.tap()
            withAnimation(Motion.small(reduced: reduced)) { model.sendChatMessage(text, in: conversationId) }
        }
    }

    /// Accounts in live mode: a picked file goes through the core with the text.
    private func sendFile(_ text: String, _ file: URL) {
        Haptics.tap()
        model.sendLive(text, in: conversationId, file: file)
    }

    private func sendSticker(_ sticker: MessageSticker) {
        model.guest.require(.chat) {
            Haptics.tap()
            withAnimation(Motion.small(reduced: reduced)) { model.sendSticker(sticker, in: conversationId) }
        }
    }
}

// MARK: - Header

struct ChatHeader: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scrollChrome) private var chrome
    let conversation: Conversation
    let partner: Person?
    /// Where Back goes: "Chats" from the list, the person when opened from their profile
    /// (route stack; web ChatsPage `chatBackLabel`).
    var backTitle = "Chats"
    let back: () -> Void
    let viewProfile: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Button(action: back) {
                HStack(spacing: 6.4) {
                    IconView(.back, width: 13.5, height: 24)
                    Text(backTitle).font(.lexend(12.8))
                }
                .foregroundStyle(theme.accent)
                .padding(.vertical, 7.2)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(backTitle == "Chats" ? "Back to chats" : "Back to \(backTitle)")
            .accessibilityIdentifier("breadcrumb")
            .offset(y: chrome.hidden && !chrome.chatOwnsTop ? -62 : 0)
            .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)

            Button(action: viewProfile) {
                HStack(spacing: 10.4) {
                    if GroupChats.isGroup(conversation) {
                        GroupAvatar(conversation: conversation, size: 41.6)
                    } else if let partner {
                        PersonPhoto(person: partner, size: 41.6)
                    } else {
                        Avatar(path: nil, size: 41.6)
                    }
                    VStack(alignment: .leading, spacing: 3.2) {
                        Text(conversation.title)
                            .font(.lexend(14.4, .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.lexend(9.6))
                            .foregroundStyle(theme.ink)
                    }
                }
            }
            .buttonStyle(.pressableFlat)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(GroupChats.isGroup(conversation) ? "Group info for \(conversation.title)" : "\(conversation.title), \(subtitle)")
            .accessibilityIdentifier(GroupChats.isGroup(conversation) ? "group-info-open" : "view-profile")
        }
        .padding(20)
        .frame(minHeight: 74)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
        // Phones: the whole header folds away with the tab bar while scrolling the history.
        .padding(.top, folded ? -74 : 0)
        .opacity(folded ? 0 : 1)
        .allowsHitTesting(!folded)
        .accessibilityHidden(folded)
        .animation(reduced ? nil : Motion.chrome, value: folded)
    }

    private var folded: Bool { chrome.hidden && chrome.chatOwnsTop }

    private var subtitle: String {
        GroupChats.isGroup(conversation) ? "\(conversation.personIds.count + 1) members · Group info" : "View profile"
    }
}

// MARK: - Messages

/// The scrolling message log; stays at the newest message when one arrives.
struct ChatMessageLog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scrollChrome) private var chrome
    let conversation: Conversation
    let width: CGFloat
    /// Opens the viewer at a photo or video of a message.
    var openMedia: (Message, Int) -> Void = { _, _ in }

    private var sidePadding: CGFloat { (width * 0.08).rounded() }
    private var bubbleWidth: CGFloat { min(560, max(120, (width - sidePadding * 2) * 0.86)) }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    Text(model.guest.isLive ? "End-to-end encrypted conversation" : "Demo conversation · saved on this device")
                        .font(.lexend(9.6))
                        .foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4.8)
                        .padding(.bottom, 24)
                    if conversation.group?.pending == true {
                        Text("This device is being added to the group. Open SocialHub on one of your other devices, or wait for an admin.")
                            .font(.lexend(11.2, .medium)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                            .padding(.bottom, 16)
                            .accessibilityIdentifier("group-pending")
                    }
                    if conversation.messages.isEmpty {
                        welcome
                    }
                    ForEach(conversation.messages) { message in
                        if let system = message.system {
                            // Group events: a centred line (web `.system-line`).
                            HStack(spacing: 6) {
                                Text(GroupChats.systemText(system, authorId: message.authorId) { model.person($0)?.name ?? "Someone" })
                                Text(message.time).opacity(0.75)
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
                        } else {
                            MessageBubble(message: message, own: message.authorId == "me",
                                          authorName: authorName(message), maxWidth: bubbleWidth,
                                          chat: conversation, openMedia: { openMedia(message, $0) })
                                .padding(.vertical, 3.2)
                                .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    Color.clear.frame(height: 1).id(Self.bottomId)
                }
                .padding(.horizontal, sidePadding)
                .padding(.vertical, 16)
            }
            .collapsesChatChrome(onCollapse: chrome.collapse, onRestore: chrome.hidden ? chrome.restore : nil)
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("chat-messages")
            .onAppear { reader.scrollTo(Self.bottomId, anchor: .bottom) }
            .onChange(of: conversation.messages.count) { _, _ in
                withAnimation(Motion.small(reduced: reduced)) { reader.scrollTo(Self.bottomId, anchor: .bottom) }
            }
        }
    }

    static let bottomId = "chat-bottom"

    private func authorName(_ message: Message) -> String? {
        guard GroupChats.isGroup(conversation), message.authorId != "me" else { return nil }
        return model.person(message.authorId)?.name
    }

    private var welcome: some View {
        VStack(spacing: 8) {
            Text("Start with a hello.").font(.lexend(22, .bold)).foregroundStyle(theme.ink)
            Text(GroupChats.isGroup(conversation)
                 ? "This is the beginning of the group \u{201C}\(conversation.title)\u{201D}."
                 : "This is the beginning of your conversation with \(conversation.title).")
                .font(.lexend(12.8)).foregroundStyle(theme.ink)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 48).padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

/// One message: a bubble with the time, or a sticker standing on its own.
struct MessageBubble: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let message: Message
    let own: Bool
    var authorName: String?
    let maxWidth: CGFloat
    /// Photos and videos (ChatMediaGridView) above the caption.
    var chat: Conversation? = nil
    var openMedia: (Int) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 0) {
            if own { Spacer(minLength: 0) }
            content
                .frame(maxWidth: maxWidth, alignment: own ? .trailing : .leading)
            if !own { Spacer(minLength: 0) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(own ? "message-own" : "message")
    }

    @ViewBuilder
    private var content: some View {
        if let sticker = message.sticker {
            stickerView(sticker)
        } else {
            bubble
        }
    }

    private var bubble: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            if let authorName, !own {
                GridRow {
                    Text(authorName)
                        .font(.lexend(11.2, .bold))
                        .foregroundStyle(theme.accent)
                        .padding(.bottom, 4)
                }
            }
            if let chat, let media = message.media, !media.isEmpty {
                GridRow {
                    ChatMediaGridView(chat: chat, message: message, width: min(280, maxWidth * 0.8), open: openMedia)
                        .padding(.bottom, message.text.isEmpty ? 2 : 6)
                }
            }
            if message.media?.isEmpty == false && message.text.isEmpty {
                EmptyView()
            } else {
            GridRow {
                Group {
                    if let url = URL(string: message.text), SharedPostLink.postID(from: url) != nil || ShareLinks.target(url) != nil {
                        Button { model.openPostURL(url) } label: {
                            Text(message.text).underline().multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityAddTraits(.isLink)
                    } else {
                        Text(message.text)
                    }
                }
                    .font(.lexend(16))
                    .lineSpacing(2.4)
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            }
            GridRow {
                Text(message.time)
                    .font(.lexend(11.2))
                    .foregroundStyle(theme.muted)
                    .padding(.top, 2.4)
                    .gridCellAnchor(.trailing)
            }
        }
        .padding(.top, 10.4)
        .padding(.horizontal, 12.8)
        .padding(.bottom, 5.6)
        .background(bubbleShape.fill(own ? theme.accentSoft : theme.surface))
        .shadow(color: theme.ink.opacity(0.08), radius: 0.5, x: 0, y: 1)
    }

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: own ? 16 : 3.2,
                               bottomTrailingRadius: own ? 3.2 : 16, topTrailingRadius: 16, style: .continuous)
    }

    private func stickerView(_ sticker: MessageSticker) -> some View {
        VStack(alignment: .trailing, spacing: 2.4) {
            WebPhoto(path: sticker.src, contentMode: .fit)
                .frame(width: 144, height: 144)
                .shadow(color: theme.ink.opacity(0.22), radius: 1.5, x: 0, y: 2)
                .accessibilityLabel("Sticker: \(sticker.alt)")
            Text(message.time)
                .font(.lexend(11.2))
                .foregroundStyle(theme.muted)
                .padding(.vertical, 1.6).padding(.horizontal, 7.2)
                .background(Capsule().fill(theme.surface.opacity(0.85)))
        }
        .accessibilityIdentifier("sticker-message")
    }
}
