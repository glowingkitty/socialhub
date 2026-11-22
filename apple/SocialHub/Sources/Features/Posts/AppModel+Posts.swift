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
    func publishPost(text: String, audience: String, location: PostLocation?, media: String, layout: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let video = media == "video"
        let image: String? = media.isEmpty ? nil : (video ? "/images/art.jpg" : media)
        let post = Post.composed(id: UUID().uuidString, authorId: state.me.id, text: String(clean.prefix(5000)),
                                 time: "Just now", audience: audience,
                                 image: image,
                                 imageAlt: media.isEmpty ? nil : "Selected example image for your post",
                                 video: video ? "/media/studio-moment.mp4" : nil,
                                 mediaLayout: media.isEmpty ? nil : (video ? "portrait" : layout),
                                 location: location)
        state.posts.insert(post, at: 0)
        notify("Your post has been shared in this demo.")
    }

    /// Posts you may see, by circle, for the Posts list and map.
    func visiblePostCircles(filter: PostFilter, audience: PostAudienceFilter) -> [PostCircle] {
        PostCircles.circles(posts: state.posts, people: state.people, me: state.me, filter: filter,
                            audience: audience, search: searches[.posts] ?? "")
    }

    /// Open an author: your own posts go to your profile, everyone else's profile slides in.
    func openPostAuthor(_ id: String) {
        if id == state.me.id {
            prepareSwitch(to: .profile)
            select(.profile)
        } else {
            push(.person(id))
        }
    }

    /// The author's avatar for a comment (web PostCard commenters).
    func commenterAvatar(_ comment: Comment) -> String? {
        person(PostCircles.commenterId(comment, me: state.me))?.avatar
    }
}
