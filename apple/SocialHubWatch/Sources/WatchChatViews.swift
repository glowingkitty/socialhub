// Chats on the watch: frame 11 (list) and frame 12 (open chat with keyboard, sticker and
// microphone). Sending goes through the same paths as iOS (`WatchModel.send…`); the microphone
// uses the iOS hold model (`VoiceHold`): hold to record, release to send, slide left to cancel,
// slide up or tap to lock hands-free.
import AVFoundation
import SocialHubKit
import SwiftUI
import WatchKit

struct ChatsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let chats = model.chats
        ScrollView {
            LazyVStack(spacing: 10) {
                if chats.isEmpty && model.chatListLoading {
                    // Never "No chats yet." before a sync confirmed it (docs/specs/chat-list.md).
                    ProgressView(L10n.Watch.chatsLoading)
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted).padding(.top, 16)
                        .accessibilityIdentifier("watch-chats-loading")
                } else if chats.isEmpty {
                    Text(model.live != nil && !model.hasProfile
                         ? L10n.Watch.chatsEmptyGuest
                         : L10n.Watch.chatsEmpty)
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted).padding(.top, 16)
                }
                ForEach(chats) { chat in
                    NavigationLink(value: WatchRoute.chat(chat.id)) { ChatRow(chat: chat) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch-chat-\(chat.id)")
                }
            }
        }
        .scrollTicks()
        .task { await model.refresh() }
    }
}

struct ChatRow: View {
    @Environment(WatchModel.self) private var model
    let chat: Conversation
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                WatchAvatar(person: model.chatPerson(chat) ?? Person.placeholder(chat.title), size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text(chat.title).font(WatchFont.lexend(15, .bold)).lineLimit(1)
                    Text(ChatList.time(chat)).font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                }
                Spacer(minLength: 0)
                if chat.unread > 0 { Circle().fill(WatchColor.accent).frame(width: 9, height: 9).accessibilityLabel(L10n.Watch.a11yUnread) }
            }
            // A voice message shows its transcript ("🎤 0:07 · Hey, are we…"), also this
            // account's saved one (docs/specs/voice-transcription.md "Previews").
            Text(ChatList.preview(chat, name: { model.person($0)?.name ?? L10n.Watch.someone }, transcript: { message, index in
                model.transcripts[chat.id]?[TranscriptionLogic.key(message: message.id, index: index)]?.text
            }))
                .font(chat.messages.last?.details?.deleted == true ? .system(size: 14).italic() : WatchFont.lexend(14, .medium))
                .foregroundStyle(WatchColor.muted).lineLimit(3)
        }
        .foregroundStyle(WatchColor.ink)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 18)
        .accessibilityElement(children: .combine)
    }
}

