// Chat info (owner, 5 Dec 2026, like Telegram's chat info): "…" in a chat's header opens it in
// place of the chat (same frame, under the top bar, above the tab bar), with Back "Chat". At the
// top the person's picture and name (tap: their profile; groups: group info), then Clear chat
// (for you only, after the existing confirmation) and Block / Unblock (one-to-one chats only),
// then tabs with everything shared in the chat, from the chat history on this device (accounts:
// decrypted by the core): Media (photos and videos, tap: the chat's full-screen viewer), Files,
// Voice messages and Links, each with its own empty state. Lists and wording: SocialHubKit
// ChatInfoLogic. Under Clear chat (groups too): Disappearing messages with the current value,
// opening DisappearingPickerView (6 Dec 2026).
//
// Web counterparts: frontend/src/lib/components/ChatInfo.tsx, ChatInfo.css,
// frontend/src/lib/chat-info.ts, frontend/src/lib/pages/ChatsPage.tsx (`state.chatInfo`)
import SwiftUI
import SocialHubKit

struct ChatInfoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.openURL) private var openURL
    let chat: Conversation
    let back: () -> Void
    let openProfile: () -> Void
    let openMedia: (Message, Int) -> Void
    let clear: () -> Void
    /// Disappearing messages (docs/specs/disappearing-messages.md): opens the picker.
    var disappearing: () -> Void = {}
    /// Previews and screenshot states: the tab shown first.
    var initialTab: ChatInfoTab = .media
    @State private var tab: ChatInfoTab?
    @State private var asking = false
    @State private var busy = false
    @State private var width: CGFloat = 390
    @State private var olderCursor: String?
    @State private var finishedHistory = false
    @State private var fetchingHistory = false

    private var isGroup: Bool { GroupChats.isGroup(chat) }
    private var partnerId: String? { chat.personIds.first }
    private var blocked: Bool { !isGroup && model.isBlocked(partnerId) }
    private var first: String { ChatInfoLogic.firstName(chat.title) }
    private var shown: ChatInfoTab { tab ?? initialTab }

    var body: some View {
        let items = ChatInfoLogic.items(chat)
        let links = ChatInfoLogic.links(chat)
        let counts: [ChatInfoTab: Int] = [.media: items.media.count, .files: items.files.count,
                                          .voice: items.voice.count, .links: links.count]
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(spacing: 0) {
                    person
                    if let review = chat.community?.moderation, review.tier == .cloudReview {
                        CommunityReviewNotice(tier: review.tier, scope: review.scope).padding(.top, 12)
                    } else if model.guest.isLive, chat.request == nil {
                        encryption.padding(.top, 12)
                    }
                    if model.guest.isLive, chat.receipts != nil {
                        ChatReadReceiptsSection(chat: chat, name: first).frame(maxWidth: 512).padding(.top, 14)
                    }
                    actions.frame(maxWidth: 512).padding(.top, 24)
                    tabs(counts).frame(maxWidth: 768).padding(.top, 28)
                    panel(items: items, links: links, count: counts[shown] ?? 0)
                        .frame(maxWidth: 768)
                        .padding(.top, 12)
                    if let live = model.guest.live, !finishedHistory, chat.messages.count >= 40 {
                        Button(L10n.Common.showMore) {
                            guard !fetchingHistory, let before = olderCursor ?? chat.messages.suffix(40).first?.id else { return }
                            fetchingHistory = true
                            Task {
                                defer { fetchingHistory = false }
                                guard let page = try? await live.historyPage(chat.id, before: before) else { return }
                                finishedHistory = page.count < 40
                                olderCursor = page.first?.id
                            }
                        }
                        .buttonStyle(.pressableFlat).disabled(fetchingHistory)
                        .accessibilityIdentifier("chat-info-more")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .background(theme.page)
        .overlay {
            if asking {
                ProfileConfirmDialog(title: ChatInfoLogic.blockQuestion(first), message: ChatInfoLogic.blockBody(first),
                                     confirm: "Block", danger: true, onConfirm: block, onCancel: { asking = false })
                    .accessibilityIdentifier("chat-info-block-confirm")
            }
        }
        .onKeyPress(.escape) {
            if asking { asking = false } else { back() }
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.a11yChatInfoFor(name: chat.title))
        .accessibilityIdentifier("chat-info")
    }

    // MARK: Parts

    private var top: some View {
        HStack(spacing: 0) {
            Button(action: back) {
                HStack(spacing: 6.4) {
                    IconView(.back, width: 13.5, height: 24)
                    Text(L10n.Chats.backChat).font(.lexend(12.8))
                }
                .foregroundStyle(theme.accent)
                .padding(.vertical, 7.2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Chats.a11yBackToChatWith(name: chat.title))
            .accessibilityIdentifier("chat-info-back")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 74)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    private var person: some View {
        Button(action: openProfile) {
            VStack(spacing: 5.6) {
                Group {
                    if isGroup {
                        GroupAvatar(conversation: chat, size: 104)
                    } else if let partner = model.chatPartner(chat) {
                        PersonPhoto(person: partner, size: 104)
                    } else {
                        Avatar(path: nil, size: 104)
                    }
                }
                .padding(.bottom, 6.4)
                Text(chat.title)
                    .font(.lexend(20, .bold))
                    .foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                Text(isGroup ? L10n.Groups.headerMembers(count: chat.personIds.count + 1) : blocked ? L10n.Chats.blockedState : L10n.Chats.viewProfile)
                    .font(.lexend(12))
                    .foregroundStyle(theme.muted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(isGroup ? L10n.Groups.a11yInfoFor(name: chat.title) : L10n.Chats.a11yOpenProfile(name: chat.title))
        .accessibilityIdentifier("chat-info-person")
    }

    /// How the chat is encrypted (account chats; EncryptionLabel; web ChatInfo `.ci-encryption`).
    private var encryption: some View {
        let pq = chat.postQuantum == true
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lock").font(.system(size: 11))
            VStack(spacing: 2) {
                Text(EncryptionLabel.sentence(.chat, postQuantum: pq))
                if !pq { Text(EncryptionLabel.upgradeHint).opacity(0.85) }
            }
        }
        .font(.lexend(12))
        .foregroundStyle(theme.muted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat-info-encryption")
        .accessibilityValue(EncryptionLabel.state(postQuantum: pq))
    }

    private var danger: Color { .hex(theme.isDark ? 0xff8a80 : 0xc62f2f) }

    private var actions: some View {
        VStack(spacing: 8) {
            actionRow("Clear chat", icon: "trash", identifier: "chat-info-clear", action: clear)
                .disabled(chat.messages.isEmpty)
                .opacity(chat.messages.isEmpty ? 0.5 : 1)
            disappearingRow
            if !isGroup {
                actionRow(blocked ? L10n.Chats.unblockName(name: first) : "Block \(first)", icon: "nosign",
                          color: blocked ? theme.ink : danger, identifier: "chat-info-block") {
                    if blocked { unblock() } else { asking = true }
                }
                .disabled(busy)
            }
        }
    }

    /// Under Clear chat, before Block (groups too): the current value right-aligned and muted.
    private var disappearingRow: some View {
        let value = DisappearingTimer.label(chat.disappearing)
        return Button(action: disappearing) {
            HStack(spacing: 12) {
                DisappearingGlyph(size: 20, lineWidth: 1.8).frame(width: 20)
                Text(DisappearingTimer.title).font(.lexend(14.4))
                Spacer(minLength: 8)
                Text(value).font(.lexend(13.6)).foregroundStyle(theme.muted)
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(DisappearingTimer.title): \(value)")
        .accessibilityIdentifier("chat-disappearing")
    }

    private func actionRow(_ title: String, icon: String, color: Color? = nil, identifier: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17)).frame(width: 20).accessibilityHidden(true)
                Text(title).font(.lexend(14.4))
                Spacer(minLength: 0)
            }
            .foregroundStyle(color ?? theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }

    private func tabs(_ counts: [ChatInfoTab: Int]) -> some View {
        let roomy = width >= 480
        return ScrollView(.horizontal) {
            HStack(spacing: roomy ? 12 : 4) {
                ForEach(ChatInfoLogic.tabs, id: \.self) { item in
                    let selected = item == shown
                    let count = counts[item] ?? 0
                    Button {
                        animate(reduced, Motion.small(reduced:)) { tab = item }
                    } label: {
                        HStack(spacing: 0) {
                            Text(item.label).fontWeight(selected ? .semibold : .regular).foregroundStyle(selected ? theme.ink : theme.muted)
                            if count > 0 { Text(" \(count)").foregroundStyle(theme.muted) }
                        }
                        .font(.lexend(roomy ? 13.6 : 12.8))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, roomy ? 12 : 7.2).padding(.vertical, 11.2)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(selected ? theme.accent : Color.clear).frame(height: 2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(count > 0 ? "\(item.label) \(count)" : item.label)
                    .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                    .accessibilityIdentifier("chat-info-tab-\(item.rawValue)")
                }
                if !roomy { Spacer(minLength: 0) }
            }
            .frame(minWidth: roomy ? nil : max(0, width - 40), alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.a11ySharedInChat)
        .accessibilityIdentifier("chat-info-tabs")
    }

    @ViewBuilder
    private func panel(items: ChatInfoItems, links: [ChatInfoLink], count: Int) -> some View {
        if count == 0 {
            VStack(spacing: 5.6) {
                Text(shown.empty.title).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                Text(shown.empty.body).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .frame(maxWidth: 352)
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, 48).padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("chat-info-empty")
        } else {
            switch shown {
            case .media: mediaGrid(items.media)
            case .files:
                list(items.files, label: L10n.Chats.infoTabFiles) { entry in
                    if let item = entry.item {
                        FileRowView(chat: chat, message: entry.message, index: entry.index, item: item)
                    }
                }
            case .voice:
                list(items.voice, label: L10n.Chats.infoTabVoice) { entry in
                    if let item = entry.item {
                        VoiceMessageView(chat: chat, message: entry.message, index: entry.index, item: item)
                    }
                }
                .task(id: chat.id) { await TranscriptStore.shared.load(chat.id, live: model.guest.live) }
            case .links: linkList(links)
            }
        }
    }

    private func mediaGrid(_ entries: [ChatInfoEntry]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: width >= 768 ? 4 : 3)
        return LazyVGrid(columns: columns, spacing: 3) {
            ForEach(entries) { entry in
                ChatMediaTile(chat: chat, message: entry.message, index: entry.index, more: 0,
                              accessibility: mediaLabel(entry), identifier: "chat-info-media-\(entry.id)",
                              compactVideo: true) {
                    openMedia(entry.message, entry.index)
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.a11yPhotosAndVideos)
        .accessibilityIdentifier("chat-info-grid")
    }

    private func mediaLabel(_ entry: ChatInfoEntry) -> String {
        let kind = entry.item?.kind == .video ? "Video" : "Photo"
        let from = entry.message.authorId == "me" ? L10n.Groups.youObject : model.person(entry.message.authorId)?.name ?? L10n.Chats.someone
        return "\(kind) from \(from), \(ChatMessages.sentTime(entry.message))"
    }

    private func meta(_ message: Message) -> some View {
        Text(ChatInfoLogic.meta(message) { model.person($0)?.name ?? L10n.Chats.someone })
            .font(.lexend(11.2))
            .foregroundStyle(theme.muted)
            .padding(.horizontal, 4)
    }

    private func list<Row: View>(_ entries: [ChatInfoEntry], label: String,
                                 @ViewBuilder row: @escaping (ChatInfoEntry) -> Row) -> some View {
        LazyVStack(alignment: .leading, spacing: 14.4) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    row(entry)
                    meta(entry.message)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("chat-info-list")
    }

    private func linkList(_ links: [ChatInfoLink]) -> some View {
        LazyVStack(alignment: .leading, spacing: 14.4) {
            ForEach(links) { link in
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        if let url = link.url { openURL(url) }
                    } label: {
                        HStack(spacing: 12) {
                            Text(link.initial)
                                .font(.lexend(16, .bold))
                                .foregroundStyle(theme.accent)
                                .frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: 9.6, style: .continuous).fill(theme.accentSoft))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(link.host).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                Text(link.href).font(.lexend(11.5)).foregroundStyle(theme.muted)
                                    .lineLimit(1).truncationMode(.tail)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9.6)
                        .background(RoundedRectangle(cornerRadius: 14.4, style: .continuous).fill(theme.surfaceSoft))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(link.host)
                    .accessibilityValue(link.href)
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("chat-info-link")
                    meta(link.message)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Chats.infoTabLinks)
        .accessibilityIdentifier("chat-info-links")
    }

    // MARK: Block

    private func block() {
        asking = false
        guard let id = partnerId else { return }
        let name = ProfileInfo.firstName(model.person(id)?.name ?? chat.title)
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await model.blockFromChat(id)
                Haptics.success()
                model.notify(ChatInfoLogic.blocked(name))
            } catch {
                model.notify(CoreErrors.message(error, fallback: ChatInfoLogic.blockFailed))
            }
        }
    }

    private func unblock() {
        guard let id = partnerId else { return }
        let name = ProfileInfo.firstName(model.person(id)?.name ?? chat.title)
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await model.unblockPerson(id)
                model.notify(ChatInfoLogic.unblocked(name))
            } catch {
                model.notify(CoreErrors.message(error, fallback: ChatInfoLogic.unblockFailed))
            }
        }
    }
}

/// In a one-to-one chat with someone you blocked: the note and Unblock instead of the composer
/// (web ChatsPage `.chat-blocked`).
struct ChatBlockedNote: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let chat: Conversation
    @State private var busy = false

    var body: some View {
        HStack(spacing: 12) {
            Text(ChatInfoLogic.blockedNote(ChatInfoLogic.firstName(chat.title)))
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("chat-blocked-text")
            Button(action: unblock) {
                Text(L10n.Chats.unblock)
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.ink)
                    .padding(.vertical, 6).padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(theme.page))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .disabled(busy)
            .accessibilityIdentifier("chat-blocked-unblock")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        .frame(maxWidth: RefinedDesign.isOn ? 672 : .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-blocked")
    }

    private func unblock() {
        guard let id = chat.personIds.first else { return }
        let name = ProfileInfo.firstName(model.person(id)?.name ?? chat.title)
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await model.unblockPerson(id)
                model.notify(ChatInfoLogic.unblocked(name))
            } catch {
                model.notify(CoreErrors.message(error, fallback: ChatInfoLogic.unblockFailed))
            }
        }
    }
}

/// Read receipts for this chat (docs/specs/chat-receipts.md; web ChatInfo `ReadReceipts`).
/// One-to-one: Default / On / Off for this chat (reciprocal: they show only when both are on).
/// Groups: one switch for everyone, admins only.
struct ChatReadReceiptsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let chat: Conversation
    let name: String
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Chats.readReceipts).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            switch chat.receipts?.setting {
            case .group(let on, let canChange):
                if canChange {
                    SettingsCheckbox(title: L10n.Chats.receiptsForEveryone, on: on, disabled: busy, identifier: "chat-read-receipts-group") { next in
                        change(scope: "group", on: next)
                    }
                } else {
                    Text(on ? L10n.Chats.receiptsOnEveryone : L10n.Chats.receiptsOffEveryone)
                        .font(.lexend(12.8)).foregroundStyle(theme.muted)
                }
            case .chat(_, let chosen, let defaultOn, _):
                let value = chosen.map { $0 ? "on" : "off" } ?? "default"
                HStack(spacing: 4) {
                    segment("Default (\(defaultOn ? "on" : "off"))", id: "default", value: value) { change(scope: "chat", on: nil) }
                    segment("On", id: "on", value: value) { change(scope: "chat", on: true) }
                    segment("Off", id: "off", value: value) { change(scope: "chat", on: false) }
                }
                .padding(3)
                .background(Capsule().fill(theme.page))
            case nil:
                EmptyView()
            }
            Text(ChatReceiptsLogic.note(chat, name: name))
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("chat-read-receipts-note")
        }
        .padding(.vertical, 12).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(theme.surface))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-read-receipts")
    }

    private func segment(_ title: String, id: String, value: String, action: @escaping () -> Void) -> some View {
        let selected = id == value
        return Button { if !selected { action() } } label: {
            Text(title)
                .font(.lexend(13, selected ? .bold : .regular))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Capsule().fill(selected ? theme.surface : Color.clear))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("chat-read-receipts-\(id)")
    }

    private func change(scope: String, on: Bool?) {
        busy = true
        Task {
            await model.setReadReceipts(scope: scope, chatId: chat.id, on: on)
            busy = false
        }
    }
}
