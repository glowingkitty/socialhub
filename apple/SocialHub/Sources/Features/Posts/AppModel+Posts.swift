// Posts actions on the app model: like, comment, publish, and the visible posts by circle.
// State changes go to `state` (saved automatically, like the web's saveDemo()).
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx (like), PostComments.tsx (comment),
// frontend/src/lib/pages/PostsPage.tsx (publish, postCircles call)
import SwiftUI
import SocialHubKit

extension AppModel {
    func postById(_ id: String) -> Post? { state.posts.first { $0.id == id } }

    func togglePostLike(_ id: String) {
        guard let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        state.posts[index].toggleLike()
    }

    func addPostComment(_ id: String, text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = state.posts.firstIndex(where: { $0.id == id }) else { return }
        state.posts[index].comments.append(Comment(id: UUID().uuidString, author: state.me.name, text: String(clean.prefix(1000))))
    }

    /// The composer's "Share post": newest first, "Just now".
    func publishPost(text: String, audience: String, location: PostLocation?, media: String, layout: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let video = media == "video"
        let image: String? = media.isEmpty ? nil : (video ? "/images/art.jpg" : media)
        // Through the data boundary (web `PostsBackend.publish`).
        let post = NewPost(text: clean, audience: audience, location: location, image: image,
                           imageAlt: media.isEmpty ? nil : "Selected example image for your post",
                           video: video ? "/media/studio-moment.mp4" : nil,
                           mediaLayout: media.isEmpty ? nil : (video ? "portrait" : layout))
        do {
            let published = try backend.posts.publish(post)
            do {
                try repository.save(state)
            } catch {
                state.posts.removeAll { $0.id == published.id }
                throw error
            }
            return published.id
        } catch {
            notify("Your post could not be shared.")
            return nil
        }
    }

    /// Posts you may see, by circle, for the Posts list and map.
    func visiblePostCircles(filter: PostFilter, audience: PostAudienceFilter, searchOverride: String? = nil) -> [PostCircle] {
        PostCircles.circles(posts: state.posts.filter { $0.authorId != state.me.id }, people: state.people, me: state.me, filter: filter,
                            audience: audience, search: searchOverride ?? searches[.posts] ?? "")
    }

    /// Open an author: your own posts go to your profile, everyone else's profile slides in.
    func openPostAuthor(_ id: String) {
        if id == state.me.id {
            openOwnProfile()
        } else {
            push(.person(id))
        }
    }

    /// Author displayed with a comment (web PostCard commenters).
    func commenter(_ comment: Comment) -> Person? {
        person(PostCircles.commenterId(comment, me: state.me))
    }
}
