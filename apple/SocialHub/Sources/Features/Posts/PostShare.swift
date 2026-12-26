// Web counterparts: frontend/src/lib/components/PostShare.tsx and PostShare.css,
// frontend/src/lib/post-share-route.ts, frontend/src/lib/fixture-messages.ts,
// frontend/src/lib/share-link.ts (the warning, share links with the key in the fragment).
import SwiftUI
import SocialHubKit

struct SharedPostLink {
    private static var origin: URL {
        URL(string: DataMode.live ? ShareLinks.liveOrigin : ShareLinks.demoOrigin)!
    }

    private static func recognizes(_ url: URL) -> Bool {
        guard url.user == nil, url.password == nil, let host = url.host, ShareLinks.hosts.contains(host) else { return false }
        return url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
    }

    static func url(for postID: String) -> URL {
        origin.appending(path: "p", directoryHint: .isDirectory).appending(component: postID, directoryHint: .notDirectory)
    }

    static func gathering(kind: String, id: String) -> URL {
        var components = URLComponents(url: origin, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "panel", value: "\(kind):\(id)")] // i18n-ignore: url
        if kind != "project" { components.fragment = "\(kind)s" } // i18n-ignore: url
        return components.url!
    }

    static func gathering(from url: URL) -> (kind: String, id: String)? {
        guard recognizes(url), ["", "/"].contains(url.path),
              let panel = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "panel" })?.value
        else { return nil }
        let parts = panel.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, ["event", "space", "project"].contains(parts[0]), !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    static func reference(in text: String) -> (text: String, url: URL)? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        guard let last = parts.last, let url = URL(string: last.trimmingCharacters(in: .whitespaces)),
              (url.fragment == nil && postID(from: url) != nil) || gathering(from: url) != nil else { return nil }
        return (parts.dropLast().joined(separator: "\n"), url)
    }

    static func gatheringReferences(in text: String) -> (text: String, links: [URL]) {
        var lines = text.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        var links: [URL] = []
        while links.count < 10, let last = lines.last,
              let url = URL(string: last.trimmingCharacters(in: .whitespaces)), gathering(from: url) != nil {
            if !links.contains(url) { links.insert(url, at: 0) }
            lines.removeLast()
        }
        return links.isEmpty ? (text, []) : (lines.joined(separator: "\n"), links)
    }

    static func postID(from url: URL) -> String? {
        let components = url.pathComponents
        guard recognizes(url), components.count == 3,
              components[1] == "p", !components[2].isEmpty else { return nil }
        return components[2]
    }
}

