// Post options: the round "Post options" button on a card, its menu (your own post: "Edit post",
// L10n.Posts.paidMark, L10n.Posts.changeAudience, "Delete post"; anyone else's: "Report
// post"), the comment options menu (Report / Delete), the delete confirmations, the report sheet
// (ReportSheet.swift), Edit post (PostEditSheet.swift) and the moderation note on your own posts
// that were not published. Plus the app-model actions behind
// them, on the live core when signed in (Kit LivePosts.swift) or on the demo fixtures (a deleted
// sample post is removed on this device, a reported one is hidden).
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx (options button, status note,
// delete dialog), PostCard.css (.post-options, .post-status), ActionsMenu.tsx (styled like
// ChatActionsMenu.css), ReportDialog.tsx, ReportDialog.css, frontend/src/lib/backend/real.ts and
// fixtures.ts (posts.remove, report, authorPosts), PostComments.tsx (comment options, delete
// dialog), frontend/src/lib/pages/ProfilePage.tsx
// (author page), frontend/src/lib/demo-post-store.ts (registerRemoteMedia)
import SwiftUI
import os
import SocialHubKit

/// A post dialog over the shell.
enum PostDialog: Identifiable, Equatable {
    /// The report sheet (ReportSheet.swift).
    case report(String)
    case delete(String)
    /// "Who can see this post?" (PostAudienceDialog.swift).
    case audience(String)
    case details(String)
    /// "Stop sharing this post by link?".
    case stopSharing(String)
    /// Edit post (PostEditSheet.swift).
    case edit(String)
    case editHistory(String)
    /// A comment under a post: the report sheet, or "Delete this comment?".
    case reportComment(String, Comment)
    case deleteComment(String, Comment)

    var id: String {
        switch self {
        case .report(let post): "report-\(post)" // i18n-ignore: automation identifier
        case .delete(let post): "delete-\(post)" // i18n-ignore: automation identifier
        case .details(let post): "details-\(post)" // i18n-ignore: automation identifier
        case .audience(let post): "audience-\(post)" // i18n-ignore: automation identifier
        case .stopSharing(let post): "stop-sharing-\(post)" // i18n-ignore: automation identifier
        case .edit(let post): "edit-\(post)" // i18n-ignore: automation identifier
        case .editHistory(let post): "edit-history-\(post)" // i18n-ignore: automation identifier
        case .reportComment(_, let comment): "report-comment-\(comment.id)" // i18n-ignore: automation identifier
        case .deleteComment(_, let comment): "delete-comment-\(comment.id)" // i18n-ignore: automation identifier
        }
    }

    var postId: String {
        switch self {
        case .report(let post), .delete(let post), .audience(let post), .details(let post), .stopSharing(let post), .edit(let post), .editHistory(let post),
             .reportComment(let post, _), .deleteComment(let post, _): post
        }
    }
}

/// A menu row that acts at once instead of opening a dialog.
enum PostMenuAction: Equatable {
    /// L10n.Posts.paidMark / L10n.Posts.paidRemove.
    case togglePaid(String)
    case toggleProfilePin(String)
    case download(String)
}

/// One row of the post options menu (web PostCard `actions`).
struct PostMenuItem: Identifiable, Equatable {
    let id: String
    let title: String
    let icon: MenuActionIcon
    var danger = false
    var dialog: PostDialog? = nil
    var action: PostMenuAction? = nil

    /// Own posts: edit, the paid partnership label, change who can see it, stop sharing (shared
    /// met or close-friends posts) and delete; someone else's: report (web PostCard `actions`).
    @MainActor
    static func items(for post: Post, model: AppModel) -> [PostMenuItem] {
        var items: [PostMenuItem] = []
        if post.editedAt != nil && (post.status == nil || post.status == "published") {
            items.append(PostMenuItem(id: "history", title: L10n.Posts.editHistory, icon: .history, dialog: .editHistory(post.id)))
        }
        if model.sharedVisit.post?.post.id == post.id || PublicPreviewAPI.isPublicAuthor(post.authorId) {
            return items
        }
        guard model.isOwnPost(post) else {
            return items + [PostMenuItem(id: "report", title: L10n.Posts.reportPost, icon: .report, danger: true, dialog: .report(post.id))]
        }
        let count = items.count
        items += [
            PostMenuItem(id: "edit", title: EditCopy.menuItem, icon: .edit, dialog: .edit(post.id)),
            PostMenuItem(id: "paid", title: PaidPartnershipCopy.menuItem(paid: post.paidPartnership == true), icon: .paid, action: .togglePaid(post.id)),
        ]
        if post.poll == nil {
            items.append(PostMenuItem(id: "audience", title: PostAudienceCopy.menuItem, icon: .audience, dialog: .audience(post.id)))
        }
        if post.status == nil || post.status == "published" {
            items.insert(PostMenuItem(id: "profile-pin",
                                      title: post.profilePinnedAt == nil ? L10n.Posts.pinProfile : L10n.Posts.unpinProfile,
                                      icon: .pin, action: .toggleProfilePin(post.id)), at: count + 1)
        }
        if post.sharedByLink == true && post.audience != "public" {
            items.append(PostMenuItem(id: "stop-sharing", title: ShareLinkCopy.menuItem, icon: .unlink, dialog: .stopSharing(post.id)))
        }
        if let title = model.postDownloadTitle(post) {
            items.append(PostMenuItem(id: "download", title: title, icon: .download, action: .download(post.id)))
        }
        items.append(PostMenuItem(id: "delete", title: L10n.Posts.deletePost, icon: .delete, danger: true, dialog: .delete(post.id)))
        return items
    }

    /// A comment's options (web PostComments `actionsFor`): Report (others' comments) and Delete
    /// (the post's author any comment, a commenter their own).
    @MainActor
    static func items(for comment: Comment, postId: String, model: AppModel) -> [PostMenuItem] {
        let ownPost = model.postById(postId).map(model.isOwnPost) ?? false
        return CommentCopy.actions(own: model.isOwnComment(comment), ownPost: ownPost).map { id in
            id == "report"
                ? PostMenuItem(id: "report-comment", title: CommentCopy.report, icon: .report, danger: true, dialog: .reportComment(postId, comment))
                : PostMenuItem(id: "delete-comment", title: CommentCopy.delete, icon: .delete, danger: true, dialog: .deleteComment(postId, comment))
        }
    }

    @MainActor
    func run(_ model: AppModel) {
        model.postMenu = nil
        model.commentMenu = nil
        if let dialog { model.postDialog = dialog }
        switch action {
        case .togglePaid(let id): model.togglePaidPartnership(id)
        case .toggleProfilePin(let id): model.toggleProfilePin(id)
        case .download(let id): model.downloadPostMedia(id)
        case nil: break
        }
    }
}

/// Anchor of the options button whose menu is open (the shell positions the menu under it).
struct PostMenuAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

// MARK: App model

extension AppModel {
    func postForAction(_ id: String) -> Post? {
        if let shared = sharedVisit.post?.post, shared.id == id { return shared }
        return postById(id)
    }

    /// Signed in on the live core: posts come from the account's feed.
    var livePostsActive: Bool { guest.live?.isSignedIn == true }

    func isOwnPost(_ post: Post) -> Bool { post.authorId == state.me.id }

    /// The sample posts labelled "Dummy" (live guests) have nothing to delete or report.
    func canManagePost(_ post: Post) -> Bool {
        !(GuestPreviewLabel.enabled && fixtures.posts.contains { $0.id == post.id })
    }

    private func isLive(_ id: String) -> Bool { livePostsActive && postById(id)?.live == true }

    /// Reloads the account's feed (Posts screen appears; web `posts.refresh`).
    func refreshLivePosts() async {
        guard let live = guest.live, live.isSignedIn else { return }
        // The newest posts of the last visit first (offline: until the network is back).
        restoreFeedCache()
        do { try await live.refreshFeed() } catch { return }
        // A refreshed feed tries failed media again, gone media included (web: registering again).
        liveMediaGone.removeAll()
        retryLiveMediaAfterUnlock()
        mirrorLive()
        scheduleFeedCacheSave()
        // "Around you" shows upcoming events: keep them fresh with the feed (web real.ts).
        refreshEvents()
    }

    /// The server has older feed pages than the loaded ones ("Show more posts" loads them; there
    /// is no automatic load-older, web PostsPage `paging.hasOlder`).
    var liveHasOlderPosts: Bool { livePostsActive && guest.live?.feedCursor != nil }

    /// The next older feed page (web `posts.loadOlder`), only on "Show more posts".
    func loadOlderLivePosts() async throws {
        guard let live = guest.live, live.isSignedIn else { return }
        try await live.loadOlderPosts()
        mirrorLive()
    }

    /// Reads the images of the next posts before they scroll in: the feed size for cards, the
    /// thumb for grid tiles (web PostsOverview `prefetchImages`). Fixture photos come from the
    /// asset catalogue and need nothing.
    func prefetchPostImages(_ posts: [Post], grid: Bool) {
        for post in posts {
            guard let first = (postById(post.id) ?? post).attachments?.first else { continue }
            LocalPostImage.prefetch(postMedia, first, grid ? .thumb : .feed)
        }
    }

    func deletePost(_ id: String) async throws {
        if isLive(id), let live = guest.live {
            try await live.deletePost(id)
            if let media = liveMedia.removeValue(forKey: id) { postMedia.remove(media) }
            for key in authorPosts.keys { authorPosts[key]?.removeAll { $0.id == id } }
            mirrorLive()
        } else {
            let removed = try backend.posts.remove(post: id)
            if let removed { removeDemoPostMedia(removed) }
        }
        notify(DeletePostCopy.done)
    }

    /// Sends a post report; the post disappears from this person's feed.
    /// The older report dialog's path (eleven reasons and a note), kept for the core's `reason`
    /// reports; posts and comments now use the report sheet (AppModel+Moderation.swift `reportAs`).
    func reportPost(_ id: String, reason: ReportReason, note: String) async throws {
        let request = ReportRequest(kind: .post, id: id, reason: reason, note: note)
        let restricted: Bool
        if isLive(id), let live = guest.live {
            restricted = try await live.report(request)
            for key in authorPosts.keys { authorPosts[key]?.removeAll { $0.id == id } }
            mirrorLive()
        } else {
            restricted = try backend.posts.report(request)
        }
        notify(ReportCopy.toast(restricted: restricted))
    }

    /// Publishes on the live core (web PostComposer `publish` + real.ts): the media usually
    /// uploaded while the post was written; `progress` drives the posting bar. A blocked post
    /// isn't stored and shows no toast (the composer keeps it with the warning); a held one says
    /// so in the composer; a shared one shows "Post shared.".
    func publishLivePost(text: String, audience: String, location: PostLocation?, media: [PreparedPostMedia],
                         paidPartnership: Bool? = nil, scheduleAt: Date? = nil, poll: PostPollDefinition? = nil,
                         draftId: String? = nil,
                         progress: @escaping @MainActor (PostingStage) -> Void) async throws -> PublishOutcome {
        guard let live = guest.live else { throw CoreError.accountRequired }
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(5000))
        let outcome = try await live.publishPost(text: clean, audience: audience, location: location, media: media,
                                                 paidPartnership: paidPartnership, scheduleAt: scheduleAt, poll: poll,
                                                 draftId: draftId, progress: progress)
        mirrorLive()
        // Blocked: the composer keeps it; looks like paid promotion: the composer asks first.
        if scheduleAt != nil || outcome.blocked || outcome.needsPaidAnswer { return outcome }
        if !outcome.id.isEmpty { markPostPublished(outcome.id) }
        if !outcome.held { notify(ComposerCopy.shared) }
        return outcome
    }

    /// Live mode: loads one person's posts page for their profile (own posts include their
    /// moderation state).
    func loadAuthorPosts(_ personId: String) async {
        // An online guest reads a connection's met posts through the core like an account
        // (Marco, 6 Dec 2026); an offline guest sees the public posts.
        let reads = guest.live?.isSignedIn == true || guest.live?.status?.guestOnline == true
        if personId.hasPrefix(PublicPreviewAPI.personPrefix) || PublicPreviewAPI.isPublicAuthor(personId) || !reads {
            guard let list = await publicAuthorPosts(personId) else { return }
            authorPosts[personId] = list
            return
        }
        guard let live = guest.live else { return }
        guard let list = try? await live.authorPosts(personId) else { return }
        guard !Task.isCancelled else { return }
        authorPosts[personId] = list
        loadLiveMedia()
    }

    /// The posts a profile's Posts tab chooses from: the feed plus that person's posts page.
    func profilePosts(_ personId: String) -> [Post] {
        _ = liveMediaRevision
        // People you blocked are left out (web ProfilePosts `isBlocked`).
        guard let extra = authorPosts[personId], !extra.isEmpty else { return withoutBlocked(state.posts) }
        let known = Set(state.posts.map(\.id))
        return withoutBlocked(state.posts) + withoutBlocked(extra).filter { !known.contains($0.id) }.map { post in
            var copy = post
            if let media = liveMedia[post.id], !media.isEmpty { copy.attachments = media }
            return copy
        }
    }

    /// Decrypts live posts' media through the core once per post and keeps the files for this
    /// launch (web `registerRemoteMedia`): the thumb first (grid; its size reserves the card's
    /// space), then the feed size for cards. The full photo or the video waits for the viewer.
    func loadLiveMedia() {
        // Locked device (a call or a push woke the app in the background): decrypted media is
        // written with complete file protection, which the system refuses until the device is
        // unlocked. Nothing is tried, so nothing is marked failed; `retryLiveMediaAfterUnlock`
        // loads it once protected data is available again (Marco, 12 Dec 2026: every post photo
        // stayed a grey placeholder for the rest of the session).
        guard ProtectedData.available else { return }
        let itemsByPost = publicPostMedia.merging(guest.live?.postMediaItems ?? [:]) { _, signedIn in signedIn }
        for (postId, items) in itemsByPost
        where liveMedia[postId] == nil && !liveMediaLoading.contains(postId) && !liveMediaFailed.contains(postId) {
            liveMediaLoading.insert(postId)
            let store = postMedia
            Task {
                let sorted = items.filter { $0.audioClip == nil }.sorted(by: { $0.index < $1.index })
                var stored: [PostAttachment] = []
                do {
                    for item in sorted {
                        let first = LivePostMediaPlan.card(item)[0]
                        let data = try await postMediaBytes(post: postId, index: item.index, part: first)
                        stored.append(try store.storeLiveFirst(item, part: first, data: data))
                    }
                    liveMedia[postId] = stored
                    liveMediaAttempts[postId] = nil
                    liveMediaUnavailable.remove(postId)
                    liveMediaRevision += 1
                } catch {
                    store.remove(stored)
                    liveMediaFailedOnce(postId, error)
                }
                liveMediaLoading.remove(postId)
                guard liveMedia[postId] != nil else { return }
                mirrorLive()
                scheduleFeedCacheSave()
                // Feed sizes replace the thumbs in the cards (the thumb stays underneath).
                for (position, item) in sorted.enumerated() where LivePostMediaPlan.card(item).count > 1 {
                    guard let attachments = liveMedia[postId], attachments.indices.contains(position),
                          let data = try? await postMediaBytes(post: postId, index: item.index, part: PostMediaPart.feed),
                          (try? await store.storeLive(attachments[position], part: .feed, data: data)) != nil else { continue }
                    liveMediaRevision += 1
                }
                scheduleFeedCacheSave()
            }
        }
    }

    nonisolated static let postMediaLog = Logger(subsystem: "dev.socialhub.app", category: "post-media")

    /// A post's thumbs failed: tried again after 2 s and 8 s, then "not available" (Try again).
    /// Media the server no longer has says so at once. A failure while the device locked (the
    /// files can't be written) is not counted: it loads again after unlocking.
    func liveMediaFailedOnce(_ postId: String, _ error: Error) {
        guard ProtectedData.available else { return }
        let attempt = (liveMediaAttempts[postId] ?? 0) + 1
        liveMediaAttempts[postId] = attempt
        let gone = LiveMediaRetry.gone(String(describing: error))
        Self.postMediaLog.error("post media failed (attempt \(attempt), gone \(gone)): \(CoreErrors.code(error), privacy: .public)") // i18n-ignore: log
        if gone { liveMediaGone.insert(postId) }
        liveMediaFailed.insert(postId)
        guard !gone, let delay = LiveMediaRetry.delay(afterAttempt: attempt) else {
            liveMediaUnavailable.insert(postId)
            return
        }
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, self.liveMediaFailed.contains(postId), !self.liveMediaGone.contains(postId) else { return }
            self.liveMediaFailed.remove(postId)
            self.loadLiveMedia()
        }
    }

    /// The card's Try again: three more attempts.
    func retryLiveMedia(_ postId: String) {
        liveMediaAttempts[postId] = nil
        liveMediaGone.remove(postId)
        liveMediaFailed.remove(postId)
        liveMediaUnavailable.remove(postId)
        loadLiveMedia()
    }

    /// Unlocked, back in the foreground or a refreshed feed: posts that failed for a passing
    /// reason try again, and the views read their files again (a file can't be read while the
    /// device is locked).
    func retryLiveMediaAfterUnlock() {
        guard ProtectedData.available else { return }
        let retry = liveMediaFailed.subtracting(liveMediaGone)
        liveMediaFailed.subtract(retry)
        for id in retry { liveMediaAttempts[id] = nil }
        liveMediaUnavailable.subtract(retry)
        liveMediaRevision += 1
        loadLiveMedia()
    }

    /// The viewer opened a live post: fetch its full photos, or the video and its full poster
    /// (web `loadFullMedia`), once per launch.
    func loadFullLiveMedia(_ postId: String) {
        guard ProtectedData.available, let items = guest.live?.postMediaItems[postId] ?? publicPostMedia[postId],
              liveMedia[postId] != nil, !liveMediaFull.contains(postId) else { return }
        liveMediaFull.insert(postId)
        let store = postMedia
        Task {
            for (position, item) in items.filter { $0.audioClip == nil }.sorted(by: { $0.index < $1.index }).enumerated() {
                for part in LivePostMediaPlan.viewer(item) {
                    if part == .full, publicVideoURL(post: postId, position: position) != nil { continue }
                    guard let attachments = liveMedia[postId], attachments.indices.contains(position) else { return }
                    do {
                        let data = try await postMediaBytes(post: postId, index: item.index, part: part)
                        let updated = try await store.storeLive(attachments[position], part: part, data: data)
                        if updated != attachments[position] {
                            liveMedia[postId]?[position] = updated
                            mirrorLive()
                        }
                        liveMediaRevision += 1
                        scheduleFeedCacheSave()
                    } catch {
                        // Try again the next time the viewer opens it.
                        liveMediaFull.remove(postId)
                        return
                    }
                }
            }
        }
    }

    func postMediaBytes(post: String, index: Int, part: PostMediaPart) async throws -> Data {
        if let live = guest.live, live.isSignedIn, live.postMediaItems[post] != nil {
            if let snapshot = feedCacheSaved, snapshot.account == live.status?.accountId,
               let cached = snapshot.posts.first(where: { $0.id == post }),
               let current = live.posts?.first(where: { $0.id == post }),
               cached.revision == current.revision, cached.audience == current.audience,
               snapshot.mediaItems[post] == live.postMediaItems[post],
               let bytes = snapshot.media[FeedSnapshot.mediaKey(post, index, part)] {
                return bytes
            }
            return try await live.postMedia(post: post, index: index, part: part)
        }
        return try await publicMediaBytes(post: post, index: index, part: part)
    }

    /// Signed out: forget the feed's decrypted media and the posts pages.
    func forgetLivePosts() {
        clearFeedCache()
        postMedia.remove(liveMedia.values.flatMap { $0 })
        postMedia.wipeLive()
        liveMedia = [:]
        publicPostMedia = [:]
        liveMediaFailed = []
        liveMediaAttempts = [:]
        liveMediaGone = []
        liveMediaUnavailable = []
        liveMediaFull = []
        // An unfinished post belongs to this account (web real.ts signOut → discardPostDraft).
        postDraft.clear()
        postDraftDiscarded += 1
        authorPosts = [:]
        referencedPosts = [:]
        postMenu = nil
        postDialog = nil
        // A post opened by share link and its author were for this visit only.
        dismissSharedVisit()
        visitPeople = [:]
    }
}