struct ChatScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let id: String
    @State private var stickers = false
    @State private var recorder = WatchVoiceRecorder()

    var body: some View {
        let chat = model.conversation(id)
        ScrollView {
            LazyVStack(spacing: 6) {
                if chat?.enrolling == true || chat?.group?.pending == true {
                    Label(L10n.Watch.chatEnrolling,
                          systemImage: "hourglass")
                        .font(WatchFont.lexend(11, .medium)).foregroundStyle(WatchColor.muted)
                        .padding(8).watchCard()
                        .accessibilityIdentifier("watch-chat-enrolling")
                }
                // Started through your profile link (docs/specs/profile-links.md): the note only; the
                // two actions (share private profile, met in person) are on the phone or Mac.
                if let chat, chat.group == nil, chat.link == "received" {
                    Text(ProfileLinks.ChatTop.owner(chat.title))
                        .font(WatchFont.lexend(11, .medium)).foregroundStyle(WatchColor.muted)
                        .padding(8).watchCard()
                        .accessibilityIdentifier("watch-chat-link")
                }
                // How the chat is encrypted, from the core's `post_quantum` (EncryptionLabel; iPhone
                // ChatScreen). No upgrade hint here: the watch shows only the state.
                if model.live != nil, let chat, chat.request == nil {
                    let pq = chat.postQuantum == true
                    Label { Text(EncryptionLabel.sentence(.chat, postQuantum: pq)) } icon: { Image(systemName: "lock") }
                        .font(WatchFont.lexend(12)).foregroundStyle(WatchColor.muted)
                        .multilineTextAlignment(.center)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("watch-chat-encryption")
                        .accessibilityValue(EncryptionLabel.state(postQuantum: pq))
                }
                // "Sent" under the newest own message the server has (docs/specs/chat-sending.md).
                let shown = (chat?.messages ?? []).filter { $0.callSummary == nil && $0.messageSummary == nil && $0.callTranscript == nil }
                let lastSent = shown.last { $0.authorId == "me" && $0.system == nil && $0.call == nil
                    && ($0.upload == nil || $0.upload?.phase == .sent) }?.id
                ForEach(shown) { message in
                    MessageBubble(message: message, chatId: id, group: chat?.group != nil,
                                  sentLabel: message.id == lastSent ? chat.map { ChatReceiptsLogic.label($0, message) } ?? L10n.Watch.sent : nil)
                }
            }
            .padding(.bottom, 4)
        }
        .defaultScrollAnchor(.bottom)
        .ignoresSafeArea(.container, edges: [.top, .bottom])
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .backHeader(L10n.Common.chats, compact: true) { model.closeChat(); model.path.removeLast() }
        .onAppear { model.openChat(id) }
        .task { await model.loadTranscripts(id) }
        .onDisappear { model.closeChat() }
        .sheet(isPresented: $stickers) { StickerPicker { sticker in stickers = false; Task { await model.sendSticker(sticker, in: id) } } }
        .task(id: scenePhase) {
            guard model.live != nil else { return }
            while !Task.isCancelled && scenePhase == .active {
                try? await model.live?.readChat(id)
                model.mirrorLive()
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    /// The mic stays in place while recording (the hold must keep its view until release); the
    /// keyboard and sticker buttons make room for the timer.
    @ViewBuilder private var composer: some View {
        HStack(spacing: 4) {
            if recorder.recording {
                RecordingBar(recorder: recorder)
            } else {
                TextFieldLink(prompt: Text(L10n.Watch.messagePrompt)) {
                    composerIcon(Image(systemName: "keyboard.fill"))
                } onSubmit: { text in Task { await model.send(text, in: id) } }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Watch.a11yWriteMessage)
                .accessibilityIdentifier("watch-keyboard")
                Button { stickers = true } label: { composerIcon(Image(systemName: "face.smiling.inverse")) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Watch.a11ySendSticker)
                    .accessibilityIdentifier("watch-sticker")
            }
            MicButton(recorder: recorder) { upload in Task { await model.sendVoice(upload, in: id) } }
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
        .padding(.bottom, -4) // sits lower, into the bottom safe area (the watch's rounded corners leave room)
        .background(WatchColor.page.opacity(0.92))
    }

    /// One third of the row each, no gaps between the three buttons but a hairline.
    private func composerIcon(_ image: Image) -> some View {
        image.font(.system(size: 18, weight: .semibold))
            .foregroundStyle(WatchColor.ink)
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
            .background(Capsule().fill(WatchColor.surfaceStrong))
    }
}

struct MessageBubble: View {
    @Environment(WatchModel.self) private var model
    let message: Message
    let chatId: String
    let group: Bool
    /// Under the newest own message the server has: "Sent", "Delivered", "Read" (ChatReceipts.swift).
    var sentLabel: String? = nil

    @State private var confirmingDelete = false

    var body: some View {
        let mine = message.authorId == "me"
        if let call = message.call {
            CallLine(record: call, time: message.time)
        } else if let system = message.system {
            Text(GroupChats.systemText(system, authorId: message.authorId, name: { model.person($0)?.name ?? L10n.Watch.someone }))
                .font(WatchFont.small).foregroundStyle(WatchColor.muted).frame(maxWidth: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                if group, !mine {
                    // A group member's name opens their profile (iOS/web; guests: the guest card).
                    let author = model.person(message.authorId)
                    Button {
                        model.path.append(author.map(PersonLink.route) ?? .person(message.authorId))
                    } label: {
                        Text(author?.name ?? "").font(WatchFont.lexend(11, .bold)).foregroundStyle(WatchColor.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(GroupProfiles.openProfileLabel(author?.name ?? L10n.Watch.someone))
                    .accessibilityIdentifier("watch-message-author")
                }
                if let sticker = message.sticker {
                    StickerImage(sticker: sticker).frame(width: 78, height: 78)
                }
                let visual = (message.media ?? []).enumerated().filter { $0.element.kind == .image || $0.element.kind == .video }
                if !visual.isEmpty {
                    ChatMediaGrid(items: visual.map { ($0.offset, $0.element) }, message: message, chatId: chatId)
                }
                ForEach(ChatFilesLogic.entries(message), id: \.index) { entry in
                    if entry.item.kind == .audio {
                        VoiceBubble(item: entry.item, index: entry.index, message: message, chatId: chatId)
                        if let transcript = TranscriptLookup.transcript(message: message, index: entry.index, saved: model.transcripts[chatId] ?? [:]) {
                            WatchVoiceTranscript(text: transcript.text, rough: transcript.isRough)
                        }
                    } else {
                        Label(entry.item.filename ?? L10n.Watch.fileFallback, systemImage: "doc.fill").font(WatchFont.lexend(12, .medium)).lineLimit(1)
                    }
                }
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    if message.details?.deleted == true {
                        Text(message.details?.copiesDiffer == true ? L10n.Chats.copiesDiffer : L10n.Watch.messageDeleted)
                            .font(.system(size: 14).italic()).foregroundStyle(WatchColor.ink.opacity(0.75))
                    } else if let attachment = message.attachment {
                        Text(message.text.isEmpty ? L10n.Watch.fileLine(name: attachment) : L10n.Watch.textWithFile(text: message.text, name: attachment))
                            .font(WatchFont.lexend(14, .medium))
                    } else if message.sticker == nil, !message.text.isEmpty, SharedItems.messageShared(message) == nil {
                        // A shared item's link: the chip below shows it instead.
                        Text(message.text).font(WatchFont.lexend(14, .medium))
                    }
                    Spacer(minLength: 0)
                    Text(message.time).font(WatchFont.lexend(10, .medium)).foregroundStyle(WatchColor.muted)
                }
                // A shared post, event, space or project (docs/specs/chat-shared-items.md).
                if let shared = SharedItems.messageShared(message) {
                    SharedItemChip(item: shared)
                }
                // Spaces and events named with "@" (docs/specs/chat-mentions.md): tappable chips.
                ForEach(mentions) { mention in
                    Button {
                        model.path.append(mention.kind == .space ? .space(mention.id) : .event(mention.id))
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mention.kind == .space ? "house" : mention.kind == .project ? "paperplane" : "calendar")
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(WatchColor.accent)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(mention.name).font(WatchFont.lexend(12, .semibold)).lineLimit(1)
                                Text(ChatMentions.detail(mention)).font(WatchFont.lexend(10, .medium))
                                    .foregroundStyle(WatchColor.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(Capsule().fill(WatchColor.surface))
                    }
                    .buttonStyle(.plain)
                    .disabled(mention.kind == .project)
                    .accessibilityLabel(mention.kind == .project ? mention.name : mention.accessibilityOpenLabel)
                    .accessibilityIdentifier("watch-mention-\(mention.kind.rawValue)-\(mention.id)")
                }
            }
            .foregroundStyle(WatchColor.ink)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(mine ? WatchColor.accentSoft : WatchColor.surfaceStrong))
            .frame(maxWidth: 160, alignment: mine ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityElement(children: (group && !mine) || !mentions.isEmpty || SharedItems.messageShared(message) != nil
                                  ? .contain : .combine)
            .accessibilityIdentifier(message.sticker != nil ? "watch-message-sticker" : "watch-message")
            .onLongPressGesture {
                if mine && message.isUnsent { confirmingDelete = true }
            }
            .confirmationDialog(L10n.Watch.deleteMessagesTitle, isPresented: $confirmingDelete) {
                Button(L10n.Watch.deleteUnsent, role: .destructive) {
                    Task { await model.deletePending(message.id, in: chatId) }
                }
            }
            if mine, model.live != nil { status }
        }
    }

    /// "Sending…", "Sent" or "Not sent · Retry" under an own message (iOS MessageStatusLine).
    @ViewBuilder private var status: some View {
        let phase = message.upload?.phase
        if phase == .failed {
            Button { Task { await model.retrySend(message.id, in: chatId) } } label: {
                Text(L10n.Watch.notSentRetry).font(WatchFont.lexend(11, .bold)).foregroundStyle(WatchColor.accent)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityIdentifier("watch-message-retry")
        } else if phase == .sending || phase == .uploading || phase == .preparing {
            Text(L10n.Watch.sending).font(WatchFont.lexend(10, .medium)).foregroundStyle(WatchColor.muted)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier("watch-message-sending")
        } else if let sentLabel {
            Text(phase == .sent ? L10n.Watch.sent : sentLabel).font(WatchFont.lexend(10, .medium)).foregroundStyle(WatchColor.muted)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityIdentifier("watch-message-sent")
        }
    }

    private var mentions: [ChatMention] {
        guard message.details?.deleted != true, message.sticker == nil else { return [] }
        return ChatMentions.inText(message.text, message.details?.mentions ?? [])
    }
}

/// A shared post, event, space or project under the message (docs/specs/chat-shared-items.md; iOS
/// SharedPostCardView, MentionCard): mark or photo thumbnail, author or name, one line of text or
/// detail; "Not available" / "Post deleted" when so. Opens the post or item when it is here.
struct SharedItemChip: View {
    @Environment(WatchModel.self) private var model
    let item: SharedItem

    private enum Shown {
        case post(Post)
        case snapshot
        case gone(deleted: Bool)
        case gathering(ChatMention?)
    }

    private var shown: Shown {
        guard item.kind == .post else {
            let found: ChatMention? = switch item.kind {
            case .event: model.allEvents.first { $0.id == item.id }.map { ChatMentions.mention($0) }
            case .space: model.allSpaces.first { $0.id == item.id }.map { ChatMentions.mention($0) }
            default: nil
            }
            return .gathering(found ?? item.mention)
        }
        let post = model.post(item.id)
        let author = post.flatMap { model.person($0.authorId) }
        let own = post.map { $0.authorId == "me" || $0.authorId == model.state.me.id } ?? false
        // Accounts: the watch holds only some posts, so one it lacks shows the snapshot.
        if post == nil, model.live != nil { return item.hasSnapshot ? .snapshot : .gone(deleted: false) }
        switch SharedItems.demoState(item, post: post, author: author, own: own) {
        case .available(let post): return .post(post)
        case .deleted: return .gone(deleted: true)
        default: return .gone(deleted: false)
        }
    }

    var body: some View {
        switch shown {
        case .post(let post):
            Button { model.path.append(.comments(post.id)) } label: {
                row(mark: model.mediaPath(post), symbol: "text.bubble",
                    title: model.person(post.authorId)?.name ?? item.author ?? "", line: post.text)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Sharing.a11yOpenPost(name: model.person(post.authorId)?.name ?? item.author ?? ""))
            .accessibilityIdentifier("watch-shared-post-\(item.id)")
        case .snapshot:
            row(mark: nil, symbol: "text.bubble", title: item.author ?? "", line: item.text ?? "")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("watch-shared-post-\(item.id)")
        case .gone(let deleted):
            row(mark: nil, symbol: deleted ? "trash" : "lock", title: deleted ? L10n.Sharing.postDeleted : L10n.Sharing.unavailableShort,
                line: "", muted: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(deleted ? "watch-shared-post-deleted" : "watch-shared-post-unavailable")
        case .gathering(let mention):
            if let mention {
                Button {
                    model.path.append(mention.kind == .space ? .space(mention.id) : .event(mention.id))
                } label: {
                    row(mark: nil, symbol: mention.kind == .space ? "house" : mention.kind == .project ? "paperplane" : "calendar",
                        title: mention.name, line: ChatMentions.detail(mention))
                }
                .buttonStyle(.plain)
                .disabled(mention.kind == .project)
                .accessibilityLabel(mention.kind == .project ? mention.name : mention.accessibilityOpenLabel)
                .accessibilityIdentifier("watch-shared-\(mention.kind.rawValue)-\(mention.id)")
            }
        }
    }

    private func row(mark: String?, symbol: String, title: String, line: String, muted: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let mark, WatchPhoto.canShow(mark, model: model) {
                WatchPhoto(path: mark, name: item.id, initials: false)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(muted ? WatchColor.muted : WatchColor.accent)
                    .frame(width: 18)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(WatchFont.lexend(12, .semibold)).lineLimit(1)
                    .foregroundStyle(muted ? WatchColor.muted : WatchColor.ink)
                if !line.isEmpty {
                    Text(line.replacingOccurrences(of: "\n", with: " ")).font(WatchFont.lexend(10, .medium))
                        .foregroundStyle(WatchColor.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchColor.surface))
    }
}

struct StickerImage: View {
    let sticker: MessageSticker
    var body: some View {
        if !WatchMedia.off, let asset = AssetName.forWebPath(sticker.src), WatchMedia.hasAsset(asset) {
            Image(asset).resizable().scaledToFit().accessibilityLabel(sticker.alt)
        } else if let id = WatchStickerTile.catalogID(sticker.src) {
            WatchStickerTile(id: id)
                .accessibilityElement()
                .accessibilityLabel(sticker.alt)
                .accessibilityAddTraits(.isImage)
        } else {
            Text(sticker.alt).font(WatchFont.small).padding(6).background(Circle().fill(WatchColor.surface))
        }
    }
}

/// The media-off stand-in for a catalog sticker drawing (docs/specs/media-placeholders.md, iOS
/// `DemoSticker`, web `media.ts`): a rounded tile in a palette colour with a white shape, both
/// picked from the hash of `sticker/<pack>/<name>`.
struct WatchStickerTile: View {
    let id: String

    /// "pack/name" from "/stickers/pack/name.svg" or "media:sticker/pack/name".
    static func catalogID(_ src: String) -> String? {
        if src.hasPrefix("media:sticker/") { return String(src.dropFirst("media:sticker/".count)) } // i18n-ignore: path
        guard src.hasPrefix("/stickers/"), src.hasSuffix(".svg") else { return nil } // i18n-ignore: path
        return String(src.dropFirst("/stickers/".count).dropLast(".svg".count)) // i18n-ignore: path
    }

    var body: some View {
        let hash = DemoMedia.hash("sticker/\(id)") // i18n-ignore: hash input
        Canvas { context, size in
            var ink = context
            ink.scaleBy(x: size.width / 160, y: size.height / 160)
            let tile = Path(roundedRect: CGRect(x: 8, y: 8, width: 144, height: 144), cornerRadius: 32)
            ink.fill(tile, with: .color(.hex(DemoMedia.palette[Int(hash % 8)])))
            let paint = GraphicsContext.Shading.color(.white.opacity(0.9))
            switch (hash >> 16) % 4 {
            case 0:
                ink.fill(Path(ellipseIn: CGRect(x: 44, y: 44, width: 72, height: 72)), with: paint)
            case 1, 2:
                let points = (hash >> 16) % 4 == 1
                    ? [CGPoint(x: 80, y: 42), CGPoint(x: 118, y: 110), CGPoint(x: 42, y: 110)]
                    : [CGPoint(x: 80, y: 40), CGPoint(x: 120, y: 80), CGPoint(x: 80, y: 120), CGPoint(x: 40, y: 80)]
                var glyph = Path()
                glyph.addLines(points)
                glyph.closeSubpath()
                ink.fill(glyph, with: paint)
            default:
                ink.stroke(Path(ellipseIn: CGRect(x: 46, y: 46, width: 68, height: 68)), with: paint, lineWidth: 14)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The sticker packs (the same catalog as iOS).
struct StickerPicker: View {
    let pick: (MessageSticker) -> Void
    var body: some View {
        ScrollView {
            ForEach(StickerCatalog.packs) { pack in
                VStack(alignment: .leading, spacing: 4) {
                    Text(pack.title).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 6)], spacing: 6) {
                        ForEach(pack.stickers) { sticker in
                            Button { pick(sticker) } label: { StickerImage(sticker: sticker).frame(width: 48, height: 48) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(sticker.alt)
                                .accessibilityIdentifier("watch-sticker-\(sticker.id)")
                        }
                    }
                }
            }
        }
    }
}

// MARK: Calls, photos and videos

/// A call's history line (iOS `CallLineView`): phone or video icon, "Voice call · Outgoing ·
/// 4 min 12 s", "Missed video call", "Voice call cancelled" …, and the time; on your side for
/// calls you made.
struct CallLine: View {
    let record: CallRecord
    let time: String
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: record.media == "video" ? "video.fill" : "phone.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(record.missed ? WatchColor.accent : WatchColor.ink)
                .frame(width: 26, height: 26)
                .background(Circle().fill(WatchColor.surface))
            VStack(alignment: .leading, spacing: 1) {
                Text(CallText.line(record)).font(WatchFont.lexend(12, .semibold)).foregroundStyle(record.missed ? WatchColor.accent : WatchColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(CallText.detail(record, time: time)).font(WatchFont.lexend(10, .medium)).foregroundStyle(WatchColor.muted)
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchColor.surfaceStrong))
        .frame(maxWidth: 170, alignment: record.outgoing ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: record.outgoing ? .trailing : .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("watch-call-line")
    }
}

/// Photos and videos in a message: thumbnails (one, or a 2-column grid), a play badge on
/// videos; a tap opens them full screen (videos play).
struct ChatMediaGrid: View {
    @Environment(WatchModel.self) private var model
    let items: [(Int, ChatMedia)]
    let message: Message
    let chatId: String
    @State private var open: Int?

    var body: some View {
        let single = items.count == 1
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: single ? 1 : 2), spacing: 3) {
            ForEach(items, id: \.0) { index, item in
                Button { open = index } label: {
                    ChatThumb(path: model.chatMediaPath(chatId: chatId, message: message, index: index, part: .thumb))
                        .aspectRatio(single ? CGFloat(max(0.5, min(2, Double(item.width) / Double(max(1, item.height))))) : 1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            if item.kind == .video {
                                Image(systemName: "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                    .padding(8).background(Circle().fill(.black.opacity(0.55)))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.kind == .video ? L10n.Watch.a11yVideo : L10n.Watch.a11yPhoto)
                .accessibilityIdentifier("watch-chat-media-\(message.id)-\(index)")
            }
        }
        .frame(width: 140)
        .fullScreenCover(item: Binding(get: { open.map(MediaIndex.init) }, set: { open = $0?.id })) { selection in
            ChatMediaViewer(message: message, chatId: chatId, index: selection.id)
        }
    }
}

/// A chat picture's small copy: a neutral photo tile while it loads, and a tap-to-retry note when it
/// could not be fetched (never a lasting gradient that looks like a picture).
struct ChatThumb: View {
    @Environment(WatchModel.self) private var model
    let path: String?
    var body: some View {
        ZStack {
            WatchPhoto(path: path, name: "", initials: false, placeholderClear: true)
            if let path, model.imageData[path] == nil {
                ZStack {
                    WatchColor.surfaceStrong
                    if model.imageFailed.contains(path) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold)).foregroundStyle(WatchColor.muted)
                    } else {
                        ProgressView()
                    }
                }
                .onTapGesture { if model.imageFailed.contains(path) { Task { await model.loadImage(path, retry: true) } } }
            }
        }
    }
}

private struct MediaIndex: Identifiable { let id: Int }

/// Full screen: the photo, or the video playing with sound; ‹ closes.
struct ChatMediaViewer: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let message: Message
    let chatId: String
    let index: Int
    @State private var videoURL: URL?

    var body: some View {
        let item = (message.media ?? []).indices.contains(index) ? message.media?[index] : nil
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if item?.kind == .video {
                    if let videoURL {
                        LoopingVideo(url: videoURL, muted: false, poster: nil, playing: true)
                    } else {
                        ProgressView()
                    }
                } else {
                    // The small copy shows at once; the full size replaces it when it has arrived.
                    ZStack {
                        WatchPhoto(path: model.chatMediaPath(chatId: chatId, message: message, index: index, part: .thumb), name: "", initials: false)
                        WatchPhoto(path: model.chatMediaPath(chatId: chatId, message: message, index: index, part: .full), name: "", initials: false, placeholderClear: true)
                    }
                    .aspectRatio(contentMode: .fit)
                }
            }
            .ignoresSafeArea()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left.circle.fill").font(.system(size: 18, weight: .semibold))
                            .symbolRenderingMode(.palette).foregroundStyle(Color.black, Color.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Common.close)
                    .accessibilityIdentifier("watch-chat-media-close")
                }
            }
        }
        .task { if item?.kind == .video { videoURL = await model.chatVideoURL(chatId: chatId, message: message, index: index) } }
        // The decrypted copy goes when the viewer closes (left-overs: the launch sweep).
        .onDisappear { model.removeChatVideoCopy(videoURL) }
        .accessibilityIdentifier("watch-chat-media-viewer")
    }
}

// MARK: Voice

/// A voice message: play, the waveform and the length. Demo files play from this watch; live
/// ones are fetched and decrypted through the core.
struct VoiceBubble: View {
    @Environment(WatchModel.self) private var model
    let item: ChatMedia
    let index: Int
    let message: Message
    let chatId: String
    @State private var player: AVAudioPlayer?
    @State private var playing = false

    var body: some View {
        HStack(spacing: 6) {
            Button { Task { await toggle() } } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .bold))
                    .frame(width: 28, height: 28).background(Circle().fill(WatchColor.accent)).foregroundStyle(WatchColor.inverse)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? L10n.Watch.a11yPauseVoice : L10n.Watch.a11yPlayVoice)
            Canvas { context, size in
                let count = max(8, Int(size.width / 3))
                let bars = ChatFilesLogic.fit(item.waveform ?? Array(repeating: 60, count: count), count: count)
                let step = size.width / CGFloat(max(1, bars.count))
                for (i, bar) in bars.enumerated() {
                    let height = max(2, size.height * (0.12 + 0.88 * CGFloat(bar) / 255))
                    let rect = CGRect(x: CGFloat(i) * step, y: (size.height - height) / 2, width: max(1, step - 1), height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(WatchColor.ink.opacity(0.8)))
                }
            }
            .frame(height: 22)
            Text(ChatMediaLogic.clock(max(item.duration ?? 0, player?.duration ?? 0))).font(WatchFont.lexend(10, .medium)).monospacedDigit()
        }
        .frame(minWidth: 120)
        .accessibilityIdentifier("watch-voice-\(message.id)-\(index)")
    }

    private func toggle() async {
        if playing { player?.pause(); playing = false; return }
        if player == nil, let data = await audio() {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            player = try? AVAudioPlayer(data: data)
            if player == nil, !data.isEmpty { model.notice = L10n.Watch.voiceCantPlay }
        }
        playing = player?.play() ?? false
        if playing {
            Task {
                while playing, let player, player.isPlaying { try? await Task.sleep(for: .milliseconds(250)) }
                playing = false
            }
        }
    }

    private func audio() async -> Data? {
        if let path = item.local?["full"] ?? item.local?.values.first, let data = try? Data(contentsOf: URL(fileURLWithPath: path)) { return data }
        if let name = item.stored?["full"] {
            let url = URL.temporaryDirectory.appendingPathComponent("watch-chat-media").appendingPathComponent(name)
            if let data = try? Data(contentsOf: url) { return data }
        }
        return try? await model.live?.chatMedia(chatId, message: message.id, index: index, part: .full)
    }
}

