// The data boundary between the SwiftUI app and its data source, mirroring the web's
// `frontend/src/lib/backend/types.ts` (Backend / ContactsBackend / PostsBackend; see
// docs/specs/web-core.md). Two implementations:
// - `FixtureBackend` (today): the demo fixtures in `DemoState`, kept by `LocalFixtureRepository`.
// - a core backend (later): the shared Rust client core through UniFFI. It maps core results into
//   the same `DemoState` the views read, so screens do not change. Core calls it will use:
//   `Client::contact_save_form(id?, form, photo?, remove_photo)` (whole form in contact_show
//   shape; the core diffs it), contact removal, post publish, `Client::restore`, passkeys
//   (`passkey_register_options/finish`, `passkey_enroll(prf)`, `passkey_login_options/finish(prf)`;
//   ASAuthorization runs the ceremony between the steps; never send clientExtensionResults to the
//   server), pairing and new-device login (`email_code` → `login(email, password, verification_id,
//   code)`). Full op list: crates/socialhub-web-core/src/lib.rs (`Session::call`).
//
// The methods are synchronous `throws`: the Rust Client API is synchronous, so the UniFFI binding
// can call it directly (off the main thread when needed) without changing these call sites.
import Foundation

public enum BackendMode: String, Sendable {
    case fixtures, real
}

/// The UI store a backend writes results into (the app's `AppModel`).
@MainActor
public protocol DemoStateHolder: AnyObject {
    var state: DemoState { get set }
}

/// Contacts you created (add-contact flow): save a whole form, remove one.
@MainActor
public protocol ContactsBackend: AnyObject {
    /// Saves a new contact (`id == nil`) or replaces the stored one; returns what was stored.
    /// `draft.photoId` is the device-local photo (new image bytes are stored by the app first).
    func save(_ draft: ContactDraft, id: String?) throws -> SavedContact
    /// Removes a contact; returns it (so the app can drop its local photo), nil when unknown.
    @discardableResult
    func remove(_ id: String) throws -> SavedContact?
}

/// A post from the composer (web `PostsBackend.publish` input; image/video are the demo's
/// references to media prepared on this device).
public struct NewPost: Sendable, Equatable {
    public var text: String
    /// "met" | "public" | "close"
    public var audience: String
    public var location: PostLocation?
    public var image: String?
    public var imageAlt: String?
    public var video: String?
    public var mediaLayout: String?
    public var attachments: [PostAttachment]
    public var audioClip: PostAudioClip?
    public var poll: PostPollDefinition?
    public init(text: String, audience: String, location: PostLocation? = nil, image: String? = nil,
                imageAlt: String? = nil, video: String? = nil, mediaLayout: String? = nil,
                attachments: [PostAttachment] = [], audioClip: PostAudioClip? = nil, poll: PostPollDefinition? = nil) {
        self.text = text; self.audience = audience; self.location = location; self.image = image
        self.imageAlt = imageAlt; self.video = video; self.mediaLayout = mediaLayout
        self.attachments = attachments
        self.audioClip = audioClip
        self.poll = poll
    }
}

/// Posts: publishing from the composer (the feed itself is read from `DemoState.posts`).
@MainActor
public protocol PostsBackend: AnyObject {
    @discardableResult
    func publish(_ post: NewPost) throws -> Post
    /// Delete one's own post; returns it (so the app can drop its local media).
    @discardableResult
    func remove(post id: String) throws -> Post?
    /// Report a post: it is hidden for the reporter. Returns whether it is hidden for everyone.
    func report(_ request: ReportRequest) throws -> Bool
    /// Change who can see one's own post (any direction; web `changeAudience`).
    @discardableResult
    func changeAudience(post id: String, to audience: String) throws -> PublishOutcome
    /// The link to share a post: public posts `/p/<id>`; met or close-friends posts (author
    /// only) `/s/<token>#k=<key>` (web `shareLink`).
    func shareLink(post id: String) throws -> String
    /// Stop every share link of one's own post (web `stopSharing`).
    func stopSharing(post id: String) throws
}

@MainActor
public protocol Backend: AnyObject {
    var mode: BackendMode { get }
    var contacts: ContactsBackend { get }
    var posts: PostsBackend { get }
    var shortLinks: ShortLinksBackend { get }
    /// Toast wording: where saved data lives ("on this device"; web: "in this browser").
    var savedWhere: String { get }
    var deletedWhere: String { get }
}

public enum BackendError: Error, Equatable {
    case emptyPost
    case storeUnavailable
}

