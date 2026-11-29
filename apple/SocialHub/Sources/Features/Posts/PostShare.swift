// Web counterparts: frontend/src/lib/components/PostShare.tsx and PostShare.css,
// frontend/src/lib/post-share-route.ts, frontend/src/lib/fixture-messages.ts,
// frontend/src/lib/share-link.ts (the warning, share links with the key in the fragment).
import SwiftUI
import SocialHubKit

struct SharedPostLink {
    private static let origin = URL(string: "https://socialhub-ui-demo.vercel.app")!

    static func url(for postID: String) -> URL {
        origin.appending(path: "p", directoryHint: .isDirectory).appending(component: postID, directoryHint: .notDirectory)
    }

    static func postID(from url: URL) -> String? {
        let components = url.pathComponents
        guard url.scheme == "https", url.host == origin.host, components.count == 3,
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
    @Environment(\.shellMetrics) private var metrics
    let post: Post

    @State private var selected: Set<String> = []
    @State private var copyStatus = ""
    @State private var confirmation = ""
    @State private var qr: CGImage?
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
        let chats = ChatMessages.recipients(model.state.conversations)
        VStack(alignment: .leading, spacing: 8) {
            Text("Share post").font(.lexend(14, .bold)).accessibilityAddTraits(.isHeader)
            if canLink, !shown.isEmpty { linkRow(shown) }
            if canLink, encrypted, link.isEmpty { createCard }
            if warning, !link.isEmpty { warningCard }
            if own, encrypted, post.sharedByLink == true || !link.isEmpty { activeRow }
            if !canLink {
                Text(ShareLinkCopy.onlyAuthor)
                    .font(.lexend(14.4)).foregroundStyle(theme.muted).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("post-share-only-author")
            }
            if !chats.isEmpty {
                Text("Recent contacts and groups").font(.lexend(14, .bold))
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
                    Button { send(to: chats) } label: { actionLabel("Send") }
                        .buttonStyle(.pressable)
                        .disabled(selected.isEmpty)
                        .opacity(selected.isEmpty ? 0.5 : 1)
                        .accessibilityIdentifier("post-share-send")
                }
                .padding(.leading, metrics.wide ? 0 : 30)
            }
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-share-panel-\(postID)")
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ScrollView(.horizontal) {
                    Text(url)
                        .textSelection(.enabled)
                        .font(.lexend(16))
                        .fixedSize()
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(theme.page, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
                .accessibilityLabel("Post link")
                .accessibilityValue(url)
                .accessibilityIdentifier("post-share-link")
                Button {
                    copyStatus = Pasteboard.copy(url) ? "Copied" : "Couldn’t copy"
                } label: {
                    actionLabel(copyStatus.isEmpty ? "Copy" : copyStatus)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("post-share-copy")
                if let shareURL = URL(string: url) {
                    ShareLink(item: shareURL) {
                        actionLabel("Share via…")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("post-share-system")
                }
            }
            Group {
                if let qr {
                    Image(qr, scale: 1, label: Text("QR code for this post"))
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 156, height: 156)
                        .padding(20)
                        .accessibilityIdentifier("post-share-qr")
                } else {
                    Color.clear.frame(width: 196, height: 196)
                }
            }
            .background(.white, in: RoundedRectangle(cornerRadius: 4))
            .frame(maxWidth: .infinity)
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

    private func recipient(_ chat: Conversation) -> some View {
        let group = chat.personIds.count > 1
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

    private func send(to chats: [Conversation]) {
        let recipients = chats.filter { selected.contains($0.id) }
        guard !recipients.isEmpty else { return }
        // In-app chats get the post's address (no key): only people who can see the post open it.
        model.sendSharedPost(SharedPostLink.url(for: postID), to: recipients.map(\.id))
        let names = ListFormatter.localizedString(byJoining: recipients.map(\.title))
        confirmation = "Sent to \(names)."
        selected.removeAll()
    }
}