/// Records AAC to a temporary file with a level meter for the waveform (iOS VoiceRecorder).
@MainActor
@Observable
final class WatchVoiceRecorder {
    private(set) var recording = false
    private(set) var locked = false
    private(set) var elapsed: Double = 0
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var levels: [Float] = []
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var started = Date()

    /// Why the last start failed (shown as a notice), nil when it worked.
    private(set) var failure: String?

    /// Microphone access: true when granted; asks once (the system prompt) when undecided.
    static func permission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .denied: false
        default: await AVAudioApplication.requestRecordPermission()
        }
    }

    static var permissionDecided: Bool { AVAudioApplication.shared.recordPermission != .undetermined }

    func start() async -> Bool {
        failure = nil
        if WatchModel.testing {
            // UI tests: a short silent recording stands in for the microphone.
            levels = []; started = Date(); elapsed = 0; recording = true; locked = false
            fake = true
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let self else { return }
                    self.levels.append(Float.random(in: 0.1...0.8))
                    self.elapsed = Date().timeIntervalSince(self.started)
                }
            }
            return true
        }
        guard await Self.permission() else {
            failure = L10n.Watch.micDenied
            return false
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)
            let url = URL.temporaryDirectory.appendingPathComponent("watch-voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100.0,
                                           AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord(), recorder.record() else {
                failure = L10n.Watch.recordFailed
                return false
            }
            self.recorder = recorder
        } catch {
            failure = L10n.Watch.recordFailed
            return false
        }
        levels = []
        started = Date()
        elapsed = 0
        recording = true
        locked = false
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let recorder = self.recorder else { return }
                recorder.updateMeters()
                self.levels.append(pow(10, recorder.averagePower(forChannel: 0) / 20))
                self.elapsed = Date().timeIntervalSince(self.started)
            }
        }
        return true
    }

    @ObservationIgnored private var fake = false

    func lock() { locked = true }

    func stop() async -> ChatFileUpload? {
        ticker?.cancel()
        if fake {
            fake = false; recording = false; locked = false
            let duration = max(1, elapsed)
            return ChatFileUpload(kind: .audio, data: Data(count: 2_048), filename: "voice-message.m4a", mime: "audio/mp4",
                                  duration: duration, waveform: ChatFilesLogic.waveform(levels))
        }
        guard let recorder else { recording = false; return nil }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        recording = false
        locked = false
        try? AVAudioSession.sharedInstance().setActive(false)
        guard let data = try? Data(contentsOf: recorder.url) else { return nil }
        try? FileManager.default.removeItem(at: recorder.url)
        return ChatFileUpload(kind: .audio, data: data, filename: "voice-message.m4a", mime: "audio/mp4",
                              duration: duration, waveform: ChatFilesLogic.waveform(levels))
    }

    func cancel() {
        ticker?.cancel()
        fake = false
        recorder?.stop()
        if let url = recorder?.url { try? FileManager.default.removeItem(at: url) }
        recorder = nil
        recording = false
        locked = false
        try? AVAudioSession.sharedInstance().setActive(false)
    }
}

