// A single post as a detail page (Route.post): breadcrumb back to the section and the post
// card with its comments open. The web opens posts in place (cards and map dialog); this
// page serves native links to one post, full screen on phones or in the context pane.
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx, PostComments.tsx,
// frontend/src/lib/pages/PostsPage.tsx (post dialog)
import SwiftUI
import SocialHubKit

struct PostDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let postId: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                Breadcrumb(title: model.breadcrumbTitle) {
                    animate(reduced, Motion.page(reduced:)) { model.pop() }
                }
                if let post = model.postById(postId) {
                    PostCard(post: post, startsWithComments: true)
                } else {
                    Text("This post is no longer available.")
                        .font(.lexend(14))
                        .foregroundStyle(theme.muted)
                }
            }
            .padding(.horizontal, 15)
            .padding(.top, 70)
            .padding(.bottom, 40)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-detail")
    }
}
