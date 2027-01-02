// Chats actions: open (and read) a conversation, send text or a sticker, start a new chat,
// and the chat list actions (unread, pin, remind, archive, delete, mute).
// State changes go through `state`, which the app model persists.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (select, send, choose, act,
// setReminder, delete/mute dialogs), frontend/src/lib/demo.ts (startChat)
import SwiftUI
import SocialHubKit

struct NotificationChatPresentation {
    let id = UUID()
    let destination: NotificationChatDestination
    var preview: NotificationPreview?
    var loading: Bool
}

extension AppModel {
    func conversation(_ id: String) -> Conversation? {
        guard let chat = state.conversations.first(where: { $0.id == id }) else { return nil }
        return guest.live?.applyingPendingReactions(to: chat) ?? chat
    }

    /// The first other person of a conversation (chat header and profile link).
    func chatPartner(_ conversation: Conversation) -> Person? {
        // Just scanned: the name and picture their code shared.
        if conversation.request?.scan == true, let id = conversation.personIds.first,
           let contact = PrivateMessengers.record(for: id, in: state.contacts) { return ContactBook.person(contact) }
        if let person = conversationPartner(conversation) { return person }
        // Connected a moment ago, not in People yet: what their code shared, so the picture doesn't disappear.
        return conversation.personIds.count == 1
            ? PrivateMessengers.record(for: conversation.personIds[0], in: state.contacts).map(ContactBook.person) : nil
    }

    private func conversationPartner(_ conversation: Conversation) -> Person? {
        conversation.personIds.first.flatMap { person($0) }
    }

    /// Rough last seen (docs/specs/last-seen.md): the live account's switch, else the demo's.
    var lastSeenEnabled: Bool { guest.live?.lastSeenEnabled ?? demoLastSeenEnabled }

    /// "Active today" … under a person's name on their profile, or nil (LastSeenLogic.label).
    func lastSeenLine(_ person: Person?) -> String? {
        guard let person, !isFiller(person: person) else { return nil }
        return LastSeenLogic.label(person, enabled: lastSeenEnabled)
    }

    /// The chat header's line: one-to-one chats with someone met in person only.
    func chatLastSeen(_ conversation: Conversation) -> String? {
        if conversation.request?.scan == true { return L10n.Chats.justMet }
        let partner = chatPartner(conversation)
        if let partner, isFiller(person: partner) { return nil }
        return LastSeenLogic.chatLabel(conversation, partner: partner, enabled: lastSeenEnabled)
    }

    /// Opens a conversation as a detail page. With a page already open (context pane on wide
    /// screens) the pane switches to this chat instead of stacking pages.
    func openChat(_ id: String) {
        if id == LongChatBenchmark.chatID { LongChatBenchmark.shared.begin() }
        if topRoute != nil, section == .chats {
            show(.chat(id))
        } else {
            push(.chat(id))
        }
    }

    func openNotificationChat(_ destination: NotificationChatDestination, preview: NotificationPreview?) {
        let live = guest.live
        let presentation = NotificationChatPresentation(destination: destination, preview: preview, loading: live != nil)
        dismissPresentations()
        notificationChat = presentation
        if section != .chats { select(.chats) }
        show(.chat(destination.chat))
        guard let live else { return }
        // Also for the chat already on screen: its read boundary is taken again.
        live.openChatId = nil
        live.openChatId = destination.chat
        Task {
            defer {
                if notificationChat?.id == presentation.id { notificationChat?.loading = false }
            }
            do {
                let loaded = try await live.readNotificationChat(destination.chat, message: destination.messageId,
                                                                  title: preview?.group ?? preview?.from)
                if loaded, notificationChat?.id == presentation.id { clearNotificationPreview(destination) }
            } catch let error as CoreError where error.raw.hasPrefix("403") || error.raw.hasPrefix("404") {
                if notificationChat?.id == presentation.id { clearNotificationPreview(destination) }
            } catch {
                // Keep the preview during a network failure. The open chat still syncs on each poll.
            }
        }
    }