// MARK: Card parts

/// The round 40pt "Post options" button (three dots) at the top right of a card header.
struct PostOptionsButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    /// Full-screen viewer: top right, drawn exactly like the close button (44pt circle, surface
    /// fill, accent glyph). Web `.viewer-options`.
    var viewer = false

    var body: some View {
        let open = model.postMenu == post.id
        Button {
            Haptics.tap()
            withAnimation(.easeOut(duration: 0.16)) {
                model.commentMenu = nil
                model.postMenu = open ? nil : post.id
            }
        } label: {
            if RefinedDesign.isOn {
                refinedLook(open: open)
            } else if viewer {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 44, height: 44)
                    .background(theme.surface, in: Circle())
                    .contentShape(Circle())
            } else {
                HStack(spacing: 2.3) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 3.2, height: 3.2) }
                }
                .frame(width: 18, height: 18)
                .foregroundStyle(open ? theme.ink : theme.muted)
                .frame(width: 40, height: 40)
                .background(Circle().fill(open ? theme.accentSoft : theme.surfaceSoft))
                .shadow(color: theme.shadow, radius: 4, x: 0, y: 3)
                .contentShape(Circle())
            }
        }
        .buttonStyle(.pressable)
        .anchorPreference(key: PostMenuAnchorKey.self, value: .bounds) { open ? $0 : nil }
        .accessibilityLabel(L10n.Posts.a11yPostOptions)
        .accessibilityValue(open ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
        .accessibilityIdentifier("post-options-\(post.id)")
    }

    /// Three dots without a plate on the card, on a dark round button over a picture.
    private func refinedLook(open: Bool) -> some View {
        RefinedIcon(.ellipsis, size: viewer ? 24 : 20)
            .foregroundStyle(viewer ? Color.white : open ? theme.ink : theme.muted)
            .frame(width: viewer ? 52 : 44, height: viewer ? 52 : 44)
            .background(viewer ? RefinedViewerColors.round : Color.clear, in: Circle())
            .contentShape(Circle())
    }
}

