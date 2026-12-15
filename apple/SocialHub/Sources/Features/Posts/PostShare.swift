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
struct PostShare: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    var qrSize: CGFloat = 132
    @State private var copyStatus = ""
    @State private var qr: CGImage?
    @State private var enlargedQR = false
    /// The link shown (with its key for met and close-friends posts; in memory only).
    @State private var link = ""
    @State private var warning = false
    @State private var creating = false
    @State private var failed = false
    @State private var opened = false

    private var postID: String { post.id }
    private var own: Bool { model.isOwnPost(post) }
    private var encrypted: Bool { post.audience != "public" }
    private var canLink: Bool { !encrypted || own }
    private var shown: String { encrypted ? link : SharedPostLink.url(for: postID).absoluteString }

    var body: some View {
        let reference = SharedPostLink.url(for: postID)
        let chats = model.recentShareChats(audience: ItemAudience(rawValue: post.audience) ?? .met,
                                           authorId: post.authorId, own: own)
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Posts.sharePost).font(.lexend(14, .bold)).accessibilityAddTraits(.isHeader)
            if canLink, !shown.isEmpty { linkRow(shown) }
            if canLink, encrypted, link.isEmpty { createCard }
            if warning, !link.isEmpty { warningCard }
            if own, encrypted, post.sharedByLink == true || !link.isEmpty { activeRow }
            if !encrypted && !model.guest.active { SharePublishActions(link: reference) }
            if !chats.isEmpty {
                // The card the chat shows (docs/specs/chat-shared-items.md): met and close-friends
                // posts carry no content.
                RecentShareChats(chats: chats, link: reference,
                                 shared: SharedItems.postSnapshot(post, author: model.person(post.authorId)?.name))
            } else if !own && post.audience == "met" {
                Text(L10n.Posts.shareMetNote)
                    .font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("post-share-no-mutuals")
            } else if !canLink {
                Text(ShareLinkCopy.onlyAuthor)
                    .font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("post-share-only-author")
            }
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-share-panel-\(postID)")
        .coverPresentation(isPresented: $enlargedQR) {
            GeometryReader { proxy in
                Button { enlargedQR = false } label: {
                    ZStack {
                        Color.white
                        if let qr {
                            Image(qr, scale: 1, label: Text(L10n.Posts.a11yQr))
                                .interpolation(.none).resizable().scaledToFit()
                                .frame(width: min(proxy.size.width, proxy.size.height) * 0.9)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white, ignoresSafeAreaEdges: .all)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("post-share-qr-close")
            }
        }
        .task(id: shown) { qr = shown.isEmpty ? nil : ProfileQRCode.image(for: shown) }
        // Stopped (here or from the post options): the old link is gone.
        .onChange(of: post.sharedByLink) { _, shared in if shared != true { link = "" } }
        .onChange(of: post.audience) { _, _ in link = ""; warning = false }
        // One tap: the link (and its QR code) is made as soon as Share opens; a link made earlier
        // this session shows again (web PostShare `sessionLinks`).
        .onAppear {
            guard !opened else { return }
            opened = true
            guard canLink, encrypted, link.isEmpty else { return }
            if let cached = model.sessionShareLink(postID) { link = cached } else { create() }
        }
    }

    private func linkRow(_ url: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.horizontal) {
                    Text(url).textSelection(.enabled).font(.lexend(16)).fixedSize()
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(theme.page, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
                .accessibilityLabel(L10n.Posts.a11yPostLink)
                .accessibilityValue(url)
                .accessibilityIdentifier("post-share-link")
                HStack(spacing: 6) {
                    Button {
                        copyStatus = Pasteboard.copy(url) ? L10n.Posts.copied : L10n.Posts.copyFailedShort
                    } label: { actionLabel(copyStatus.isEmpty ? L10n.Posts.copy : copyStatus) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("post-share-copy")
                    if let shareURL = URL(string: url) {
                        ShareLink(item: shareURL) { actionLabel(L10n.Posts.shareVia) }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("post-share-system")
                    }
                }
            }
            Button { enlargedQR = true } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(.white)
                    if let qr {
                        Image(qr, scale: 1, label: Text(L10n.Posts.a11yQr))
                            .interpolation(.none).resizable().scaledToFit()
                            .padding(qrSize * 0.1)
                    }
                }
                .frame(width: qrSize, height: qrSize)
            }
            .disabled(qr == nil)
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Posts.a11yQr)
            .accessibilityIdentifier("post-share-qr")
        }
    }

    /// The one-time warning beside the first link (web `.post-share-warning`).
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

    /// While the link is made, why it failed with "Try again", or "Make a new link" after
    /// stopping (web `.post-share-create`, a status region).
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

    /// "Shared by link: …" with Stop sharing (web `.post-share-active`).
    private var activeRow: some View {
        let text = Text(ShareLinkCopy.active)
            .font(.lexend(14.4)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        let stop = ChatDialogButton(title: ShareLinkCopy.stop, identifier: "post-share-stop") {
            model.postDialog = .stopSharing(postID)
        }
        // Side by side when it fits, else the button wraps below (web flex-wrap).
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

    /// Makes the link; the one-time warning shows beside the first one (web PostShare `create`).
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

    private func actionLabel(_ text: String) -> some View {
        Text(text)
            .font(.lexend(13))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.accentSoft, in: Capsule())
    }

}

struct RecentShareChats: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let chats: [Conversation]
    let link: URL
    /// The shared post, event, space or project with the sender's snapshot (docs/specs/chat-shared-items.md).
    var shared: SharedItem? = nil
    @State private var selected: Set<String> = []
    @State private var confirmation = ""
    @State private var sending = false

    var body: some View {
        Text(L10n.Sharing.recent).font(.lexend(14, .bold))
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
    @State private var open = false

    var body: some View {
        Group {
            if round {
                GatheringRoundAction(title: L10n.Common.share, symbol: "share", identifier: "share-\(kind)") { open = true }
            } else {
                ItemButton(title: L10n.Common.share, identifier: "share-\(kind)") { open = true }
            }
        }
            .coverPresentation(isPresented: $open) {
                let link = SharedPostLink.gathering(kind: kind, id: id)
                let chats = model.recentShareChats(audience: audience, authorId: authorId, own: own)
                let title = kind == "event" ? L10n.Sharing.eventTitle : L10n.Sharing.spaceTitle
                ItemComposerCard(label: title, identifier: "share-\(kind)-panel", close: { open = false }) {
                    ItemHeading(text: title)
                    if audience == .everyone {
                        Text(link.absoluteString).font(.lexend(14)).textSelection(.enabled)
                        if !model.guest.active { SharePublishActions(link: link) }
                    }
                    if !chats.isEmpty {
                        RecentShareChats(chats: chats, link: link,
                                         shared: model.gatheringMention(kind: kind, id: id).map(SharedItems.gatheringSnapshot)
                                            ?? SharedItems.gatheringReference(kind: kind, id: id))
                    } else if audience == .met && !own {
                        Text(L10n.Events.shareMetOnly).font(.lexend(14))
                    } else if audience != .everyone {
                        Text(L10n.Events.shareNoChats).font(.lexend(14))
                    }
                }
            }
    }
}