    func installNotificationTapFixture() {
        guard let destination = NotificationChatDestination(payload: AlertPushes.fixturePayload),
              let messageId = destination.messageId,
              var chat = state.conversations.first else { return }
        chat.id = destination.chat
        chat.title = "Notification test channel" // i18n-ignore: UI test fixture
        chat.community = ChatCommunity(id: chat.id, title: "Notification test community") // i18n-ignore: UI test fixture
        let author = chat.personIds.first ?? ""
        // Unread from message 6 on; the push is about a later one.
        chat.messages = (0..<40).map { index in
            Message(id: index == 30 ? messageId : "notification-fixture-\(index)",
                    authorId: author, text: index == 6 ? "The first unread message" : "Message \(index)", // i18n-ignore: UI test fixture
                    time: "")
        }
        chat.unread = 34
        state.conversations.append(chat)
    }

    private func clearNotificationPreview(_ destination: NotificationChatDestination) {
        notificationChat?.preview = nil
        #if os(iOS)
        if let directory = NotificationPreviewCache.sharedDirectory, let key = NotificationKeychain.load() {
            NotificationPreviewCache(directory: directory, notificationKey: key).remove(destination)
        }
        #endif
    }

    /// Where you met the chat's person (SocialHubKit `ChatMet`): your private record linked to their
    /// profile, else the person's meeting place; read on this device only.
    func chatMet(_ chat: Conversation) -> String? {
        ChatMet.place(chat, people: state.people, contacts: state.contacts)
    }

    func markChatRead(_ id: String) {
        state.markRead(id)
        NotificationSync.shared.run(self)
    }

    func animateOutgoingMessage(_ id: String) {
        let now = Date()
        outgoingMessageAnimations = outgoingMessageAnimations.filter { $0.value > now }
        outgoingMessageAnimations[id] = now.addingTimeInterval(2)
    }

    func takeOutgoingMessageAnimation(_ id: String) -> Bool {
        guard let expiry = outgoingMessageAnimations.removeValue(forKey: id) else { return false }
        return expiry > Date()
    }

    func sendChatMessage(_ text: String, in conversationId: String, replyTo: String? = nil, linkPreview: ChatLinkPreview? = nil,
                         mentions: [ChatMention] = [], pictureReply: PictureReply? = nil, place: ChatPlace? = nil) {
        // System suggestions for this contact (AppModel+ContactActions.swift; never the text).
        donateContactInteraction(chatId: conversationId)
        donateGroupInteraction(chatId: conversationId)
        if guest.isLive {
            sendLive(text, in: conversationId, replyTo: replyTo, linkPreview: linkPreview, mentions: mentions,
                     pictureReply: pictureReply, place: place)
            return
        }
        var message = ChatMessages.make(text: text)
        animateOutgoingMessage(message.id)
        var details = ChatMessageDetails()
        details.replyTo = replyTo
        details.linkPreview = linkPreview
        details.mentions = mentions.isEmpty ? nil : mentions
        // A reply to a profile picture (docs/specs/profile-picture-history.md).
        details.pictureReply = pictureReply
        details.place = place
        details.sequence = Int(Date().timeIntervalSince1970 * 1000)
        message.details = details
        state.sendMessage(message, to: conversationId)
    }

    func recentShareChats(audience: ItemAudience, authorId: String?, own: Bool) -> [Conversation] {
        guard !guest.active else { return [] }
        return ShareRecipients.eligible(state.conversations, audience: audience, own: own,
                                        author: authorId.flatMap { person($0) }, people: shownPeople,
                                        fixtureConnections: fixtures.fixtureConnections ?? [])
    }

