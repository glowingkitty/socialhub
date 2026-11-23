// Fullscreen photo or video of a post: dark stage, close button, like/comment tiles on the
// right, AI badge, author footer and a comments drawer. A vertical swipe (> 120pt) closes it
// while the comments are closed. Videos play from the bundled media with sound off by default
// (the choice is remembered, like the web's localStorage flag).
//
// Web counterparts: frontend/src/lib/components/PostMediaViewer.tsx, PostMediaViewer.css
import SwiftUI
import AVKit
import SocialHubKit

struct PostMediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let postId: String
    let fallback: Post
    let close: () -> Void

    @State private var commentsOpen = false
    @State private var muted = UserDefaults.standard.object(forKey: "socialhub-video-muted") as? Bool ?? true
    @State private var player: AVPlayer?

    static let stageColor = Color.hex(0x151515)

    private var post: Post { model.postById(postId) ?? fallback }
    private var author: Person? { model.person(post.authorId) }

    var body: some View {
        let item = post
        GeometryReader { proxy in
            let wide = proxy.size.width >= AppShell.wideBreakpoint
            ZStack(alignment: .topLeading) {
                Self.stageColor.ignoresSafeArea()
                stage(item)
                    .padding(.bottom, wide ? 0 : 94)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                closeButton
                    .padding(.leading, 18).padding(.top, 18)
                if item.video != nil && !DemoMediaMode.replaces(item.video) {
                    soundButton.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 18).padding(.top, 18)
                }
                actions(item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 18)
                    .padding(.bottom, wide ? 120 : 110)
                if item.ai == true {
                    IconView(.ai, size: 19)
                        .foregroundStyle(Color.hex(0x262626))
                        .padding(8)
                        .background(Circle().fill(Color.white.opacity(0.85)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, 18)
                        .padding(.bottom, wide ? 18 : 105)
                        .accessibilityLabel("AI generated")
                }
                footer(item, wide: wide)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                if commentsOpen {
                    drawer(item, wide: wide, height: proxy.size.height)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .transition(reduced ? .opacity : .move(edge: .bottom))
                        .zIndex(2)
                }
            }
            .animation(Motion.page(reduced: reduced), value: commentsOpen)
        }
        .gesture(swipeToClose)
        .environment(\.colorScheme, .dark)
        .presentationBackground(Self.stageColor)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Fullscreen post media")
        .accessibilityIdentifier("media-viewer")
        .onAppear(perform: preparePlayer)
        .onDisappear { player?.pause() }
    }

    // MARK: Stage

    @ViewBuilder
    private func stage(_ item: Post) -> some View {
        if let player {
            VideoPlayer(player: player)
                .accessibilityLabel(item.imageAlt ?? "Post video")
        } else {
            WebPhoto(path: item.image ?? item.video, contentMode: .fit, placeholderKey: "post/\(item.id)",
                     shape: item.mediaLayout == "portrait" ? .portrait : .landscape, video: item.video != nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.imageAlt ?? "Photo shared with the post")
                .accessibilityIdentifier(DemoMediaMode.replaces(item.video) ? "demo-video-placeholder" : "post-image")
        }
    }

    private func preparePlayer() {
        guard player == nil, let video = fallback.video, !DemoMediaMode.replaces(video) else { return }
        let name = (video as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Media")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
        guard let url else { return }
        let created = AVPlayer(url: url)
        created.isMuted = muted
        player = created
    }

    // MARK: Controls

    private var closeButton: some View {
        Button(action: close) {
            Text("×")
                .font(.lexend(27.2))
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.86)))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Close fullscreen media")
        .accessibilityIdentifier("close-media")
    }

    private var soundButton: some View {
        Button {
            muted.toggle()
            player?.isMuted = muted
            UserDefaults.standard.set(muted, forKey: "socialhub-video-muted")
        } label: {
            Text(muted ? "Sound off" : "Sound on")
                .font(.lexend(12.8))
                .foregroundStyle(Self.stageColor)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(Capsule().fill(Color.white.opacity(0.86)))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(muted ? "Unmute video" : "Mute video")
    }

    private func actions(_ item: Post) -> some View {
        VStack(spacing: 18) {
            Button {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            } label: {
                tile(icon: .heart, count: item.likes, highlighted: item.liked)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(item.liked ? "Unlike post" : "Like post")
            .accessibilityValue("\(item.likes) likes")
            .accessibilityIdentifier("media-like")
            Button { commentsOpen.toggle() } label: {
                tile(icon: .comment, count: item.comments.count, highlighted: false)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Show comments")
            .accessibilityValue("\(item.comments.count) comments")
            .accessibilityIdentifier("media-comments")
        }
    }

    private func tile(icon: ShIcon, count: Int, highlighted: Bool) -> some View {
        HStack(spacing: 5) {
            IconView(icon, size: icon == .heart ? 27 : 24)
            Text("\(count)").font(.lexend(11.2))
        }
        .foregroundStyle(theme.accent)
        .frame(width: 70)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(highlighted ? theme.accentSoft : Color.white.opacity(0.9)))
    }

    private func footer(_ item: Post, wide: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                close()
                model.openPostAuthor(item.authorId)
            } label: {
                HStack(spacing: 10) {
                    Avatar(path: author?.avatar, size: 47, id: author?.id, name: author?.name)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(author?.name ?? "").font(.lexend(16, .bold))
                        Text("\(item.time) · \(item.audience == "met" ? "People you have met" : "Public")")
                            .font(.lexend(11.2))
                            .foregroundStyle(wide ? Color.hex(0xdddddd) : theme.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("\(author?.name ?? ""), \(item.time)")
            .accessibilityHint("Opens the author's profile")
            Spacer(minLength: 0)
            Text("\(item.comments.count) comments")
                .font(.lexend(11.2))
                .lineLimit(1)
        }
        .foregroundStyle(wide ? Color.white : theme.ink)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(minHeight: 94)
        .background {
            if wide {
                LinearGradient(colors: [.clear, Color.black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                theme.surface.ignoresSafeArea(edges: .bottom)
            }
        }
    }

    /// Bottom drawer (at most 70% of the height; scrolls when the comments need more).
    /// Wide layouts: a full-height column on the right.
    private func drawer(_ item: Post, wide: Bool, height: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            PostComments(post: item)
            ScrollView { PostComments(post: item) }
                .scrollIndicators(.hidden)
        }
        .padding(.top, wide ? 55 : 40)
        .frame(maxWidth: 420)
        .frame(maxHeight: wide ? .infinity : nil, alignment: .top)
        .background(theme.surface.ignoresSafeArea(edges: .bottom))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: wide ? 0 : 23, topTrailingRadius: wide ? 0 : 23, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button { commentsOpen = false } label: {
                Text("×")
                    .font(.lexend(20.8))
                    .foregroundStyle(theme.ink)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .padding(.trailing, 12).padding(.top, 8)
            .accessibilityLabel("Close comments")
        }
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        .frame(maxHeight: wide ? .infinity : height * 0.7, alignment: .bottom)
    }

    private var swipeToClose: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                if abs(value.translation.height) > 120 && !commentsOpen { close() }
            }
    }
}
