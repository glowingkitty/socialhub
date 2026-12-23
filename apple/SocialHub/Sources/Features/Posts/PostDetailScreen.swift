// A single post as a detail page (Route.post): sticky breadcrumb back to the posts grid
// and the post card, full screen on phones or in the context pane.
//
// Web counterparts: frontend/src/lib/components/PostDetail.tsx, PostCard.tsx, PostComments.tsx.
import SwiftUI
import SocialHubKit

struct PostDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.inContextPane) private var inPane
    @Environment(\.scrollChrome) private var chrome
    let postId: String
    @State private var lookedUp = false

    var body: some View {
        let breadcrumbTop: CGFloat = inPane ? 20 : 70
        ScrollViewReader { reader in
            ScrollView {
                Group {
                    if let post = model.postById(postId), let author = model.person(post.authorId),
                       PostCircles.canViewPost(post, author: author, own: post.authorId == model.state.me.id) {
                        PostCard(post: post, fullText: true)
                    } else {
                        Text(model.guest.isLive && !lookedUp ? L10n.Posts.loadingPost : L10n.Posts.noLongerAvailable)
                            .font(.lexend(14))
                            .foregroundStyle(theme.muted)
                    }
                }
                .padding(.horizontal, 15)
                .padding(.top, breadcrumbTop + 52)
                .padding(.bottom, 40)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .environment(\.centerPostPanel, { id in
                withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(id, anchor: .center) }
            })
            .collapsesViewOptions(onCollapse: chrome.collapse)
            .scrollIndicators(.hidden)
            .overlay(alignment: .topLeading) {
                Breadcrumb(title: L10n.Common.posts) {
                    animate(reduced, Motion.page(reduced:)) { model.pop() }
                }
                .padding(.leading, 15)
                .padding(.top, chrome.breadcrumbTop(breadcrumbTop))
                .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("post-detail")
            .task(id: postId) {
                if model.postById(postId) == nil { await model.loadReferencedPost(postId) }
                if !Task.isCancelled { lookedUp = true }
            }
        }
    }
}