/// The menu card under the options button (web ActionsMenu, styled like the chat menu).
struct PostActionsMenu: View {
    @Environment(\.theme) private var theme
    let items: [PostMenuItem]
    var label = L10n.Posts.a11yPostOptions
    var menuIdentifier = "post-actions-menu"
    var itemPrefix = "post-menu-"
    let choose: (PostMenuItem) -> Void

    static let width: CGFloat = 220
    static func height(_ count: Int) -> CGFloat { CGFloat(count) * 44 + 12 }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                Button {
                    Haptics.tap()
                    choose(item)
                } label: {
                    HStack(spacing: 10) {
                        StrokeGlyph(path: item.icon.path, size: 20)
                            .foregroundStyle(item.danger ? Color.hex(0xc62f2f) : item.icon == .pin ? ChatActionStyle.color(.pin) : theme.ink)
                        Text(item.title).font(.lexend(14.4, .semibold))
                            .foregroundStyle(item.danger ? Color.hex(0xc62f2f) : theme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(item.title)
                .accessibilityIdentifier(itemPrefix + item.id)
            }
        }
        .padding(6)
        .frame(width: Self.width)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.ink.opacity(0.22), radius: 20, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(menuIdentifier)
    }
}

/// A compact action menu attached to the button that opened it (web ActionsMenu).
struct AnchoredActionsMenu: View {
    let buttonFrame: CGRect
    let label: String
    let identifier: String
    let items: [PostMenuItem]
    var above = false
    let close: () -> Void
    let choose: (PostMenuItem) -> Void

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let button = buttonFrame.offsetBy(dx: -origin.x, dy: -origin.y)
            let width = PostActionsMenu.width
            let height = PostActionsMenu.height(items.count)
            let x = max(8, min(button.maxX - width, proxy.size.width - width - 8))
            let below = button.maxY + 6
            let above = button.minY - height - 6
            let preferred = self.above || below + height > proxy.size.height - 8 ? above : below
            let y = max(8, min(preferred, proxy.size.height - height - 8))
            ZStack(alignment: .topLeading) {
                OverlayBackdrop(close: close)
                PostActionsMenu(items: items, label: label, menuIdentifier: identifier, itemPrefix: "", choose: choose)
                    .offset(x: x, y: y)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .accessibilityAction(.escape, close)
        .accessibilityAddTraits(.isModal)
    }
}

