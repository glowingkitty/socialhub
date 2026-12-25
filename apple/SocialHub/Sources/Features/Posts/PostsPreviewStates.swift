// UI tests only (`-SHUITest -SHPostsPreview ai`): the web preview posts with several
// attachments, a video with its duration and AI labels (post-preview-media.ts), at the top of
// the Posts feed, so the AI badges, the disclosure lines and the viewer label can be captured in
// the app. The media are generated colour bands (PostMediaPreparation.stripes), never real photos.
// `-SHPostsPreview aiFilterPinned` (web PostsOverview preview `aiFilterPinned`): the same posts with
// "Hide AI-generated media" on and the latest own post labelled AI, so it shows collapsed and the
// list says "3 posts with AI media hidden" (the demo's AI-labelled motion study is unlabelled here,
// to match the web preview's three).
//
// Web counterparts: frontend/src/lib/components/post-preview-media.ts, PostCard.preview.ts,
// PostGrid.preview.ts, PostMediaViewer.preview.ts, PostsOverview.preview.ts (aiFilterPinned)
import Foundation
import SocialHubKit

extension AppModel {
    func applyPostsPreview(_ variant: String) {
        if variant == "ownCrossposts" { applyCrosspostDetailsPreview(); return }
        if variant == "mediaUnavailable" { applyMediaUnavailablePreview(); return }
        guard variant == "ai" || variant == "aiFilterPinned" else { return }
        let files = postDraft.files
        let store = postMedia
        func photo(_ colours: [UInt32]) -> PostAttachment? {
            guard let prepared = try? PostMediaPreparation.stripes(id: UUID().uuidString, colours: colours, files: files) else { return nil }
            return try? store.write([prepared], from: files).first
        }
        /// A 14 s video attachment whose poster is a generated still (the viewer shows the poster).
        func video() -> PostAttachment? {
            guard let still = photo([0x203b40, 0x167b80, 0xd27b32]) else { return nil }
            let clip = PostAttachment(fileExtension: "mp4", width: still.width, height: still.height, duration: 14)
            for (from, to) in [(LocalMediaPart.thumb, LocalMediaPart.thumb), (.feed, .feed), (.feed, .poster)] {
                try? FileManager.default.copyItem(at: store.url(still, from), to: store.url(clip, to))
            }
            return clip
        }
        let palettes: [[UInt32]] = [
            [0x2f6f8f, 0xe0a23a, 0x5a8f52, 0xc45a3c], [0x7b5ea7, 0xf2c14e, 0x3d9970, 0xe4572e],
            [0x3c6e71, 0xd9d9d9, 0x284b63], [0x9c6644, 0xddb892, 0x7f5539], [0x588157, 0xa3b18a, 0x344e41],
            [0x6d597a, 0xb56576, 0xe56b6f], [0x264653, 0x2a9d8f, 0xe9c46a], [0xf4a261, 0xe76f51, 0x264653],
        ]
        // The first post of the feed's first section: the preview posts go just before it.
        let me = state.me.id
        let discovery = visiblePosts(filter: .all, audience: .all).filter { $0.authorId != me }
        let groups = PostCircles.listGroups(discovery, sort: .nearby, me: state.me, authorOf: { self.person($0) }, grouper: grouper)
        guard let base = groups.first?.items.first(where: { $0.image != nil }) ?? groups.first?.items.first,
              let index = state.posts.firstIndex(where: { $0.id == base.id }) else { return }
        func post(_ id: String, _ media: [PostAttachment?], ai: [Int]?) -> Post {
            var copy = base
            copy.id = id
            copy.image = nil
            copy.video = nil
            copy.mediaLayout = nil
            copy.attachments = media.compactMap { $0 }
            copy.aiMedia = ai
            copy.ai = ai.map { !$0.isEmpty } ?? false
            copy.comments = []
            return copy
        }
        let previews = [
            post("preview-ai-photos", [photo(palettes[0]), photo(palettes[1]), photo(palettes[2])], ai: [0]),
            post("preview-ai-video", [video()], ai: [0]),
            post("preview-ai-mixed", [photo(palettes[3]), photo(palettes[4]), photo(palettes[5])], ai: [0, 2]),
            post("preview-photos", [photo(palettes[6]), photo(palettes[7])], ai: nil),
        ]
        state.posts.insert(contentsOf: previews, at: index)
        guard variant == "aiFilterPinned" else { return }
        for offset in state.posts.indices where state.posts[offset].id == "studio-motion" { state.posts[offset].ai = false }
        if let latest = PostCircles.latestOwnPost(in: state.posts, userID: me),
           let own = state.posts.firstIndex(where: { $0.id == latest.id }) {
            state.posts[own].ai = true
            state.posts[own].aiMedia = nil
        }
        // This launch only: not remembered on the device.
        hideAiMedia = true
    }
}

extension AppModel {
    /// Matches the synthetic PostCard ownCrossposts reference.
    private func applyCrosspostDetailsPreview() {
        guard let latest = PostCircles.latestOwnPost(in: state.posts, userID: state.me.id),
              let index = state.posts.firstIndex(where: { $0.id == latest.id }) else { return }
        state.posts[index].id = "crosspost-details-preview"
        state.posts[index].audience = "public"
        state.posts[index].crossposts = [
            CrosspostRow(channelId: "ch_instagram", service: "instagram", label: "Instagram · @ada.makes", // i18n-ignore: synthetic account identity
                         status: .sent, url: "https://example.test/instagram/post/1"),
            CrosspostRow(channelId: "ch_mastodon", service: "mastodon", label: "Mastodon · @ada@example.social", // i18n-ignore: synthetic account identity
                         status: .sent, url: "https://example.test/mastodon/post/1"),
            CrosspostRow(channelId: "ch_bluesky", service: "bluesky", label: "Bluesky · ada.example.org", // i18n-ignore: synthetic account identity
                         status: .sent, url: "https://example.test/bluesky/post/1"),
            CrosspostRow(channelId: "ch_bluesky_queued", service: "bluesky", label: "Bluesky · studio.example.org", // i18n-ignore: synthetic account identity
                         mode: .queue, status: .queued, dueAt: SharedFormatters.parseISO("2026-12-06T09:00:00Z")),
            CrosspostRow(channelId: "ch_linkedin", service: "linkedin", label: "LinkedIn · Ada Example", // i18n-ignore: synthetic account identity
                         status: .failed, message: "LinkedIn posts cannot exceed 3000 characters."), // i18n-ignore: synthetic provider response
            CrosspostRow(channelId: "ch_threads", service: "threads", label: "Threads · @ada.example", // i18n-ignore: synthetic account identity
                         status: .sending, message: "Buffer took too long to answer.", checking: true), // i18n-ignore: synthetic provider response
        ]
    }

    /// UI tests (`-SHPostsPreview mediaUnavailable`): the feed's first photo post as a live post
    /// whose media could not be loaded (web `.post-media-unavailable`): "Photo or video not
    /// available" with Try again instead of a silent placeholder (Marco, 12 Dec 2026).
    func applyMediaUnavailablePreview() {
        let me = state.me.id
        guard let index = state.posts.firstIndex(where: { $0.authorId != me && $0.image != nil }) else { return }
        var post = state.posts[index]
        post.id = "media-unavailable"
        post.image = nil
        post.attachments = nil
        post.mediaCount = 1
        state.posts.insert(post, at: index)
        liveMediaUnavailable.insert(post.id)
    }
}