    /// Shares a post, event, space or project: its link as the text and (docs/specs/chat-shared-items.md)
    /// the reference with the sender's snapshot inside the encrypted message.
    func sendSharedReference(_ url: URL, shared: SharedItem? = nil, to conversationIDs: [String]) async -> [String] {
        if let live = guest.live, live.isSignedIn {
            var failed: [String] = []
            for id in conversationIDs {
                do { try await live.send(url.absoluteString, in: id, shared: shared) }
                catch { failed.append(id) }
            }
            mirrorLive()
            return failed
        }
        let sentAt = Date()
        var updated = state
        for id in conversationIDs {
            var message = ChatMessages.make(text: url.absoluteString, at: sentAt)
            if let shared {
                var details = ChatMessageDetails()
                details.shared = shared
                details.sequence = Int(sentAt.timeIntervalSince1970 * 1000)
                message.details = details
            }
            updated.sendMessage(message, to: id)
        }
        state = updated
        return []
    }

    // MARK: Shared posts (docs/specs/chat-shared-items.md; web shared-items.ts `useSharedPost`)

    /// The card state of a shared post: the demo looks the post up on this device with the feed's
    /// audience rule; accounts use the core's last answer (loading until it comes).
    func sharedPostState(_ item: SharedItem) -> SharedPostState {
        guard guest.isLive else {
            let post = postById(item.id)
            let author = post.flatMap { person($0.authorId) }
            return SharedItems.demoState(item, post: post, author: author,
                                         own: post.map { $0.authorId == state.me.id || $0.authorId == "me" } ?? false)
        }
        return sharedPostStates[item.id] ?? .loading
    }

    /// Asks the core for the shared post again (each time a card appears, so edits and deletions
    /// show at once). A network error keeps the snapshot ("offline").
    func loadSharedPost(_ item: SharedItem) async {
        guard guest.isLive, item.kind == .post else { return }
        guard let live = guest.live, live.isSignedIn || live.status?.guestOnline == true else {
            if sharedPostStates[item.id] == nil { sharedPostStates[item.id] = .offline }
            return
        }
        do {
            var next = try await live.sharedPost(item.id)
            guard !Task.isCancelled else { return }
            if case .available(let post) = next {
                if isBlocked(post.authorId) {
                    next = .unavailable
                } else {
                    referencedPosts[item.id] = post
                    mirrorLive()
                    loadLiveMedia()
                }
            }
            sharedPostStates[item.id] = next
        } catch {
            if sharedPostStates[item.id] == nil || sharedPostStates[item.id] == .loading { sharedPostStates[item.id] = .offline }
        }
    }

    /// A sticker is its own message; its text ("Sticker: …") is what previews show.
    func sendSticker(_ sticker: MessageSticker, in conversationId: String) {
        // Live chats: the sticker's id travels inside the encrypted message; every device draws it
        // from its own packs (StickerCatalog). Before 29 Nov 2026 only its text was sent.
        if guest.isLive, let live = guest.live {
            Task { @MainActor in
                // In the chat at once; a failure shows "Not sent · Retry" under it (LiveSending.swift).
                let id = LiveSession.newMessageId()
                animateOutgoingMessage(id)
                try? await live.sendSticker(sticker, in: conversationId, messageId: id)
                mirrorLive()
            }
            return
        }
        let message = ChatMessages.make(text: ChatMessages.stickerText(sticker), sticker: sticker)
        animateOutgoingMessage(message.id)
        state.sendMessage(message, to: conversationId)
    }

    /// Reports a received message (web ChatsPage `state.reporting`). The core adds the proof of who
    /// wrote it (docs/specs/report-evidence.md "Chats").
    func reportMessage(_ message: Message, chatId: String, reason: ReportReason, note: String) async throws {
        let request = ReportRequest(kind: .message, id: message.id, reason: reason, note: note,
                                    text: message.text, chatId: chatId, images: [])
        if guest.isLive, let live = guest.live {
            _ = try await live.report(request)
        } else {
            _ = try backend.posts.report(request)
        }
    }

    /// Reports a received sticker (web StickerMessage `send`): a message report with the text
    /// "Sticker: <alt>", the chat, and the decrypted still frame (or a static image) as evidence.
    func reportSticker(_ sticker: MessageSticker, messageId: String, chatId: String?, source: StickerSource?,
                       reason: ReportReason, note: String) async throws {
        var images: [String] = []
        if let source, let own = sticker.own, let part = Stickers.reportPart(own),
           let data = try? await source.load(part) {
            images.append(data.base64EncodedString())
        }
        let request = ReportRequest(kind: .message, id: messageId, reason: reason, note: note,
                                    text: "Sticker: \(sticker.alt)", chatId: chatId, images: images) // i18n-ignore: sample message or stored sticker fallback
        if guest.isLive, let live = guest.live {
            _ = try await live.report(request)
        } else {
            _ = try backend.posts.report(request)
        }
    }