/// Press and hold to record, release to send (iOS `VoiceHold`): slide left to cancel, up to lock
/// (then tap to send, the bin discards). A short tap also starts hands-free. The first press asks for the
/// microphone instead of recording, so the system prompt never cuts a hold short.
struct MicButton: View {
    @Environment(WatchModel.self) private var model
    let recorder: WatchVoiceRecorder
    let send: (ChatFileUpload) -> Void
    @State private var pressedAt: Date?
    @State private var starting: Task<Bool, Never>?
    @State private var cancelled = false
    @State private var lockRequested = false
    @AppStorage("voice-tap-hint-seen") private var hintSeen = false

    var body: some View {
        let locked = recorder.recording && recorder.locked
        Image(systemName: locked ? "arrow.up" : "mic.fill")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(recorder.recording ? WatchColor.inverse : WatchColor.ink)
            .frame(minWidth: 46, maxWidth: recorder.recording ? 46 : .infinity, minHeight: 36, maxHeight: 36)
            .background(Capsule().fill(recorder.recording ? WatchColor.accent : WatchColor.surfaceStrong))
            .scaleEffect(recorder.recording && !locked ? 1.12 : 1)
            .animation(.easeOut(duration: 0.15), value: recorder.recording)
            .contentShape(Capsule())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { value in
                        if locked { return }
                        if pressedAt == nil {
                            pressedAt = Date()
                            cancelled = false
                            lockRequested = false
                            guard WatchVoiceRecorder.permissionDecided || WatchModel.testing else {
                                Task { if !(await WatchVoiceRecorder.permission()) { model.notice = L10n.Watch.micAllow } }
                                cancelled = true
                                return
                            }
                            WKInterfaceDevice.current().play(.start)
                            starting = Task { await recorder.start() }
                        }
                        guard !cancelled, !lockRequested else { return }
                        switch VoiceHold.outcome(dx: value.translation.width, dy: value.translation.height) {
                        case .cancel:
                            cancelled = true
                            Task { _ = await starting?.value; recorder.cancel(); WKInterfaceDevice.current().play(.failure) }
                        case .lock:
                            lockRequested = true
                            if recorder.recording { recorder.lock() }
                            WKInterfaceDevice.current().play(.click)
                        case nil: break
                        }
                    }
                    .onEnded { _ in
                        guard let pressed = pressedAt else {
                            if locked { finish() }
                            return
                        }
                        pressedAt = nil
                        let task = starting
                        starting = nil
                        if cancelled { return }
                        let handsFree = lockRequested || VoiceHold.isTap(held: Date().timeIntervalSince(pressed))
                        Task {
                            let ok = await task?.value ?? false
                            guard ok else { if let failure = recorder.failure { model.notice = failure }; return }
                            if !hintSeen {
                                hintSeen = true
                                model.notice = L10n.Chats.holdToRecord
                            }
                            if handsFree {
                                recorder.lock()
                                return
                            }
                            finish()
                        }
                    }
            )
            .accessibilityLabel(locked ? L10n.Watch.a11ySendVoice : L10n.Watch.a11yVoiceMessage)
            .accessibilityHint(L10n.Chats.holdToRecord)
            .accessibilityIdentifier("watch-mic")
            .accessibilityAction(named: L10n.Watch.actionRecord) { Task { if await recorder.start() { recorder.lock() } else if let f = recorder.failure { model.notice = f } } }
    }

    private func finish() {
        Task {
            if let upload = await recorder.stop() {
                WKInterfaceDevice.current().play(.success)
                send(upload)
            }
        }
    }
}