struct PostMenuLayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let anchor: Anchor<CGRect>?
    /// The refined viewer has no details button of its own: "Details" comes first in its menu.
    var details = false

    /// The open menu's rows: a post's, or a comment's (web ActionsMenu "Comment options").
    private var items: [PostMenuItem]? {
        if let id = model.postMenu, let post = model.postForAction(id) {
            let items = PostMenuItem.items(for: post, model: model)
            guard details else { return items }
            // Like the web viewer: details for everyone, and a report where today's viewer offers one.
            let report = !model.guest.active && !model.isOwnPost(post) && model.canManagePost(post)
            return [PostMenuItem(id: "details", title: L10n.Posts.details, icon: .audience, dialog: .details(post.id))]
                + (report ? items.filter { $0.id == "report" } : [])
        }
        if let target = model.commentMenu { return PostMenuItem.items(for: target.comment, postId: target.postId, model: model) }
        return nil
    }

    var body: some View {
        GeometryReader { proxy in
            if let anchor, let items, !items.isEmpty {
                let button = proxy[anchor]
                let height = PostActionsMenu.height(items.count)
                let x = min(max(8, button.maxX - PostActionsMenu.width), proxy.size.width - PostActionsMenu.width - 8)
                let below = button.maxY + 6
                let y = below + height + 8 <= proxy.size.height ? below : max(8, button.minY - height - 6)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.32).contentShape(Rectangle())
                        .onTapGesture { model.postMenu = nil; model.commentMenu = nil }
                        .accessibilityHidden(true)
                    PostActionsMenu(items: items, label: model.commentMenu == nil ? L10n.Posts.a11yPostOptions : L10n.Posts.a11yCommentOptionsMenu) { item in
                        item.run(model)
                    }
                    .offset(x: x, y: y)
                    .transition(.opacity.combined(with: .scale(scale: reduced ? 1 : 0.96, anchor: .topTrailing)))
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(anchor != nil)
        .animation(Motion.small(reduced: reduced), value: model.postMenu != nil || model.commentMenu != nil)
        .onKeyPress(.escape) {
            guard anchor != nil else { return .ignored }
            model.postMenu = nil
            model.commentMenu = nil
            return .handled
        }
    }
}

