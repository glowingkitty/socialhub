// Square image and video tiles shared by the Posts section and profile Posts tab.
// Web counterpart: frontend/src/lib/components/PostGrid.tsx.
import SwiftUI
import SocialHubKit

func postsViewTransition(reduced: Bool) -> AnyTransition {
    reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.985))
}

/// The same nearby and date headings frame both the list and the grid.
struct PostsGroupContent: View {
    @Environment(\.shellMetrics) private var metrics
    let heading: ListHeading?
    let posts: [Post]
    let first: Bool
    var gridColumns: Int? = nil
    let gallery: [Post]
    var destination: OwnPostDestination? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                GroupHeadingView(heading: heading)
                    .padding(.top, first ? (metrics.wide ? 30 : 22) : (metrics.wide ? 46 : 34))
                    .padding(.bottom, metrics.wide ? 24 : 18)
            }
            if let gridColumns {
                PostsMediaGrid(posts: posts, columns: gridColumns, gallery: gallery)
            } else {
                PostFeed(posts: posts, gallery: gallery, destination: destination)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct PostsMediaGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    @Environment(\.reducedMotion) private var reduced
    let posts: [Post]
    let columns: Int
    let gallery: [Post]
    @State private var selection: Post?
    @State private var pendingDetail: String?

    static func hasMedia(_ post: Post) -> Bool {
        post.image != nil || post.video != nil
    }

    var body: some View {
        LazyVGrid(columns: CollectionLayout.tracks(columns), spacing: CollectionLayout.gap) {
            ForEach(posts.filter(Self.hasMedia)) { post in
                PostGridTile(post: post, selected: selection?.id == post.id) { present(post) }
            }
        }
        .coverPresentation(item: $selection, onDismiss: openDetail) { post in
            let index = gallery.firstIndex { $0.id == post.id }
            PostMediaViewer(posts: index == nil ? [post] : gallery, initialIndex: index ?? 0,
                            close: { present(nil) }, onPost: { id in
                                pendingDetail = id
                                present(nil)
                            })
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.searchHighlight, query)
                .environment(\.reducedMotion, reduced)
        }
    }

    private func present(_ post: Post?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { selection = post }
    }

    private func openDetail() {
        guard let id = pendingDetail else { return }
        pendingDetail = nil
        animate(reduced, Motion.page(reduced:)) { model.push(.post(id)) }
    }
}

private struct PostGridTile: View {
    @Environment(\.reducedMotion) private var reduced
    @State private var hovered = false
    let post: Post
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GeometryReader { proxy in
                WebPhoto(path: post.image ?? "media:post/\(post.id)", placeholderKey: "post/\(post.id)", shape: .square)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .brightness(hovered ? 0.07 : 0)
                    .overlay(alignment: .topTrailing) {
                        if post.video != nil {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(.black.opacity(0.62), in: Circle())
                                .padding(8)
                        }
                    }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.pressable)
        .onHover { hovered = $0 }
        .animation(reduced ? nil : CollectionLayout.hover, value: hovered)
        .focusEffectDisabled(selected)
        .accessibilityLabel("Open \(post.video != nil ? "video" : "photo") post: \(post.text)")
        .accessibilityIdentifier("post-tile-\(post.id)")
    }
}