/// While recording: the red dot, the timer and how to cancel or lock; locked, a bin to discard
/// (the mic beside it turns into Send).
struct RecordingBar: View {
    let recorder: WatchVoiceRecorder
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.red).frame(width: 8, height: 8)
            Text(VoiceSessionLogic.timerText(elapsed: recorder.elapsed).text).font(WatchFont.lexend(13, .semibold)).monospacedDigit()
            Spacer(minLength: 0)
            if recorder.locked {
                Button { recorder.cancel() } label: { Image(systemName: "trash.fill").frame(width: 30, height: 30) }
                    .buttonStyle(.plain).accessibilityLabel(L10n.Watch.a11yDiscard)
                    .accessibilityIdentifier("watch-recording-discard")
            } else {
                Text(L10n.Watch.recordingHint).font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(WatchColor.ink)
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(Capsule().fill(WatchColor.surfaceStrong))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-recording")
    }
}

// MARK: New chat (+ on Chats)

/// "+" on Chats (the same chooser as web and iOS): New group at the top, then the people you're
/// connected with, the ones you met most recently and haven't talked to (or not for a long
/// while) first, the ones you chat with regularly last (`model.chatCandidates`). Search by name
/// or username.
struct NewChatScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var search = ""

    var body: some View {
        let people = model.chatCandidates(search: search)
        ScrollView {
            VStack(spacing: 8) {
                if model.canCreateGroups {
                    NavigationLink(value: WatchRoute.newGroup) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.2.fill").font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(WatchColor.accent)
                                .frame(width: 32, height: 32).background(Circle().fill(WatchColor.page))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L10n.Watch.newGroup).font(WatchFont.name)
                                Text(L10n.Watch.newGroupHint).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(WatchColor.ink).padding(8).watchCard(WatchColor.accentSoft)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-new-group")
                }
                SearchField(prompt: L10n.Watch.searchYourPeople, text: $search, identifier: "watch-new-chat-search")
                if people.isEmpty {
                    Text(search.isEmpty ? L10n.Watch.connectFirst : L10n.Watch.noPeopleMatch)
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                ForEach(people) { person in
                    Button {
                        Task { if let id = await model.startChat(with: person.id) { model.path = [.chat(id)] } }
                    } label: {
                        PersonPickRow(person: person, selected: nil)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-new-chat-\(person.id)")
                }
            }
        }
        .backHeader(L10n.Common.chats)
    }
}

