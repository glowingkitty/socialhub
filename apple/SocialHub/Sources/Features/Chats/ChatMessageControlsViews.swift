// Web counterparts: ChatMessageActions.tsx, ChatMessageActions.css, MessageBubble.tsx.
import SwiftUI
import SocialHubKit
#if os(macOS)
import AppKit
#endif

enum MessageControlPanel: Hashable {
    case actions(String), edit(String), forward([String]), delete([String]), clear, chatOptions, reaction(String, String)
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
                        let name = original.authorId == "me" ? "You" : model.person(original.authorId)?.name ?? "Someone"
                        Text((replyDraft ? "Reply to " : "") + name).font(.lexend(12, .bold)).lineLimit(1)
                        Text(original.text.isEmpty ? "Media" : String(original.text.split(separator: "\n").first ?? ""))
                            .font(.lexend(12)).lineLimit(1)
                    } else { Text("Original message unavailable").font(.lexend(12)) }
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
                    Label(once ? "Viewed" : "Media expired", systemImage: once ? "flame.fill" : "timer")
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
                            Label(once ? "View once" : "Timed media", systemImage: once ? "flame.fill" : "timer")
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
    let close: () -> Void
    let show: (MessageControlPanel) -> Void
    let reply: (Message) -> Void
    let select: (Message) -> Void
    let submit: (ChatMessageAction) async throws -> Void
    let forward: ([Message], Set<String>) async throws -> Void
    @State private var edited = ""
    @State private var browseEmoji = false
    @State private var query = ""
    @State private var destinations: Set<String> = []
    @State private var busy = false
    @State private var error: String?

    private let quick = [("❤️", "Heart"), ("👍", "Thumbs up"), ("😂", "Laugh"), ("😮", "Wow"), ("😢", "Sad")]
    private func message(_ id: String) -> Message? { chat.messages.first { $0.id == id } }
    private func messages(_ ids: [String]) -> [Message] { chat.messages.filter { ids.contains($0.id) } }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { if !busy { close() } }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    contents
                    if let error { Text(error).font(.lexend(13)).foregroundStyle(theme.ink) }
                    ChatControlButton(title: "Close", action: close).disabled(busy)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 420, maxHeight: browseEmoji || isForward ? 390 : 300)
            .background(RoundedRectangle(cornerRadius: 17).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(theme.line))
            .padding(10)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-message-dialog")
        .onAppear { if case let .edit(id) = panel { edited = message(id)?.text ?? "" } }
        .onKeyPress(.escape) { if !busy { close() }; return .handled }
    }

    private var isForward: Bool { if case .forward = panel { return true }; return false }
    private func title(_ text: String) -> some View { Text(text).font(.lexend(17, .bold)).foregroundStyle(theme.ink) }
    private func perform(_ job: @escaping @MainActor () async throws -> Void) {
        busy = true; error = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await job(); close() }
            catch { self.error = CoreErrors.message(error, fallback: "Couldn’t update the messages.") }
        }
    }

    @ViewBuilder private var contents: some View {
        switch panel {
        case let .actions(id):
            if let message = message(id) { actions(message) }
        case let .edit(id):
            title("Edit message")
            TextField("Edit message", text: $edited, axis: .vertical)
                .font(.lexend(16)).padding(8).background(theme.surfaceSoft).accessibilityIdentifier("chat-message-edit")
            ChatControlButton(title: "Save edit", emphasized: true) {
                perform { try await submit(.edit(id, edited.trimmingCharacters(in: .whitespacesAndNewlines))) }
            }.disabled(edited.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
        case let .forward(ids):
            title("Forward messages")
            TextField("Search chats", text: $query).font(.lexend(16)).padding(8).background(theme.surfaceSoft)
            ForEach(model.state.conversations.filter { chat in
                chat.group?.pending != true && (query.isEmpty || chat.title.localizedCaseInsensitiveContains(query))
            }) { target in
                Button {
                    if destinations.contains(target.id) { destinations.remove(target.id) } else { destinations.insert(target.id) }
                } label: {
                    Label(target.title, systemImage: destinations.contains(target.id) ? "checkmark.circle.fill" : "circle")
                        .font(.lexend(14)).foregroundStyle(theme.ink).padding(.vertical, 4)
                }
                .buttonStyle(.pressable)
            }
            ChatControlButton(title: "Forward", emphasized: true) {
                perform { try await forward(messages(ids), destinations) }
            }.disabled(destinations.isEmpty || busy || !messages(ids).allSatisfy(\.mayForward))
        case let .delete(ids):
            title("Delete messages")
            ChatControlButton(title: "Delete for me") { perform { try await submit(.hide(ids)) } }.disabled(busy)
            if !ids.isEmpty && messages(ids).allSatisfy(\.mayDelete) {
                ChatControlButton(title: "Delete for everyone") {
                    perform { for id in ids { try await submit(.delete(id)) } }
                }.disabled(busy)
            }
        case .chatOptions:
            ChatControlButton(title: "Clear chat") { show(.clear) }.disabled(chat.messages.isEmpty)
        case .clear:
            title("Clear chat")
            Text("Clear this chat for you on all your devices?").font(.lexend(14))
            ChatControlButton(title: "Clear chat") {
                perform { try await submit(.clear(chat.messages.compactMap { $0.details?.sequence }.max() ?? 0)) }
            }.disabled(busy)
        case let .reaction(id, emoji):
            title("Reactions")
            if let reaction = message(id)?.details?.reactions?.first(where: { $0.id == emoji }) {
                ForEach(reaction.people) { person in
                    Text("\(emoji) \(person.id == "me" ? "You" : model.person(person.id)?.name ?? person.name)")
                        .font(.lexend(14))
                }
                if reaction.mine {
                    ChatControlButton(title: "Remove my reaction") { perform { try await submit(.react(id, emoji, false)) } }
                }
            }
        }
    }

    @ViewBuilder private func actions(_ message: Message) -> some View {
        if message.details?.deleted != true {
            HStack(spacing: 4) {
                ForEach(quick.indices, id: \.self) { index in
                    let (emoji, name) = quick[index]
                    ChatControlButton(title: emoji) { react(message, emoji) }.accessibilityLabel(name)
                }
                ChatControlButton(title: "+") { browseEmoji.toggle() }.accessibilityLabel("Choose another emoji")
            }
            if browseEmoji {
                TextField("Search emoji", text: $query).font(.lexend(16)).padding(8).background(theme.surfaceSoft)
                LazyVGrid(columns: Array(repeating: GridItem(.adaptive(minimum: 36)), count: 1)) {
                    ForEach(Array(EmojiLookup.search(query, in: model.fixtures.emojiCategories).prefix(100)), id: \.char) { item in
                        ChatControlButton(title: item.char) { react(message, item.char) }.accessibilityLabel(item.name)
                    }
                }
            }
        }
        let visible = message.details?.deleted != true && message.details?.expiry == nil
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], alignment: .leading, spacing: 7) {
            if visible {
                ChatControlButton(title: "Reply") { reply(message); close() }
                if !message.text.isEmpty {
                    ChatControlButton(title: "Copy") { Pasteboard.copy(message.text); close() }
                }
            }
            if message.mayEdit { ChatControlButton(title: "Edit") { show(.edit(message.id)) } }
            if visible {
                let pinned = message.details?.pinnedAt != nil
                ChatControlButton(title: pinned ? "Unpin" : "Pin") { perform { try await submit(.pin(message.id, !pinned)) } }
            }
            if message.mayForward { ChatControlButton(title: "Forward") { show(.forward([message.id])) } }
            ChatControlButton(title: "Delete") { show(.delete([message.id])) }
            ChatControlButton(title: "Select") { select(message); close() }
        }
        .disabled(busy)
    }

    private func react(_ message: Message, _ emoji: String) {
        let own = message.details?.reactions?.contains { $0.emoji == emoji && $0.mine } ?? false
        perform { try await submit(.react(message.id, emoji, !own)) }
    }
}

#if os(macOS)
/// The native secondary click opens the same custom message panel as the visible button.
struct MessageSecondaryClick: NSViewRepresentable {
    let action: () -> Void
    func makeNSView(context: Context) -> Monitor { Monitor() }
    func updateNSView(_ view: Monitor, context: Context) { view.action = action }

    final class Monitor: NSView {
        var action: (() -> Void)?
        private var token: Any?
        override func viewDidMoveToWindow() {
            if let token { NSEvent.removeMonitor(token); self.token = nil }
            guard window != nil else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
                guard let self, event.window == self.window,
                      self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                self.action?()
                return nil
            }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
#endif
