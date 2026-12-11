// Posts actions on the app model: like, comment, publish, and the visible posts by circle.
// State changes go to `state` (saved automatically, like the web's saveDemo()).
//
// Moderation (report, edit, comments with the check, paid partnership): AppModel+Moderation.swift.
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx (like), PostComments.tsx (comment),
// frontend/src/lib/pages/PostsPage.tsx (publish, visiblePosts call), frontend/src/lib/circles.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    func postById(_ id: String) -> Post? {
        _ = liveMediaRevision
        let stored = state.posts.first { $0.id == id } ?? authorPosts.values.lazy.flatMap { $0 }.first { $0.id == id }
        var post = stored ?? referencedPosts[id] ?? (publicPreview?.posts.first { $0.id == id }).map(PublicPreviewAPI.post)
        if let attachments = liveMedia[id], !attachments.isEmpty { post?.attachments = attachments }
        return post
    }

    func loadReferencedPost(_ id: String) async {
        if let live = guest.live, live.isSignedIn || live.status?.guestOnline == true {
            guard let post = try? await live.referencedPost(id), !Task.isCancelled, !isBlocked(post.authorId) else { return }
            referencedPosts[id] = post
            mirrorLive()
            loadLiveMedia()
        } else if guest.isLive {
            await loadPublicPost(id)
        }
    }

    func togglePostLike(_ id: String) {
        guard let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        state.posts[index].toggleLike()
        // Live posts: the core keeps the like (the next mirror shows its count).
        if state.posts[index].live == true, let live = guest.live {
            let like = state.posts[index].liked
            Task {
                do { try await live.likePost(id, like: like) } catch {
                    notify(CoreErrors.message(error))
                    mirrorLive()
                }
            }
        }
    }

    func addPostComment(_ id: String, text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        state.posts[index].comments.append(Comment(id: UUID().uuidString, author: state.me.name, text: String(clean.prefix(1000)),
                                                   authorId: state.me.id))
    }

    /// Fixture demo: the prepared media are copied beside the fixture JSON and the post is saved
    /// on this device (web `addLocalPost`).
    /// `paidPartnership`: the answer to "Is this a paid partnership or ad?" (the label).
    func publishPost(text: String, audience: String, location: PostLocation?, media: [PreparedPostMedia],
                     paidPartnership: Bool = false) throws -> Post {
        let attachments = try postMedia.write(media, from: postDraft.files)
        let post = NewPost(text: text, audience: audience, location: location, attachments: attachments)
        do {
            var published = try backend.posts.publish(post)
            if paidPartnership, let index = state.posts.firstIndex(where: { $0.id == published.id }) {
                state.posts[index].paidPartnership = true
                published.paidPartnership = true
            }
            do {
                try repository.save(state)
            } catch {
                state.posts.removeAll { $0.id == published.id }
                throw error
            }
            markPostPublished(published.id)
            notify(paidPartnership ? PaidPartnershipCopy.sharedLabelled : ComposerCopy.shared)
            return published
        } catch {
            postMedia.remove(attachments)
            throw error
        }
    }

    /// The latest own post and discovery posts use the same filters and search (web
    /// `visiblePosts`; authors as the screens see them, fixture authors as filler where they are).
    func visiblePosts(filter: PostFilter, audience: PostAudienceFilter, searchOverride: String? = nil) -> [Post] {
        let latest = PostCircles.latestOwnPost(in: state.posts, userID: state.me.id)
        // Demo filler has no relationship with anyone: Nearby and Discover only, and only after the
        // complete real feed (no older live page left to load; web PostsPage).
        let fillerShown = (filter == .all || filter == .discover) && !liveHasOlderPosts
        // People you blocked are left out (web PostsPage `isBlocked`, AppModel+Moderation.swift).
        return PostCircles.visiblePosts(withoutBlocked(state.posts).filter { ($0.authorId != state.me.id || $0.id == latest?.id) && (fillerShown || !isFiller(post: $0)) },
                                        people: shownPeople, me: state.me, filter: filter,
                                        audience: audience, search: searchOverride ?? searches[.posts] ?? "")
    }

    /// The grid's "Your latest post" row: own photo and video posts under the same search, circle,
    /// visibility and AI filters, newest first, one per column (web PostsPage `ownMedia`).
    func latestOwnMediaRow(filter: PostFilter, audience: PostAudienceFilter, columns: Int) -> [Post] {
        let own = state.posts.filter { $0.authorId == state.me.id && !isFiller(post: $0) }
        let visible = PostCircles.visiblePosts(own, people: shownPeople, me: state.me, filter: filter,
                                               audience: audience, search: searches[.posts] ?? "")
        return LatestOwnPosts.gridRow(AiMediaFilter.split(visible, hide: hideAiMedia).kept, userID: state.me.id, columns: columns)
    }

    /// Open an author: your own posts go to your profile, everyone else's profile slides in, on
    /// its Posts tab (owner, 6 Dec 2026; web lib/author-profile.ts `openAuthorPosts`).
    func openPostAuthor(_ id: String) {
        let key = id == state.me.id ? "me" : id
        if profileViews[key] != nil { profileViews[key]?.tab = .posts }
        if id == state.me.id || id == "me" {
            openOwnProfile()
        } else if topRoute != .person(id) {
            // Already on that profile (a shared-link post pinned there, its Posts tab): stays.
            push(.person(id))
        }
    }

    /// Author displayed with a comment (web PostCard commenters).
    func commenter(_ comment: Comment) -> Person? {
        person(PostCircles.commenterId(comment, me: state.me))
    }
}