/// Text input on the watch: the dictation / keyboard sheet behind a search-looking field.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    let identifier: String
    var body: some View {
        TextFieldLink(prompt: Text(prompt)) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                Text(text.isEmpty ? prompt : text).lineLimit(1)
                Spacer(minLength: 0)
                if !text.isEmpty {
                    Image(systemName: "xmark.circle.fill").onTapGesture { text = "" }.accessibilityLabel(L10n.Watch.a11yClearSearch)
                }
            }
            .font(WatchFont.body).foregroundStyle(text.isEmpty ? WatchColor.muted : WatchColor.ink)
            .padding(.horizontal, 10).frame(minHeight: 38).watchCard()
        } onSubmit: { text = $0 }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

struct PersonPickRow: View {
    let person: Person
    let selected: Bool?
    var body: some View {
        HStack(spacing: 8) {
            WatchAvatar(person: person, size: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(DisplayName.privateName(person)).font(WatchFont.name).lineLimit(1)
                if !person.handle.isEmpty {
                    Text("@" + person.handle.trimmingCharacters(in: CharacterSet(charactersIn: "@")))
                        .font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let selected {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? WatchColor.accent : WatchColor.muted)
            }
        }
        .foregroundStyle(WatchColor.ink).padding(8).watchCard(selected == true ? WatchColor.accentSoft : WatchColor.surface)
    }
}

/// New group on the watch (iOS NewGroupSheet): the name first, then who to invite (search,
/// the people you met), Create. The photo can be added later on the phone.
struct NewGroupScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var name = ""
    @State private var search = ""
    @State private var picked: [String] = []
    @State private var creating = false

