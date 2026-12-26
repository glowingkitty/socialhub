// Live guests without an account read the server's public preview: public profiles on People,
// public posts on Posts, and the replies to a public post (no account, no core: plain HTTPS GETs
// against the same API as the live web build, `DataMode.apiURL`).
//
// Web counterparts: frontend/src/lib/pages/GuestBrowse.tsx (fetch `/public/preview`),
// frontend/src/lib/components/PostComments.tsx (fetch `/public/posts/{id}/replies`),
// frontend/src/lib/backend/real.ts (`authorPosts` without an account: `/public/authors/{id}/posts`).
import Foundation
import SocialHubKit

extension AppModel {
    /// Whether the public preview applies: live mode, no account on this device.
    var showsPublicPreview: Bool { guest.active && (guest.isLive || publicPreview != nil) }

    var publicAPI: URL? {
        #if DEBUG
        if SignupTestCore.active { return nil } // the signup test never asks the live server
        #endif
        return URL(string: DataMode.apiURL)
    }

    /// Loads (or reloads) the public preview when People or Posts appears (web GuestBrowse effect).
    func loadPublicPreview() async {
        #if DEBUG
        if SignupTestCore.active {
            publicPreview = PublicPreview()
            return
        }
        #endif
        guard guest.isLive, showsPublicPreview, let api = publicAPI else { return }
        do {
            let data = try await Self.publicGet(PublicPreviewAPI.previewURL(api: api))
            let preview = try PublicPreviewAPI.decodePreview(data)
            publicPreview = preview
            registerPublicMedia(preview.posts)
            publicPreviewFailed = false
        } catch is CancellationError {
            return
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            publicPreviewFailed = true
        }
    }

    func loadPublicPost(_ id: String) async {
        guard let api = publicAPI,
              let data = try? await Self.publicGet(api.appending(path: "public/posts").appending(component: id)),
              let item = try? JSONDecoder().decode(PublicPost.self, from: data), !Task.isCancelled else { return }
        let post = PublicPreviewAPI.post(item)
        var author = PublicPreviewAPI.author(username: item.username, accountId: item.authorId)
        author.avatar = PublicPreviewAPI.photoURL(api: api, author: item.authorId, version: item.photoVersion)
        visitPeople[post.authorId] = author
        referencedPosts[id] = post
        registerPublicMedia([item])
    }

    /// The public replies of a public post, for guests.
    func publicReplies(_ postId: String) async throws -> [Comment] {
        guard let api = publicAPI else { throw URLError(.badURL) }
        return try PublicPreviewAPI.decodeReplies(try await Self.publicGet(PublicPreviewAPI.repliesURL(api: api, post: postId)))
    }

    func profileAccountId(_ personId: String) -> String? {
        if let id = PublicAuthorPosts.coreId(personId: personId) { return id }
        guard PublicPreviewAPI.isPublicAuthor(personId) else { return nil }
        let key = String(personId.dropFirst(PublicPreviewAPI.authorPrefix.count))
        return publicPreview?.posts.first { $0.authorId == key }?.authorId
    }

    /// The public Posts tab for a post author, directory profile or share link.
    func publicAuthorPosts(_ personId: String) async -> [Post]? {
        guard DataMode.live, let api = publicAPI, let author = profileAccountId(personId),
              let data = try? await Self.publicGet(PublicAuthorPosts.url(api: api, author: author)) else { return nil }
        guard !Task.isCancelled, let items = try? PublicAuthorPosts.decodePayload(data) else { return nil }
        registerPublicMedia(items)
        return items.map { item in
            var card = PublicPreviewAPI.post(item)
            card.authorId = personId
            return card
        }
    }

    /// Public posts as post cards for the Posts filters (web PostsPage `publicPosts`).
    func publicPostCards(filterAll: Bool, visibilityAllOrPublic: Bool) -> [Post] {
        guard showsPublicPreview, let preview = publicPreview else { return [] }
        _ = liveMediaRevision
        return PublicPreviewAPI.posts(preview, filterAll: filterAll, visibilityAllOrPublic: visibilityAllOrPublic,
                                      search: searches[.posts] ?? "").map { item in
            var post = PublicPreviewAPI.post(item)
            post.attachments = liveMedia[item.id]
            return post
        }
    }

    private func registerPublicMedia(_ items: [PublicPost]) {
        for item in items {
            if let media = item.media, !media.isEmpty { publicPostMedia[item.id] = media }
        }
        loadLiveMedia()
    }

    func publicMediaBytes(post: String, index: Int, part: PostMediaPart) async throws -> Data {
        guard let api = publicAPI else { throw URLError(.badURL) }
        return try await Self.publicGet(PublicPreviewAPI.mediaURL(api: api, post: post, index: index, part: part))
    }

    func publicVideoURL(post: String, position: Int) -> URL? {
        guard let api = publicAPI, let media = publicPostMedia[post]?.sorted(by: { $0.index < $1.index }),
              media.indices.contains(position), media[position].mime.hasPrefix("video/") else { return nil }
        return PublicPreviewAPI.mediaURL(api: api, post: post, index: media[position].index, part: .full)
    }

    /// A plain HTTPS GET of public data (no session); also the public People directory.
    static func publicGet(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
