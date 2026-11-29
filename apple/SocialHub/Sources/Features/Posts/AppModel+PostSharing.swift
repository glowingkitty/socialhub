// Changing who can see one's own post afterwards, share links for single posts and opening a
// post shared by link (docs/specs/posting.md "Share links"). Fixture demo: the sample post
// changes on this device (web fixtures.ts); live: the shared core ops post_audience,
// post_share_link, post_stop_sharing and shared_post_open, media through post_media.
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx (changeAudience, StopSharingDialog),
// PostShare.tsx (create, sessionLinks), frontend/src/lib/shared-post.ts, frontend/src/lib/share-link.ts,
// frontend/src/lib/pages/SharedPostPage.tsx, frontend/src/lib/backend/real.ts, fixtures.ts
import SwiftUI
import SocialHubKit

/// The link viewer's state: the link (with its key, in memory only) and what it opened to.
struct SharedLinkPage: Identifiable, Equatable {
    enum Phase: Equatable {
        case loading
        case ready(Post, author: SharedPostAuthor)
        case expired
    }

    let id = UUID()
    let target: ShareLinkTarget
    var phase: Phase = .loading

    static func == (lhs: SharedLinkPage, rhs: SharedLinkPage) -> Bool { lhs.id == rhs.id && lhs.phase == rhs.phase }
}

/// Who wrote a shared post, as the viewer shows it: the name and a photo (fixture people) or
/// initials (live accounts; web `sharedAuthor`).
struct SharedPostAuthor: Equatable {
    var name: String
    var avatar: String?
    var avatarId: String
}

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

    /// Opens a share link over the app (no account needed). The same link twice keeps the open
    /// viewer (universal links can arrive both as a URL and as a browsing activity).
    func openSharedLink(_ target: ShareLinkTarget) {
        if let open = sharedLink, open.target == target { return }
        closeSharedLink()
        postMenu = nil
        postDialog = nil
        let page = SharedLinkPage(target: target)
        sharedLink = page
        Task { await loadSharedLink(page) }
    }

    func closeSharedLink() {
        if case .ready(let post, _)? = sharedLink?.phase, let attachments = post.attachments, post.id.hasPrefix("shared-") {
            postMedia.remove(attachments)
        }
        sharedLink = nil
    }

    private func setSharedPhase(_ page: SharedLinkPage, _ phase: SharedLinkPage.Phase) {
        guard sharedLink?.id == page.id else { return }
        sharedLink?.phase = phase
    }

    private func loadSharedLink(_ page: SharedLinkPage) async {
        let target = page.target
        // Live: the core fetches the ciphertext and opens it with the key on this device.
        if DataMode.live, let live = guest.live, !target.token.hasPrefix("demo_") {
            guard let view = await live.openSharedPost(target) else { return setSharedPhase(page, .expired) }
            let author = SharedPostAuthor(name: view.author, avatar: nil, avatarId: LiveMirror.personPrefix + "shared-\(view.author)")
            setSharedPhase(page, .ready(view.post, author: author))
            await loadSharedMedia(page, view: view, live: live)
            return
        }
        // Fixture demo: sample links name the sample post (web `demoOpen`).
        guard let post = ShareLinks.demoOpen(target, posts: state.posts) else { return setSharedPhase(page, .expired) }
        let writer: Person? = post.authorId == state.me.id ? ownPerson : person(post.authorId)
        // A shared link shows the public username, never a private name (web `postAuthorName(…, sharedLink)`).
        let name = writer.map { DisplayName.postAuthor($0, post: post, sharedLink: true) } ?? ""
        let author = SharedPostAuthor(name: name, avatar: writer?.avatar, avatarId: writer?.id ?? post.authorId)
        setSharedPhase(page, .ready(ShareLinks.viewerPost(post), author: author))
    }

    /// The shared post's media: the thumb first, then the feed size (like a feed card).
    private func loadSharedMedia(_ page: SharedLinkPage, view: SharedPostView, live: LiveSession) async {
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
        guard sharedLink?.id == page.id, case .ready(var post, let author)? = sharedLink?.phase else {
            return store.remove(stored)
        }
        post.attachments = stored
        sharedLink?.phase = .ready(post, author: author)
        for (position, item) in items.enumerated() where position < stored.count && LivePostMediaPlan.card(item).count > 1 {
            guard let data = try? await live.postMedia(post: view.corePostId, index: item.index, part: PostMediaPart.feed),
                  let updated = try? await store.storeLive(stored[position], part: .feed, data: data) else { continue }
            stored[position] = updated
            guard sharedLink?.id == page.id, case .ready(var current, let author)? = sharedLink?.phase else { return }
            current.attachments = stored
            sharedLink?.phase = .ready(current, author: author)
            liveMediaRevision += 1
        }
    }
}