/// Post menus, dialogs and legal pages for cards shown in a cover (the map's posts dialog):
/// the shell's layers sit under the cover, so the cover shows its own while it is open.
struct PostActionsHost: ViewModifier {
    var onPostHidden: (String) -> Void = { _ in }
    /// Puts "Details" first in a post's menu (the refined viewer).
    var details = false
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    func body(content: Content) -> some View {
        content
            .blur(radius: model.postMenu != nil || model.commentMenu != nil ? 7 : 0)
            .animation(Motion.small(reduced: reduced), value: model.postMenu != nil || model.commentMenu != nil)
            .overlayPreferenceValue(PostMenuAnchorKey.self) { anchor in PostMenuLayer(anchor: anchor, details: details) }
            .overlay {
                ZStack {
                    if let dialog = model.postDialog {
                        PostDialogLayer(dialog: dialog, onPostHidden: onPostHidden).id(dialog.id).transition(.opacity)
                    }
                    if let doc = model.guest.legalDoc {
                        LegalDocumentView(doc: doc, section: model.guest.legalSection, open: { model.guest.openLegal($0) }, close: {
                            withAnimation(Motion.small(reduced: reduced)) { model.guest.closeLegal() }
                        })
                        .id(doc)
                        .zIndex(1)
                    }
                }
                .animation(Motion.fade, value: model.postDialog)
                .animation(Motion.fade, value: model.guest.legalDoc)
            }
            .onAppear { model.postActionCovers += 1 }
            .onDisappear {
                model.postActionCovers = max(0, model.postActionCovers - 1)
                model.postMenu = nil
                model.commentMenu = nil
            }
    }
}