/// Today's implementation: the demo fixtures in the holder's `DemoState` (web `fixtures.ts`).
@MainActor
public final class FixtureBackend: Backend, ContactsBackend, PostsBackend {
    public let mode = BackendMode.fixtures
    // i18n-ignore: phrases joined into notices by callers (web fixtures.ts savedWhere/deletedWhere); see the i18n report
    public let savedWhere = "on this device"
    public let deletedWhere = "from this device" // i18n-ignore
    public var contacts: ContactsBackend { self }
    public var posts: PostsBackend { self }

    private weak var holder: DemoStateHolder?
    private let makeId: () -> String

    public init(holder: DemoStateHolder, makeId: @escaping () -> String = { UUID().uuidString }) {
        self.holder = holder
        self.makeId = makeId
    }

    public func save(_ draft: ContactDraft, id: String?) throws -> SavedContact {
        guard let holder else { throw BackendError.storeUnavailable }
        var contacts = holder.state.contacts
        let saved = ContactBook.save(draft, id: id, in: &contacts)
        holder.state.contacts = contacts
        return saved
    }

    @discardableResult
    public func remove(_ id: String) throws -> SavedContact? {
        guard let holder else { throw BackendError.storeUnavailable }
        var contacts = holder.state.contacts
        let removed = ContactBook.delete(id, in: &contacts)
        holder.state.contacts = contacts
        return removed
    }

    @discardableResult
    public func publish(_ post: NewPost) throws -> Post {
        guard let holder else { throw BackendError.storeUnavailable }
        let text = post.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !post.attachments.isEmpty || post.audioClip != nil || post.poll != nil else { throw BackendError.emptyPost }
        var stored = Post.composed(id: makeId(), authorId: holder.state.me.id, text: String(text.prefix(5000)),
                                   time: L10n.Misc.justNow, audience: post.audience, image: post.image,
                                   imageAlt: post.imageAlt, video: post.video, mediaLayout: post.mediaLayout,
                                   location: post.location)
        stored.createdAt = Date()
        stored.audioClip = post.audioClip
        stored.poll = post.poll
        if !post.attachments.isEmpty { stored.attachments = post.attachments }
        holder.state.posts.insert(stored, at: 0)
        return stored
    }

    // Demo: deleting and reporting only change this device's sample data (web fixtures.ts).
    @discardableResult
    public func remove(post id: String) throws -> Post? {
        guard let holder else { throw BackendError.storeUnavailable }
        return Self.drop(id, from: holder)
    }

    public func report(_ request: ReportRequest) throws -> Bool {
        guard let holder else { throw BackendError.storeUnavailable }
        if request.kind == .post { Self.drop(request.id, from: holder) }
        return false
    }

    // Demo: who can see a post and its share links live in this device's sample data only
    // (web fixtures.ts changeAudience / shareLink / stopSharing).
    @discardableResult
    public func changeAudience(post id: String, to audience: String) throws -> PublishOutcome {
        guard let holder else { throw BackendError.storeUnavailable }
        guard let index = holder.state.posts.firstIndex(where: { $0.id == id }) else { throw BackendError.storeUnavailable }
        holder.state.posts[index].audience = audience
        if audience == "public" { holder.state.posts[index].sharedByLink = nil }
        return PublishOutcome(id: id)
    }

    public func shareLink(post id: String) throws -> String {
        guard let holder else { throw BackendError.storeUnavailable }
        guard let index = holder.state.posts.firstIndex(where: { $0.id == id }) else { throw BackendError.storeUnavailable }
        if holder.state.posts[index].audience == "public" {
            return ShareLinks.url(origin: ShareLinks.demoOrigin, path: "/p/\(id)", key: nil)
        }
        holder.state.posts[index].sharedByLink = true
        // A sample key: the demo post never leaves this device.
        return ShareLinks.url(origin: ShareLinks.demoOrigin, path: "/s/\(ShareLinks.demoToken(postId: id))", key: ShareLinks.demoKey)
    }

    public func stopSharing(post id: String) throws {
        guard let holder else { throw BackendError.storeUnavailable }
        guard let index = holder.state.posts.firstIndex(where: { $0.id == id }) else { return }
        holder.state.posts[index].sharedByLink = nil
    }

    @discardableResult
    private static func drop(_ id: String, from holder: DemoStateHolder) -> Post? {
        var state = holder.state
        guard let index = state.posts.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = state.posts.remove(at: index)
        var hidden = state.removedPostIds ?? []
        if !hidden.contains(id) { hidden.append(id) }
        state.removedPostIds = hidden
        holder.state = state
        return removed
    }
}