    func runMessageAction(_ action: ChatMessageAction, in chatId: String) async throws {
        var action = action
        if case let .hide(ids) = action {
            let pending = conversation(chatId)?.messages.filter { ids.contains($0.id) && $0.isUnsent } ?? []
            for message in pending { try await cancelPendingMessage(message, in: chatId) }
            let sent = ids.filter { id in !pending.contains(where: { $0.id == id }) }
            guard !sent.isEmpty else { return }
            action = .hide(sent)
        }
        if let live = guest.live {
            try await live.messageAction(action, in: chatId)
            mirrorLive()
        } else if let index = state.conversations.firstIndex(where: { $0.id == chatId }) {
            state.conversations[index].applyFixtureAction(action)
        }
    }

    func forwardChatMessage(_ message: Message, from chatId: String, to destination: String) async throws {
        if let live = guest.live {
            try await live.forwardMessage(message.id, from: chatId, to: destination)
            mirrorLive()
        } else {
            var forwarded = ChatMessages.make(text: message.text, sticker: message.sticker)
            var details = ChatMessageDetails()
            details.forwarded = true
            details.linkPreview = message.details?.linkPreview
            details.mentions = message.details?.mentions
            details.shared = message.details?.shared
            details.place = message.details?.place
            details.sequence = Int(Date().timeIntervalSince1970 * 1000)
            forwarded.details = details
            forwarded.media = message.media
            state.sendMessage(forwarded, to: destination)
        }
    }

    /// "Say hello to someone": the existing one-to-one chat or a new empty one, opened.
    func startChat(with personId: String) {
        if guest.isLive {
            openLiveChat(with: personId, push: false)
            return
        }
        guard let person = person(personId) else { return }
        let id = state.startChat(with: person)
        openChat(id)
    }

    // MARK: Live chats (shared core)