/// "Not published." / "Waiting for review." … on your own post (web `.post-status`), with
/// the "Community Guidelines" link.
struct PostStatusNoteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let note: PostStatusNote
    let postId: String

    var body: some View {
        var title = AttributedString(note.title)
        title.font = Font.lexend(13.6, .bold)
        var text = title + AttributedString(" \(note.detail) ")
        text.append(LegalLinkRun.make(.guidelines))
        return Text(text)
            .font(.lexend(13.6))
            .lineSpacing(4)
            .foregroundStyle(theme.ink)
            .tint(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accentSoft))
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .environment(\.openURL, LegalLinkRun.action(model))
            // Read as one sentence (`note.text`); the link stays its own element.
            .accessibilityIdentifier("post-status-\(postId)")
    }
}

/// An underlined "Community Guidelines" (or other legal) link run inside a Text; the
/// `socialhub-legal://` URL opens the document over the app.
enum LegalLinkRun {
    static func make(_ doc: LegalDoc) -> AttributedString {
        var link = AttributedString(doc.title)
        link.link = LegalLink.url(doc)
        link.underlineStyle = Text.LineStyle.single
        return link
    }

    @MainActor
    static func action(_ model: AppModel) -> OpenURLAction {
        OpenURLAction { url in
            guard url.scheme == LegalLink.scheme, let doc = LegalDoc(rawValue: url.host ?? "") else { return .systemAction }
            model.guest.openLegal(doc, section: url.fragment)
            return .handled
        }
    }
}

