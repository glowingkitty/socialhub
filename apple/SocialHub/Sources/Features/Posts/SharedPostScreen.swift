// A post opened by share link (`https://<host>/s/<token>#k=<key>`, as a universal link, an
// in-app link or a scanned code). Read-only and without an account: the post is shown plainly,
// with no audience, likes, comments, share or options, "Shared with you via link" and a gentle
// invitation to join; a link that was stopped, expired or cut off says so. The key stays in
// memory (AppModel.sharedLink) and is never logged or saved.
//
// Web counterparts: frontend/src/lib/pages/SharedPostPage.tsx, SharedPostPage.css,
// frontend/src/lib/shared-post.ts, frontend/src/lib/share-link.ts
import SwiftUI
import SocialHubKit

struct SharedPostScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let page: SharedLinkPage

    /// The page as it loads (the cover keeps the item it opened with).
    private var current: SharedLinkPage { model.sharedLink.flatMap { $0.id == page.id ? $0 : nil } ?? page }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    switch current.phase {
                    case .loading:
                        Text(ShareLinkCopy.opening)
                            .font(.lexend(14.4)).foregroundStyle(theme.muted)
                            .accessibilityIdentifier("shared-post-loading")
                    case .expired:
                        VStack(alignment: .leading, spacing: 8) {
                            Text(ShareLinkCopy.expiredTitle)
                                .font(.lexend(21.6, .bold)).foregroundStyle(theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                            Text(ShareLinkCopy.expiredBody)
                                .font(.lexend(16)).foregroundStyle(theme.ink).lineSpacing(6)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 24)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("shared-post-expired")
                    case .ready(let post, let author):
                        Text(ShareLinkCopy.sharedWithYou)
                            .font(.lexend(14.4)).foregroundStyle(theme.muted)
                            .accessibilityIdentifier("shared-post-note")
                        PostCard(post: post, sharedAuthor: author)
                            .id(post.id)
                    }
                    Spacer(minLength: 0)
                    invite
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 40)
                // The invitation sits at the bottom of a short page (web `margin-top: auto`).
                .frame(maxWidth: 640, minHeight: proxy.size.height, alignment: .top)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(theme.page.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shared-post-screen")
        .onKeyPress(.escape) {
            model.closeSharedLink()
            return .handled
        }
    }

    /// The brand (back to the app) and, as on every cover, a close button.
    private var header: some View {
        HStack {
            Button { model.closeSharedLink() } label: {
                Text(ShareLinkCopy.brand).font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("shared-post-brand")
            Spacer(minLength: 0)
            Button { model.closeSharedLink() } label: {
                UtilityCircle(size: 40) { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)) }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("shared-post-close")
        }
        .frame(minHeight: 48)
    }

    /// "Stay close to the people you meet" (web `.shared-post-invite`).
    private var invite: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ShareLinkCopy.inviteTitle)
                .font(.lexend(16.8, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(ShareLinkCopy.inviteBody)
                .font(.lexend(16)).foregroundStyle(theme.ink).lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            ChatDialogButton(title: ShareLinkCopy.join, kind: .primary, identifier: "shared-post-join") {
                // The app is SocialHub: joining continues in it (signed out, its intro and sign-up).
                model.closeSharedLink()
            }
            .accessibilityAddTraits(.isLink)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shared-post-invite")
    }
}