    /// The live one-to-one chat with a connection (created when missing), opened.
    func openLiveChat(with personId: String, push asPage: Bool) {
        guard let live = guest.live else { return }
        guard personId.hasPrefix(LiveMirror.personPrefix) else {
            notify(L10n.Chats.dummyCannotMessage)
            return
        }
        guest.require(.chat) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                do {
                    let id = try await live.createChat(with: personId)
                    self.mirrorLive()
                    if asPage { self.push(.chat(id)) } else { self.openChat(id) }
                } catch {
                    self.notify(CoreErrors.message(error))
                }
            }
        }
    }

    /// Sends text (and for accounts a file) through the core. The message is in the chat at once
    /// ("Sending…"); a failure shows "Not sent · Retry" under it (docs/specs/chat-sending.md).
    func sendLive(_ text: String, in conversationId: String, file: URL? = nil, replyTo: String? = nil,
                  linkPreview: ChatLinkPreview? = nil, mentions: [ChatMention] = [], pictureReply: PictureReply? = nil, place: ChatPlace? = nil) {
        guard let live = guest.live else { return }
        var attachment: (name: String, bytes: Data)?
        if let file {
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            guard let bytes = try? Data(contentsOf: file) else {
                notify(L10n.Chats.unreadableFileDevice)
                return
            }
            attachment = (file.lastPathComponent, bytes)
        }
        Task { @MainActor in
            do {
                let id = LiveSession.newMessageId()
                animateOutgoingMessage(id)
                try await live.send(text, in: conversationId, file: attachment, replyTo: replyTo, linkPreview: linkPreview,
                                    mentions: attachment == nil ? mentions : [], pictureReply: pictureReply, place: place, messageId: id)
            } catch let error as CoreError where error.raw == CoreError.accountRequired.raw || error.raw == "attachment_too_large" {
                // Refused before it was shown: say why.
                notify(CoreErrors.message(error, fallback: L10n.Chats.sendError))
            } catch {
                // The bubble says "Not sent · Retry" with the reason.
            }
            mirrorLive()
        }
    }

    /// Read receipts for a chat ("chat": one-to-one, nil follows the default; "group": admins).
    func setReadReceipts(scope: String, chatId: String, on: Bool?) async {
        guard let live = guest.live else { return }
        do {
            try await live.setReadReceipts(scope: scope, chatId: chatId, on: on)
            mirrorLive()
        } catch {
            notify(CoreErrors.message(error, fallback: L10n.Chats.readReceiptsError))
        }
    }

    /// "Not sent · Retry" under a text or sticker: the same message again.
    func retryLive(_ id: String, in conversationId: String) {
        guard let live = guest.live else { return }
        Task { @MainActor in
            try? await live.retrySend(id)
            mirrorLive()
        }
    }

    /// The chat on screen (no banners for it; its messages refresh with each poll).
    func setOpenLiveChat(_ id: String?, load: Bool = true) {
        guard let live = guest.live else { return }
        live.openChatId = id
        if load, let id { Task { try? await live.readChat(id) } }
    }

    // MARK: Chat list actions

    /// One chat action from a swipe, a revealed button or the "⋯" menu. Actions that need a
    /// choice first (delete, mute, remind) return the dialog to show instead.
    func chatAction(_ action: ChatAction, on id: String, now: Date = Date()) -> ChatActionDialog.Kind? {
        guard let chat = conversation(id) else { return nil }
        switch action {
        case .unread:
            state.toggleChatUnread(id)
        case .pin:
            state.toggleChatPinned(id)
        case .archive:
            let archiving = chat.archived != true
            state.setChatArchived(id, archiving)
            if archiving {
                notify(L10n.Chats.archived, action: ToastAction(title: L10n.Chats.undo) { [weak self] in
                    self?.state.setChatArchived(id, false)
                })
            } else {
                notify(L10n.Chats.unarchived)
            }
        case .mute where ChatActions.isMuted(chat, now: now):
            state.setChatMuted(id, until: nil)
            syncChatMute(id, until: nil)
        case .mute: return .mute
        case .delete: return .delete
        case .remind: return .remind
        }
        return nil
    }

    func muteChat(_ id: String, _ choice: MuteChoice) {
        let until = ChatActions.muteUntil(choice, now: Date())
        state.setChatMuted(id, until: until)
        syncChatMute(id, until: until)
        switch choice {
        case .oneHour: notify(L10n.Chats.mutedFor1h)
        case .eightHours: notify(L10n.Chats.mutedFor8h)
        case .oneWeek: notify(L10n.Chats.mutedFor1w)
        case .always: notify(L10n.Chats.muted)
        }
    }

    /// An account's mute is kept on the server (op `chat_mute`), so every device and the push
    /// sender agree: muted chats get no push (docs/specs/push-notifications.md). Demo chats and
    /// guests keep it on this device.
    func syncChatMute(_ id: String, until: String?) {
        guard let live = guest.live, live.isSignedIn, live.chat(id) != nil else { return }
        Task { try? await live.setChatMute(id, until: until) }
    }

    /// Whether deleting this chat reaches all the account's devices (a live chat) or only this
    /// device (demo chats).
    func deletesEverywhere(_ id: String) -> Bool { guest.live?.chat(id) != nil }

    /// Deletes the conversation (after the confirmation dialog). Live chats: on every device of
    /// the account, with their reminders, until someone writes again (web ChatsPage
    /// `remoteChats.remove`, docs/specs/chat-reminders.md "Deleting a chat"). Its pending and
    /// delivered notifications go at once.
    func deleteChat(_ id: String) {
        let live = guest.live.flatMap { $0.chat(id) != nil ? $0 : nil }
        guard state.deleteChat(id) != nil else { return }
        ChatReminders.shared.withdraw(id)
        for (section, stack) in routes where stack.contains(.chat(id)) {
            routes[section] = stack.filter { $0 != .chat(id) }
        }
        guard let live else {
            notify(L10n.Chats.deleted)
            return
        }
        Task { [weak self] in
            do {
                try await live.deleteChat(id)
                self?.notify(L10n.Chats.deleted)
            } catch {
                self?.notify(L10n.Chats.deleteError)
            }
        }
    }

    /// Sets (or with nil cancels) a chat's reminder. Accounts: saved end-to-end encrypted for
    /// every device (each schedules its own local notification, ChatReminders.swift).
    func setChatReminder(_ id: String, at date: Date?) {
        state.setChatReminder(id, at: date)
        // Asked here, in context (the first reminder), never at launch.
        if date != nil { ChatReminders.shared.askPermission() }
        if let live = guest.live, live.isSignedIn {
            Task { [weak self] in
                do { try await live.setReminder(id, at: date) } catch {
                    self?.notify(L10n.Chats.reminderSyncError)
                }
            }
        }
        if let date {
            let when = ChatActions.reminderLabel(ChatActions.iso(date), now: Date())
            notify(L10n.Chats.reminderSet(when: when))
        } else {
            notify(L10n.Chats.reminderCancelled)
        }
    }

    // MARK: Reply reminders (docs/specs/chat-reminders.md)

    /// The reply reminder delay in minutes (nil: off): the account's for a signed-in account,
    /// else this device's setting.
    var replyDelay: Int? {
        if let live = guest.live, live.isSignedIn, let delay = live.replyDelay { return delay }
        return settings.replyDelay
    }

    /// Settings: a new delay, on all the account's devices. Turning reminders on asks for
    /// notification permission (in context).
    func setReplyDelay(_ minutes: Int?) {
        settings.replyDelay = minutes
        if let live = guest.live, live.isSignedIn {
            Task { [weak self] in
                do { try await live.setReplyDelay(minutes) } catch { self?.notify(L10n.Settings.reminderSaveFailed) }
            }
        }
        if minutes != nil { ChatReminders.shared.askPermission() }
    }
}


