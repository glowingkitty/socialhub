// Changing who can see one's own post afterwards, share links for single posts and opening a
// post shared by link (docs/specs/posting.md "Share links"). Fixture demo: the sample post
// changes on this device (web fixtures.ts); live: the shared core ops post_audience,
// post_share_link, post_stop_sharing and shared_post_open, media through post_media. A post
// opened by share link opens its author's profile with the post pinned for this visit
// (SharedVisitPost.swift, SocialHubKit `SharedVisit`).
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx (changeAudience, StopSharingDialog),
// PostShare.tsx (create, sessionLinks), frontend/src/lib/shared-post.ts, frontend/src/lib/share-link.ts,
// frontend/src/lib/shared-visit.ts, frontend/src/lib/demo.ts (visitPeople), frontend/src/lib/backend/real.ts, fixtures.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    /// The share link is the author's to make for met and close-friends posts (it carries the
    /// key); public posts can be shared by anyone (web PostShare `canLink`).
    func canShareLink(_ post: Post) -> Bool { post.audience == "public" || isOwnPost(post) }

    /// The Share action shows: public posts and one's own always; someone else's met or
    /// close-friends post only in the fixture demo, where its address goes to one's own chats
    /// (web PostCard `shareable`).
    func showsShareAction(_ post: Post) -> Bool {
        post.audience == "public" || isOwnPost(post) || !(livePostsActive && post.live == true)
    }

    /// Change who can see one's own post; the toast says what happened (web PostCard
    /// `onChange` + `audienceChangeResult`). Throws for the dialog's error line.
    func changePostAudience(_ id: String, to audience: String) async throws {
        let outcome: PublishOutcome
        if livePostsActive, postById(id)?.live == true, let live = guest.live {
            outcome = try await live.changePostAudience(id, audience: audience)
            if let media = liveMedia.removeValue(forKey: id) { postMedia.remove(media) }
            liveMediaFull.remove(id)
            mirrorLive()
        } else {
            outcome = try backend.posts.changeAudience(post: id, to: audience)
        }
        // The post is encrypted again for its new audience: a link made before no longer opens it.
        shareLinks.forget(id)
        notify(PostAudienceCopy.result(outcome, to: audience))
    }

    /// The link made for this post earlier in this app session, if any (web `sessionLinks`).
    func sessionShareLink(_ id: String) -> String? { shareLinks.link(for: id) }

    /// A link for one's own post (or a public one); never logged. Kept for the app session, so
    /// opening Share again shows the same link (no new token on every open).
    func createShareLink(_ id: String) async throws -> String {
        let link: String
        if livePostsActive, postById(id)?.live == true, let live = guest.live {
            link = try await live.postShareLink(id)
            mirrorLive()
        } else {
            link = try backend.posts.shareLink(post: id)
        }
        shareLinks.remember(link, for: id)
        return link
    }

    /// Stops every share link of one's own post (it is re-encrypted with a new key).
    func stopSharingPost(_ id: String) async throws {
        if livePostsActive, postById(id)?.live == true, let live = guest.live {
            try await live.stopSharingPost(id)
            if let media = liveMedia.removeValue(forKey: id) { postMedia.remove(media) }
            liveMediaFull.remove(id)
            mirrorLive()
        } else {
            try backend.posts.stopSharing(post: id)
        }
        // From the panel or the post menu: the session's link is gone too.
        shareLinks.forget(id)
        notify(ShareLinkCopy.stopped)
    }

    // MARK: Opening a link

    /// A share link (`/s/<token>#k=<key>`) opens the author's profile, Posts tab as a list, with
    /// the post pinned at the top (highlighted briefly), then the author's other posts this viewer
    /// may see; back goes to the Posts section. Also without an account; memory only, never saved
    /// (web `startSharedVisit`). A link that no longer works shows its note in the Posts feed. The
    /// same link twice keeps the one shown (universal links can arrive both as a URL and as a
    /// browsing activity).
    func openSharedLink(_ target: ShareLinkTarget) {
        var next = sharedVisit
        guard next.start(target) else { return }
        postMenu = nil
        postDialog = nil
        overlay = .none
        releaseSharedMedia()
        sharedVisit = next
        // The note ("Opening the shared post…", or that the link no longer works) is in the feed.
        if section != .posts { select(.posts) }
        routes[.posts] = []
        mapMode.remove(.posts)
        let visit = next.visit
        Task { await loadSharedVisit(target, visit: visit) }
    }

    /// "Dismiss" (and sign-out): nothing of the link stays in memory.
    func dismissSharedVisit() {
        releaseSharedMedia()
        sharedVisit.dismiss()
    }

    private func releaseSharedMedia() {
        if let shown = sharedVisit.post, let attachments = shown.post.attachments, shown.post.id.hasPrefix("shared-") {
            postMedia.remove(attachments)
        }
    }

    /// The post opened: its author's profile opens on the Posts tab as a list, so the pinned
    /// post is first; the highlight ends after 2.6 s.
    private func finishSharedVisit(_ shown: SharedVisitPost?, visit: Int) {
        guard sharedVisit.finish(shown, visit: visit), let shown else { return }
        let authorId = shown.authorId
        if authorId != "me", person(authorId) == nil {
            visitPeople[authorId] = SharedVisit.visitPerson(id: authorId, username: shown.author.name)
        }
        var views = profileViews[authorId] ?? ProfileViews(postsGrid: false)
        views.tab = .posts
        views.postsGrid = false
        views.postsMap = false
        profileViews[authorId] = views
        if section != .posts { select(.posts) }
        show(.person(authorId))
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(SharedVisit.highlightSeconds))
            self?.sharedVisit.endHighlight(visit: visit)
        }
    }

    private func loadSharedVisit(_ target: ShareLinkTarget, visit: Int) async {
        // Live: the core fetches the ciphertext and opens it with the key on this device.
        if DataMode.live, let live = guest.live, !target.token.hasPrefix("demo_") {
            guard let view = await live.openSharedPost(target) else { return finishSharedVisit(nil, visit: visit) }
            // The username the link came with (never a private name); initials.
            let author = SharedPostAuthor(name: view.author, avatar: nil, avatarId: view.authorId ?? LiveMirror.personPrefix + "shared-\(view.author)")
            finishSharedVisit(SharedVisitPost(post: view.post, author: author, authorId: view.authorId ?? "",
                                              sourceId: view.corePostId), visit: visit)
            await loadSharedMedia(view: view, live: live, visit: visit)
            return
        }
        // Fixture demo: sample links name the sample post (web `demoOpen`).
        guard let post = ShareLinks.demoOpen(target, posts: state.posts) else { return finishSharedVisit(nil, visit: visit) }
        let writer: Person? = post.authorId == state.me.id ? ownPerson : person(post.authorId)
        guard let writer else { return finishSharedVisit(nil, visit: visit) }
        // A shared link shows the public username, never a private name (web `postAuthorName(…, sharedLink)`).
        let author = SharedPostAuthor(name: DisplayName.postAuthor(writer, post: post, sharedLink: true),
                                      avatar: writer.avatar, avatarId: writer.id)
        finishSharedVisit(SharedVisitPost(post: ShareLinks.viewerPost(post), author: author,
                                          authorId: post.authorId == state.me.id ? "me" : post.authorId, sourceId: post.id), visit: visit)
    }

    /// The shared post's media: the thumb first, then the feed size (like a feed card).
    private func loadSharedMedia(view: SharedPostView, live: LiveSession, visit: Int) async {
        let store = postMedia
        var stored: [PostAttachment] = []
        let items = view.media.sorted { $0.index < $1.index }
        for item in items {
            let first = LivePostMediaPlan.card(item)[0]
            guard let data = try? await live.postMedia(post: view.corePostId, index: item.index, part: first),
                  let attachment = try? store.storeLiveFirst(item, part: first, data: data) else { break }
            stored.append(attachment)
        }
        guard !stored.isEmpty else { return }
        guard sharedVisit.visit == visit, var shown = sharedVisit.post else { return store.remove(stored) }
        shown.post.attachments = stored
        sharedVisit.update(shown, visit: visit)
        for (position, item) in items.enumerated() where position < stored.count && LivePostMediaPlan.card(item).count > 1 {
            guard let data = try? await live.postMedia(post: view.corePostId, index: item.index, part: PostMediaPart.feed),
                  let updated = try? await store.storeLive(stored[position], part: .feed, data: data) else { continue }
            stored[position] = updated
            guard sharedVisit.visit == visit, var current = sharedVisit.post else { return }
            current.post.attachments = stored
            sharedVisit.update(current, visit: visit)
            liveMediaRevision += 1
        }
    }
}