    var body: some View {
        let people = model.groupCandidates(search: search)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Watch.newGroup).font(WatchFont.lexend(17, .bold)).foregroundStyle(WatchColor.ink)
                TextFieldLink(prompt: Text(L10n.Watch.groupName)) {
                    Text(name.isEmpty ? L10n.Watch.groupName : name).font(WatchFont.body)
                        .foregroundStyle(name.isEmpty ? WatchColor.muted : WatchColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).padding(.horizontal, 10).watchCard()
                } onSubmit: { name = String($0.prefix(GroupChats.nameMax)) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch-group-name")
                Text(L10n.Watch.invitePeople).font(WatchFont.lexend(12, .bold)).foregroundStyle(WatchColor.muted)
                SearchField(prompt: L10n.Watch.searchYourPeople, text: $search, identifier: "watch-group-search")
                ForEach(people) { person in
                    Button {
                        if let index = picked.firstIndex(of: person.id) { picked.remove(at: index) } else { picked.append(person.id) }
                    } label: { PersonPickRow(person: person, selected: picked.contains(person.id)) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-group-pick-\(person.id)")
                }
                PrimaryButton(title: creating ? L10n.Watch.creating : L10n.Watch.createGroup, filled: true, identifier: "watch-group-create") {
                    Task { await create() }
                }
                .disabled(creating || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
        }
        .backHeader(L10n.Watch.newChat)
    }

    private func create() async {
        creating = true
        defer { creating = false }
        if let id = await model.createGroup(name: name.trimmingCharacters(in: .whitespaces), personIds: picked) {
            model.path = [.chat(id)]
        }
    }
}

// MARK: Search (all sections)

struct SearchScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let query = model.searches[.search] ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                TextFieldLink(prompt: Text(L10n.Watch.searchSocialHub)) {
                    Label(query.isEmpty ? L10n.Watch.searchSocialHub : query, systemImage: "magnifyingglass")
                        .font(WatchFont.body).foregroundStyle(WatchColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading).padding(.horizontal, 12)
                        .background(Capsule().fill(WatchColor.surfaceStrong))
                } onSubmit: { model.searches[.search] = $0 }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch-search-field")
                let hits = model.search(query)
                if !query.isEmpty, hits.isEmpty {
                    Text(L10n.Watch.nothingFound(query: query)).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                ForEach(hits) { hit in
                    NavigationLink(value: route(hit)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hit.kind.rawValue.capitalized).font(WatchFont.lexend(10, .bold)).foregroundStyle(WatchColor.accent)
                            Text(hit.title).font(WatchFont.name).lineLimit(1)
                            if !hit.detail.isEmpty { Text(hit.detail).font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(2) }
                        }
                        .foregroundStyle(WatchColor.ink).frame(maxWidth: .infinity, alignment: .leading).padding(8).watchCard()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func route(_ hit: WatchModel.SearchHit) -> WatchRoute {
        switch hit.kind {
        case .person: model.person(hit.id).map(PersonLink.route) ?? .person(hit.id)
        case .post: .comments(hit.id)
        case .event: .event(hit.id)
        case .space: .space(hit.id)
        case .chat: .chat(hit.id)
        }
    }
}


/// A voice message's transcript on the Watch: the first two lines, "Show more" when it is longer
/// (Marco, 7 Dec 2026; app `VoiceMessageView.transcript`, web `Transcript` in ChatFiles.tsx).
struct WatchVoiceTranscript: View {
    let text: String
    /// Made in a browser (docs/specs/voice-transcription.md "Web"): marked like on the phone.
    var rough = false
    @State private var showAll = false
    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 2) {
            Text(trimmed).font(WatchFont.lexend(12, .medium)).foregroundStyle(WatchColor.muted)
                .lineLimit(showAll ? nil : 2).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                .overlay(alignment: .topLeading) {
                    Text(trimmed).font(WatchFont.lexend(12, .medium)).fixedSize(horizontal: false, vertical: true).hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                        .accessibilityHidden(true)
                }
                .accessibilityIdentifier("watch-voice-transcript")
            if showAll || fullHeight > shownHeight + 1 {
                Button(showAll ? L10n.Common.showLess : L10n.Common.showMore) { showAll.toggle() }
                    .buttonStyle(.plain)
                    .font(WatchFont.lexend(12, .bold)).foregroundStyle(WatchColor.accent)
                    .accessibilityIdentifier("watch-voice-transcript-more")
            }
            if rough {
                Text(VoiceTranscript.roughLabel).font(WatchFont.lexend(10)).italic().foregroundStyle(WatchColor.muted)
                    .accessibilityIdentifier("watch-voice-transcript-rough")
            }
        }
    }
}