extension AppModel {
    static var chatMessageStateFixture: String? {
        guard ProcessInfo.processInfo.arguments.contains("-SHUITest") else { return nil }
        return UserDefaults.standard.string(forKey: "SHChatMessageState")
    }

    /// The same content as the bare web previews used for screenshot comparison.
    func seedChatMessageState() {
        guard let variant = Self.chatMessageStateFixture,
              let index = state.conversations.firstIndex(where: { $0.id == "christopher" }) else { return }
        var message = ChatMessages.make(text: "", at: Date())
        message.id = "message-state-fixture"
        message.time = variant.hasPrefix("unsent") ? "16:12" : "10:41"
        switch variant {
        case "older":
            message.authorId = "christopher"
            message.text = "Bring the little lamp to the workshop." // i18n-ignore: UI test message
            message.sentAt = SharedFormatters.parseISO("2026-10-23T09:30:00Z")
        case "outgoing":
            message.text = "Hey there, how are you?" // i18n-ignore: UI test message
        case "photo":
            message.text = "Look at this" // i18n-ignore: sample message or stored sticker fallback
            message.media = [ChatMedia(kind: .image, width: 4, height: 3)]
        case "video":
            message.media = [ChatMedia(kind: .video, width: 16, height: 9)]
        case "file":
            message.text = "Workshop plan" // i18n-ignore: sample message or stored sticker fallback
            message.media = [ChatMedia(kind: .file, width: 1, height: 1, filename: "plan.pdf")]
        case "deleted":
            message.text = "This message was deleted" // i18n-ignore: sample message or stored sticker fallback
            var details = ChatMessageDetails()
            details.deleted = true
            message.details = details
        case "unsent-failed", "unsent-sending":
            message.text = "The workshop opens at six." // i18n-ignore: sample message or stored sticker fallback
            message.upload = MessageUpload(phase: variant == "unsent-failed" ? .failed : .sending)
        default:
            return
        }
        state.conversations[index].messages.append(message)
    }
}