// MARK: Dialogs

/// The post dialog the shell shows (report or delete).
struct PostDialogLayer: View {
    @Environment(AppModel.self) private var model
    let dialog: PostDialog
    var onPostHidden: (String) -> Void = { _ in }

    var body: some View {
        let close = { model.postDialog = nil }
        switch dialog {
        case .report(let id):
            if let post = model.postById(id) {
                let author = model.person(post.authorId).map { DisplayName.postAuthor($0, post: post) } ?? ""
                ReportSheet(noun: .post, encrypted: post.audience != "public", authorName: author,
                            canBlock: model.canManagePost(post) && !model.isOwnPost(post),
                            report: { try await model.reportAs(id, parent: nil, text: post.text, revision: post.revision, category: $0) },
                            humanReview: { try await model.requestHumanReview($0, postId: id) },
                            hide: { try await model.hideReported(id, parent: nil) },
                            onClose: { gone, block in
                                close()
                                model.finishReport(id, parent: nil, gone: gone, block: block ? post.authorId : nil)
                                if gone || block { onPostHidden(id) }
                            },
                            lookup: { try await model.postReportReceipt(post) })
                .id("\(post.id)/\(post.revision ?? 0)")
            }
        case .reportComment(let postId, let comment):
            let post = model.postById(postId)
            ReportSheet(noun: .comment, encrypted: post.map { $0.audience != "public" } ?? true, authorName: comment.author,
                        canBlock: comment.authorId != nil && !model.isOwnComment(comment),
                        report: { try await model.reportAs(comment.id, parent: postId, text: comment.text, revision: nil, category: $0) },
                        humanReview: { try await model.requestHumanReview($0, postId: postId) },
                        hide: { try await model.hideReported(comment.id, parent: postId) },
                        onClose: { gone, block in
                            close()
                            model.finishReport(comment.id, parent: postId, gone: gone, block: block ? comment.authorId : nil)
                        })
        case .deleteComment(let postId, let comment):
            DeleteCommentDialog(own: model.isOwnComment(comment), author: comment.author, close: close) {
                try await model.deleteComment(postId, comment)
            }
        case .edit(let id):
            if let post = model.postById(id) {
                PostEditSheet(post: post, close: close)
            }
        case .editHistory(let id):
            if let post = model.postForAction(id) {
                PostEditHistorySheet(post: post, close: close)
            }
        case .delete(let id):
            DeletePostDialog(close: close) { try await model.deletePost(id) }
        case .details(let id):
            if let post = model.postById(id) {
                PostDetailsDialog(post: post, close: close)
            }
        case .audience(let id):
            if let post = model.postById(id) {
                PostAudienceDialog(current: post.audience, close: close) { audience in
                    try await model.changePostAudience(id, to: audience)
                }
            }
        case .stopSharing(let id):
            StopSharingDialog(close: close) { try await model.stopSharingPost(id) }
        }
    }
}

/// Backdrop plus a 540pt card with a sticky action bar (web `Modal` + `.report-dialog`).
struct PostDialogCard<Content: View, Actions: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let label: String
    let identifier: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content
    @ViewBuilder let actions: () -> Actions
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                    .overlay(Color.black.opacity(0.4))
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    // Scrolls only when the dialog is taller than the screen (the keyboard is open).
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) { content() }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding([.horizontal, .top], 20)
                            .padding(.bottom, 4)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: contentHeight > 0 ? contentHeight : .infinity)
                    HStack(spacing: 10) {
                        Spacer(minLength: 0)
                        actions()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                    .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
                }
                .frame(maxWidth: min(540, proxy.size.width - 32))
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.ink.opacity(0.24), radius: 25, x: 0, y: 18)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
                .accessibilityAddTraits(.isModal)
                // Only limits the height: before the background, short dialogs filled the screen.
                .frame(maxHeight: proxy.size.height - 32)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .tint(theme.accent)
        .environment(\.openURL, LegalLinkRun.action(model))
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .holdsSectionModal()
    }
}

struct PostDialogTitle: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

/// "Delete this post?" with "Keep post" / "Delete post" (web PostCard delete dialog).
struct DeletePostDialog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    let confirm: () async throws -> Void
    @State private var deleting = false

    var body: some View {
        PostDialogCard(label: L10n.Posts.deletePost, identifier: "post-delete-dialog", close: { if !deleting { close() } }) {
            PostDialogTitle(text: DeletePostCopy.title)
            Text(DeletePostCopy.body)
                .font(.lexend(13.6)).foregroundStyle(theme.muted).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        } actions: {
            ChatDialogButton(title: DeletePostCopy.keep, identifier: "post-delete-keep", action: close)
                .disabled(deleting)
            ChatDialogButton(title: deleting ? DeletePostCopy.deleting : DeletePostCopy.confirm, kind: .primary,
                             identifier: "post-delete-confirm") {
                guard !deleting else { return }
                deleting = true
                Task { @MainActor in
                    do {
                        try await confirm()
                        close()
                    } catch {
                        // The dialog stays open; the toast says it failed (web notify).
                        deleting = false
                        model.notify(DeletePostCopy.failed)
                    }
                }
            }
            .disabled(deleting)
            .opacity(deleting ? 0.6 : 1)
        }
    }
}