/// Share a post in one tap (owner request, 29 Nov 2026). Public posts: the link, QR code and
/// recent chats for anyone. Met and close-friends posts: only the author; opening Share makes the
/// link at once (it carries the post's key in its fragment) and offers Stop sharing right there.
/// The one-time warning shows beside the link, never as a step before it. A link made this
/// session shows again on the next open (no new token). Chats always get the post's address
/// without a key (only its audience opens it).
/// A post's share panel (card button, viewer button): opens the shared share sheet
/// (Features/Common/ShareSheet.swift) and calls `close` when it is dismissed. A public post
/// shares by its short link; a met or close-friends post (its author only) by the key link the
/// core makes, with the one-time warning and Stop sharing beside it.
/// Web counterpart: frontend/src/lib/components/PostShare.tsx.
struct PostShare: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    var close: () -> Void = {}
    @State private var open = false
    @State private var link = ""
    @State private var warning = false
    @State private var creating = false
    @State private var failed = false
    @State private var opened = false

    private var postID: String { post.id }
    private var own: Bool { model.isOwnPost(post) }
    private var encrypted: Bool { post.audience != "public" }
    private var canLink: Bool { !encrypted || own }

    var body: some View {
        Color.clear
            .frame(height: 0)
            .accessibilityHidden(true)
            .coverPresentation(isPresented: $open) { sheet }
            .onChange(of: open) { _, isOpen in if !isOpen { close() } }
            .onChange(of: post.sharedByLink) { _, shared in if shared != true { link = "" } }
            .onChange(of: post.audience) { _, _ in link = ""; warning = false }
            .onAppear {
                guard !opened else { return }
                opened = true
                open = true
                guard canLink, encrypted, link.isEmpty else { return }
                if let cached = model.sessionShareLink(postID) { link = cached } else { create() }
            }
    }

    private var sheet: some View {
        let reference = SharedPostLink.url(for: postID)
        let chats = model.recentShareChats(audience: ItemAudience(rawValue: post.audience) ?? .met,
                                           authorId: post.authorId, own: own)
        var note: String?
        if chats.isEmpty {
            if !own && post.audience == "met" { note = L10n.Posts.shareMetNote }
            else if !canLink { note = ShareLinkCopy.onlyAuthor }
        }
        return ShareSheet(heading: L10n.Posts.sharePost,
                          kind: encrypted ? nil : .post, id: postID,
                          link: canLink && encrypted && !link.isEmpty ? link : nil,
                          pendingLink: canLink && encrypted && link.isEmpty && !failed,
                          fallbackLink: encrypted ? nil : reference.absoluteString,
                          linkLabel: L10n.Posts.a11yPostLink, recipientLink: reference,
                          chats: chats, shared: SharedItems.postSnapshot(post, author: model.person(post.authorId)?.name),
                          postActions: !encrypted && !model.guest.active, note: note,
                          identifier: "post-share", extra: AnyView(keyLinkRows)) { open = false }
    }

    @ViewBuilder private var keyLinkRows: some View {
        if warning, !link.isEmpty { warningCard }
        if canLink, encrypted, link.isEmpty { createCard }
        if own, encrypted, post.sharedByLink == true || !link.isEmpty { activeRow }
    }

    private var warningCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            (Text(ShareLinkCopy.warningLead).font(.lexend(14.4, .bold)).foregroundColor(theme.ink)
                + Text(ShareLinkCopy.warningRest).font(.lexend(14.4)).foregroundColor(theme.muted))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-share-warning-text")
            HStack(spacing: 8) {
                ChatDialogButton(title: ShareLinkCopy.gotIt, identifier: "post-share-warning-ok") {
                    ShareLinkWarning().remember()
                    warning = false
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-share-warning")
    }

    @ViewBuilder private var createCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if failed {
                Text(ShareLinkCopy.makeFailed)
                    .font(.lexend(14.4)).foregroundStyle(theme.muted).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("post-share-failed")
                ChatDialogButton(title: ShareLinkCopy.tryAgain, identifier: "post-share-retry") { create() }
            } else if creating || !opened {
                Text(ShareLinkCopy.making)
                    .font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("post-share-making")
            } else {
                Button { create() } label: {
                    HStack(spacing: 6) {
                        IconView(.share, size: 16)
                        Text(ShareLinkCopy.makeNew).font(.lexend(14.4, .bold))
                    }
                    .foregroundStyle(theme.inverse)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 40)
                    .background(theme.ink, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(ShareLinkCopy.makeNew)
                .accessibilityIdentifier("post-share-new")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-share-status")
    }

    private var activeRow: some View {
        let text = Text(ShareLinkCopy.active)
            .font(.lexend(14.4)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        let stop = ChatDialogButton(title: ShareLinkCopy.stop, identifier: "post-share-stop") {
            open = false
            model.postDialog = .stopSharing(postID)
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                text.fixedSize()
                Spacer(minLength: 0)
                stop
            }
            VStack(alignment: .leading, spacing: 8) {
                text
                stop
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-share-active")
    }

    private func create() {
        guard !creating else { return }
        creating = true
        failed = false
        Task { @MainActor in
            do {
                link = try await model.createShareLink(postID)
                if !ShareLinkWarning().seen { warning = true }
            } catch {
                failed = true
            }
            creating = false
        }
    }
}

struct RecentShareChats: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let chats: [Conversation]
    let link: URL
    /// The shared post, event, space or project with the sender's snapshot (docs/specs/chat-shared-items.md).
    var shared: SharedItem? = nil
    /// The share sheet puts its own icon heading above the recipients.
    var showsHeading = true
    @State private var selected: Set<String> = []
    @State private var confirmation = ""
    @State private var sending = false

    var body: some View {
        if showsHeading { Text(L10n.Sharing.recent).font(.lexend(14, .bold)) }
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(chats) { chat in recipient(chat) }
            }
            .padding(2)
            .padding(.bottom, 3)
        }
        .scrollIndicators(.hidden)
        HStack {
            Text(confirmation).font(.lexend(13)).accessibilityIdentifier("post-share-confirmation")
            Spacer()
            ItemButton(title: sending ? "Sending…" : "Send", identifier: "post-share-send") {
                Task { await send() }
            }
            .disabled(sending || selected.isEmpty)
        }
    }

    private func recipient(_ chat: Conversation) -> some View {
        let group = chat.group != nil || chat.personIds.count > 1
        let checked = selected.contains(chat.id)
        let person = model.chatPartner(chat)
        return Button {
            if checked { selected.remove(chat.id) } else { selected.insert(chat.id) }
            confirmation = ""
        } label: {
            VStack(spacing: 4) {
                Group {
                    if group {
                        IconView(.people, size: 26)
                            .frame(width: 36, height: 36)
                            .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        Avatar(path: person?.avatar, size: 36, id: person?.id, name: person?.name)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if checked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 17, height: 17)
                            .foregroundStyle(theme.surface)
                            .background(theme.ink, in: Circle())
                            .offset(x: 3, y: 2)
                    }
                }
                Text(chat.title).font(.lexend(12)).multilineTextAlignment(.center)
            }
            .padding(4)
            .frame(width: 74)
            .frame(minHeight: 70, alignment: .top)
            .background(theme.page, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(group ? "\(chat.title), group" : chat.title)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("post-share-recipient-\(chat.id)")
    }

    private func send() async {
        let recipients = chats.filter { selected.contains($0.id) }
        guard !sending, !recipients.isEmpty else { return }
        sending = true
        let failed = await model.sendSharedReference(link, shared: shared, to: recipients.map(\.id))
        selected = Set(failed)
        let names = ListFormatter.localizedString(byJoining: recipients.filter { failed.isEmpty || failed.contains($0.id) }.map(\.title))
        confirmation = failed.isEmpty ? L10n.Sharing.sentTo(names: names) : L10n.Sharing.sendFailed(names: names)
        sending = false
    }
}

struct SharePublishActions: View {
    let link: URL
    @State private var action: String?
    @State private var composing = false

    var body: some View {
        HStack(spacing: 6) {
            ItemButton(title: L10n.Sharing.repost, identifier: "share-repost") {
                action = "Repost"
                composing = true
            }
            ItemButton(title: L10n.Sharing.quote, identifier: "share-quote") {
                action = "Quote"
                composing = true
            }
        }
        .coverPresentation(isPresented: $composing) {
            ItemComposerCard(label: action ?? L10n.Sharing.repost, identifier: "share-compose", close: { composing = false }) {
                ItemHeading(text: action ?? L10n.Sharing.repost)
                PostComposer(focusRequest: action == "Quote" ? 1 : 0,
                             shareReference: (action == "Quote" ? "\n\n" : "") + link.absoluteString,
                             onPublished: { _ in composing = false })
            }
        }
    }
}

struct GatheringShareButton: View {
    @Environment(AppModel.self) private var model
    let kind: String
    let id: String
    var audience: ItemAudience = .everyone
    var authorId: String?
    var own = false
    var round = false
    /// The refined design's row of three buttons: only the icon.
    var inRow = false
    /// The refined design's wide main button, where sharing is the main thing to do.
    var asMain = false
    @State private var open = false

    var body: some View {
        Group {
            if asMain {
                RefinedMainButton(title: L10n.Common.share, icon: .share2, identifier: "share-\(kind)") { open = true }
            } else if inRow {
                RefinedRoundButton(icon: .share2, label: L10n.Common.share, tone: .soft, size: RefinedTokens.actionButton, iconSize: 26,
                                   identifier: "share-\(kind)") { open = true }
            } else if round {
                GatheringRoundAction(title: L10n.Common.share, symbol: "share", identifier: "share-\(kind)") { open = true }
            } else {
                ItemButton(title: L10n.Common.share, identifier: "share-\(kind)") { open = true }
            }
        }
            .coverPresentation(isPresented: $open) { sheet }
    }

    /// The shared share sheet: a space or event shares by its short link (public items only), a
    /// project by its long link; a non-public item has no link, only chats of its audience.
    private var sheet: some View {
        let long = SharedPostLink.gathering(kind: kind, id: id)
        let chats = model.recentShareChats(audience: audience, authorId: authorId, own: own)
        let title = kind == "event" ? L10n.Sharing.eventTitle : kind == "project" ? L10n.Events.shareProject : L10n.Sharing.spaceTitle
        let label = kind == "event" ? L10n.Events.eventLink : kind == "project" ? L10n.Events.projectLink : L10n.Events.spaceLink
        let shortKind = ShortLinkKind(rawValue: kind)
        var note: String?
        if chats.isEmpty {
            if audience == .met && !own { note = L10n.Events.shareMetOnly }
            else if audience != .everyone { note = L10n.Events.shareNoChats }
        }
        return ShareSheet(heading: title,
                          kind: audience == .everyone ? shortKind : nil, id: id,
                          link: audience == .everyone && shortKind == nil ? long.absoluteString : nil,
                          linkLabel: label, recipientLink: long, chats: chats,
                          shared: model.gatheringMention(kind: kind, id: id).map(SharedItems.gatheringSnapshot)
                              ?? SharedItems.gatheringReference(kind: kind, id: id),
                          note: note, identifier: "share-\(kind)-panel") { open = false }
    }
}