/// "Delete this comment?" with "Keep comment" / "Delete comment" (web PostComments delete dialog).
struct DeleteCommentDialog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let own: Bool
    let author: String
    let close: () -> Void
    let confirm: () async throws -> Void
    @State private var deleting = false

    var body: some View {
        PostDialogCard(label: CommentCopy.delete, identifier: "comment-delete-dialog", close: { if !deleting { close() } }) {
            PostDialogTitle(text: CommentCopy.deleteTitle)
            Text(CommentCopy.deleteBody(own: own, author: author))
                .font(.lexend(13.6)).foregroundStyle(theme.muted).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        } actions: {
            ChatDialogButton(title: CommentCopy.keep, identifier: "comment-delete-keep", action: close)
                .disabled(deleting)
            ChatDialogButton(title: deleting ? CommentCopy.deleting : CommentCopy.delete, kind: .primary,
                             identifier: "comment-delete-confirm") {
                guard !deleting else { return }
                deleting = true
                Task { @MainActor in
                    do {
                        try await confirm()
                        close()
                        model.notify(CommentCopy.deleted)
                    } catch {
                        deleting = false
                        model.notify(CommentCopy.deleteFailed)
                    }
                }
            }
            .disabled(deleting)
            .opacity(deleting ? 0.6 : 1)
        }
    }
}

/// L10n.Posts.reportPost: eleven reasons, an optional note, what leaves the device, Cancel / Send report
/// (web ReportDialog.tsx; profile and message reports reuse it with another `kind`).
struct ReportPostDialog: View {
    @Environment(\.theme) private var theme
    var kind: ReportKind = .post
    /// "event" or "project" instead of "post" (same kind for the server).
    var noun: String? = nil
    let encrypted: Bool
    let close: () -> Void
    let send: (ReportReason, String) async throws -> Void
    @State private var reason: ReportReason?
    @State private var note = ""
    @State private var sending = false
    @State private var error = ""

    var body: some View {
        PostDialogCard(label: ReportCopy.title(kind, noun: noun), identifier: "report-dialog", close: { if !sending { close() } }) {
            PostDialogTitle(text: ReportCopy.title(kind, noun: noun))
            Text(ReportCopy.legend)
                .font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                reasons(columns: 2).frame(minWidth: 460)
                reasons(columns: 1)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(ReportCopy.noteLabel)
                    .font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                TextField("", text: $note, axis: .vertical)
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    .lineLimit(2...6)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel(ReportCopy.noteLabel)
                    .accessibilityIdentifier("report-note")
                    .onChange(of: note) { _, value in
                        if value.count > ReportCopy.noteLimit { note = String(value.prefix(ReportCopy.noteLimit)) }
                    }
            }
            .padding(.top, 12)
            disclosure.padding(.top, 12)
            if !error.isEmpty {
                Text(error)
                    .font(.lexend(14.4)).foregroundStyle(Color.hex(0xc62f2f))
                    .padding(.top, 10)
                    .accessibilityIdentifier("report-error")
            }
        } actions: {
            ChatDialogButton(title: ReportCopy.cancel, identifier: "report-cancel", action: close)
                .disabled(sending)
            ChatDialogButton(title: sending ? ReportCopy.sending : ReportCopy.send, kind: .primary, identifier: "report-send") {
                submit()
            }
            .disabled(reason == nil || sending)
            .opacity(reason == nil || sending ? 0.5 : 1)
        }
    }

    private func reasons(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: columns),
                  alignment: .leading, spacing: 2) {
            ForEach(ReportReason.offered(for: kind), id: \.self) { item in
                ReportReasonRow(label: item.label, selected: reason == item) { reason = item }
                    .accessibilityIdentifier("report-reason-\(item.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ReportCopy.legend)
    }

    private var disclosure: some View {
        var text = AttributedString(ReportCopy.disclosure(kind, encrypted: encrypted, noun: noun) + " ")
        text.append(LegalLinkRun.make(.guidelines))
        return Text(text)
            .font(.lexend(13.6))
            .lineSpacing(4)
            .foregroundStyle(theme.muted)
            .tint(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("report-disclosure")
    }

    private func submit() {
        guard let reason, !sending else { return }
        sending = true
        error = ""
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            do {
                try await send(reason, text)
                close()
            } catch {
                self.error = ReportCopy.failure(error)
                sending = false
            }
        }
    }
}

/// A custom radio row: an 18pt ring that fills with the accent when chosen.
private struct ReportReasonRow: View {
    @Environment(\.theme) private var theme
    let label: String
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().strokeBorder(selected ? theme.accent : theme.muted, lineWidth: 1.5)
                    if selected { Circle().fill(theme.accent).padding(4) }
                }
                .frame(width: 18, height: 18)
                Text(label).font(.lexend(15.2)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
