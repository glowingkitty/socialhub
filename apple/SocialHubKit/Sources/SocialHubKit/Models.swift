// Domain models of the native SocialHub demo. They mirror the web UI demo types one to one so
// the same fixture JSON decodes on both clients.
//
// Web counterparts: frontend/src/lib/types.ts
// Later these values come from the shared Rust client core (UniFFI); until then they are
// local fixtures (see DemoFixtures.swift and DataSource.swift).
import Foundation

public struct GeoPoint: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Home address picked from search or typed. Sensitive: kept on the device only.
/// Who sees a profile home address (web `HomeVisibility`): close friends only (the default) or
/// everyone the owner has met. Never public.
public enum HomeVisibility: String, Codable, Hashable, Sendable, CaseIterable {
    case closeFriends = "close_friends"
    case met
}

public struct HomeAddress: Codable, Hashable, Sendable {
    public var label: String
    public var street: String?
    public var housenumber: String?
    public var postcode: String?
    public var city: String?
    public var country: String?
    public var latitude: Double?
    public var longitude: Double?
    public var source: String
    public init(label: String, street: String? = nil, housenumber: String? = nil, postcode: String? = nil,
                city: String? = nil, country: String? = nil, latitude: Double? = nil, longitude: Double? = nil,
                source: String = "typed") {
        self.label = label; self.street = street; self.housenumber = housenumber; self.postcode = postcode
        self.city = city; self.country = country; self.latitude = latitude; self.longitude = longitude
        self.source = source
    }
    public var point: GeoPoint? {
        guard let latitude, let longitude else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }
}

/// Where two people met: a nearby place, a searched place, typed text or just coordinates.
public struct MeetingPlace: Codable, Hashable, Sendable {
    public var name: String
    public var category: String?
    public var streetAddress: String?
    public var postcode: String?
    public var osmId: String?
    /// The SocialHub space (or an event's venue space) this place is, when it is one.
    public var spaceId: String?
    /// The SocialHub event this place is (docs/specs/met-default.md).
    public var eventId: String?
    public var date: String?
    public var address: String?
    public var city: String?
    public var country: String?
    public var latitude: Double?
    public var longitude: Double?
    /// "nearby" | "search" | "typed" | "here"
    public var source: String
    public init(name: String, address: String? = nil, city: String? = nil, country: String? = nil,
                latitude: Double? = nil, longitude: Double? = nil, source: String = "typed", date: String? = nil,
                category: String? = nil, streetAddress: String? = nil, postcode: String? = nil, osmId: String? = nil, spaceId: String? = nil, eventId: String? = nil) {
        self.eventId = eventId
        self.category = category; self.streetAddress = streetAddress; self.postcode = postcode; self.osmId = osmId; self.spaceId = spaceId
        self.name = name; self.date = date; self.address = address; self.city = city; self.country = country
        self.latitude = latitude; self.longitude = longitude; self.source = source
    }
    public var point: GeoPoint? {
        guard let latitude, let longitude else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }
}

public struct ProfileContacts: Codable, Hashable, Sendable {
    public var phone: String?
    public var signal: String?
    public var instagram: String?
    public var email: String?
    public var bluesky: String?
}

public struct Person: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var handle: String
    public var location: String
    public var tagline: String
    public var about: String
    /// Web path such as "/images/marco.jpg"; see `AssetName.forWebPath`.
    public var avatar: String
    public var cover: String
    /// "We have met": a confirmed meeting. Followed-only public profiles are not connected.
    public var connected: Bool
    public var following: Bool
    public var mutual: Int
    /// Public interests: curated ids or `custom:<tag>` (Interests.swift).
    public var interests: [String]
    /// Explicitly shared current presence; nil when not shared.
    public var currentCity: String?
    public var homeCity: String?
    public var country: String?
    public var closeFriend: Bool?
    public var privateName: String?
    public var contacts: ProfileContacts?
    public var homeAddress: HomeAddress?
    public var meetingPlace: MeetingPlace?
    /// Who the owner shares their home address with: close friends only (default) or everyone
    /// they've met (web `Person.homeAddressVisibility`, docs/specs/people-map.md).
    public var homeAddressVisibility: HomeVisibility? = nil
    /// Demo filler (sample population, guest preview samples): never a real connection
    /// (`DemoFiller.swift`, web `Person.dummy`).
    public var dummy: Bool? = nil
    /// Real accounts: ids of your connections this person is also connected with (computed on
    /// your device from their peer card; web `Person.mutualIds`).
    public var mutualIds: [String]? = nil
    /// Real accounts: the shown picture is their public profile image and it is labelled AI
    /// generated (web `Person.avatarAi`).
    public var avatarAi: Bool? = nil
    /// Private interests (end-to-end encrypted private profile): yours, or a connection's
    /// (web `Person.privateInterests`).
    public var filterProfile: PeopleFilterProfile? = nil
    public var privateFilterProfile: PeopleFilterProfile? = nil
    public var meetingKind: PeopleMeeting? = nil
    public var privateInterests: [String]? = nil
    /// Real accounts: profile verification of the private photo shown here (connections and
    /// yourself only; web `Person.verified`). Never on public profiles.
    public var verified: VerifiedBadge? = nil
    /// Real accounts: the background this viewer sees (the private one for connections, else the
    /// public one); nil: none, or a demo person whose cover is shown centred
    /// (`ProfileBackgrounds.shown`, web `Person.background` / `backgroundOf`).
    public var background: ProfileBackground? = nil
    /// People directory (docs/specs/message-requests.md): listed publicly, whether they take
    /// message requests (nil: unknown), and the km from the viewer's city (web `Person.publicDirectory`,
    /// `messageRequests`, `distanceKm`).
    public var publicDirectory: Bool? = nil
    public var messageRequests: Bool? = nil
    public var distanceKm: Int? = nil
    /// Public "about me" (everyone; checked against the community guidelines) and the messenger
    /// links marked public (web `Person.publicAbout` / `publicLinks`; OwnAbout.swift).
    public var publicAbout: String? = nil
    public var publicLinks: [PublicLink]? = nil
    /// A connection's "about me" and home city from their end-to-end encrypted private profile
    /// (yours: your own; web `Person.privateAbout` / `privateHomeCity`).
    public var privateAbout: String? = nil
    public var privateHomeCity: String? = nil
    /// About me story (AboutStory.swift): the public items (everyone) and, for connections and
    /// yourself, the private ones with their anchors (web `Person.publicStory` / `privateStory`).
    public var publicStory: [StoryItem]? = nil
    public var privateStory: [StoryItem]? = nil
    /// Live accounts: when you connected (the core's `connections` row `connected_at`, ISO;
    /// web `Person.connectedAt`). Optional so saved state decodes; the new-chat chooser puts
    /// the newest connections first (ChatCandidates.swift).
    public var connectedAt: String? = nil
    /// Someone who joined a group by link without an account (the core's person `anonymous`;
    /// web `Person.guest`): their profile is the guest card (GroupProfiles.swift).
    public var guest: Bool? = nil
    /// Rough last seen (docs/specs/last-seen.md; LastSeen.swift): people met in person only,
    /// never a time (web `Person.lastSeen`).
    public var lastSeen: LastSeen? = nil

    public var isCloseFriend: Bool { connected && closeFriend == true }
}

public struct Comment: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var author: String
    public var text: String
    /// The commenter's person id (live accounts; demo comments by you). Web `authorId`.
    public var authorId: String? = nil
    /// Whether the commenter has met the post's author (computed by the core). Links from people
    /// who have not are shown as plain text; nil: the demo's own sample network (met). Web `metAuthor`.
    public var metAuthor: Bool? = nil
    /// When an edit applied (web `editedAt`).
    public var editedAt: Date? = nil
    public init(id: String, author: String, text: String, authorId: String? = nil, metAuthor: Bool? = nil,
                editedAt: Date? = nil) {
        self.id = id; self.author = author; self.text = text
        self.authorId = authorId; self.metAuthor = metAuthor; self.editedAt = editedAt
    }
}

/// Where a post was shared from, at the precision the author chose.
public struct PostLocation: Codable, Hashable, Sendable {
    /// "city" | "country" | "exact"
    public var precision: String
    public var label: String
    public var latitude: Double
    public var longitude: Double
    public var point: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }

    public init(precision: String, label: String, latitude: Double, longitude: Double) {
        self.precision = precision
        self.label = label
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct PostAttachment: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let fileExtension: String
    public let width: Int
    public let height: Int
    public let duration: Double?
    public var document: PostDocument?

    public init(id: UUID = UUID(), fileExtension: String, width: Int, height: Int, duration: Double? = nil, document: PostDocument? = nil) {
        self.id = id
        self.fileExtension = fileExtension
        self.width = width
        self.height = height
        self.duration = duration
        self.document = document
    }

    public var isVideo: Bool { duration != nil }
}

public struct PostEditVersion: Codable, Hashable, Identifiable, Sendable {
    public let revision: Int
    public let createdAt: Date
    public let text: String
    public let place: String?
    public var id: Int { revision }

    public init(revision: Int, createdAt: Date, text: String, place: String? = nil) {
        self.revision = revision
        self.createdAt = createdAt
        self.text = text
        self.place = place
    }

    public init?(_ json: JSONValue) {
        guard let revision = json["revision"].int, let date = json["created_at"].text,
              let createdAt = SharedFormatters.parseISO(date), let text = json["text"].text else { return nil }
        self.init(revision: revision, createdAt: createdAt, text: text, place: json["place"].text)
    }

    public func displayDate(timeZone: TimeZone = .current) -> String {
        let locale = L10n.locale
        if locale.language.languageCode?.identifier == "en" {
            return SharedFormatters.string(createdAt, .format("d MMM yyyy, HH:mm"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
        }
        return SharedFormatters.string(createdAt, .template("yMMMdjjmm"), locale: locale, timeZone: timeZone)
    }
}

public struct Post: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var authorId: String
    public var text: String
    public var time: String
    public var createdAt: Date? = nil
    /// "met" | "public" | "close"
    public var audience: String
    public var image: String?
    public var imageAlt: String?
    public var video: String?
    /// "landscape" | "portrait"
    public var mediaLayout: String?
    public var ai: Bool?
    public var liked: Bool
    public var likes: Int
    public var comments: [Comment]
    public var location: PostLocation?
    public var attachments: [PostAttachment]? = nil
    public var audioClip: PostAudioClip? = nil
    /// Own posts from the live core: the server's state when not published (web `status`).
    public var status: String? = nil
    /// Why an own public post was not published (shown only to its author).
    public var moderationReason: String? = nil
    /// From the live core (never written to the demo JSON; visibility was decided by decryption).
    public var live: Bool? = nil
    /// Media positions (0-based, in attachment order) labelled AI generated (live posts, from the
    /// server's labels); nil: `ai` describes the first media (web `aiMedia`).
    public var aiMedia: [Int]? = nil
    /// Live posts: how many media items the post has. Until their thumbs are decrypted the card
    /// and the tile keep a media box for them, so nothing jumps (web `pendingMediaCount`).
    public var mediaCount: Int? = nil
    /// Own met or close-friends posts: share links are active (web `sharedByLink`,
    /// docs/specs/posting.md "Share links").
    public var sharedByLink: Bool? = nil
    /// Edits (docs/specs/posting.md "Editing"): the revision (0 = original) and when it was edited.
    public var revision: Int? = nil
    public var editedAt: Date? = nil
    public var previousVersions: [PostEditVersion]? = nil
    public var profilePinnedAt: Date? = nil
    public var poll: PostPollDefinition? = nil
    public var localPollAnswers: [Int]? = nil
    /// The "Paid partnership" label under the author row (web `paidPartnership`).
    public var paidPartnership: Bool? = nil
    /// Own posts: the statement of reasons for a removal or hold, and the appeal against it.
    public var statement: ModerationStatement? = nil
    public var appeal: PostAppeal? = nil
    /// Own public posts: where they were cross-posted through Buffer and how it went (author only,
    /// docs/specs/crossposting.md).
    public var crossposts: [CrosspostRow]? = nil
    public var crosspostLinks: [PublicCrosspostLink]? = nil
}

/// A community listing's source; open-directory listings also name the licence and every
/// contributing source (docs/reports/community-spaces-europe.md).
public struct ListingSource: Codable, Hashable, Sendable {
    public let name: String
    public let url: String
    public var licence: String? = nil
    public var sources: [ListingContribution]? = nil

    public init(name: String, url: String, licence: String? = nil, sources: [ListingContribution]? = nil) {
        self.name = name
        self.url = url
        self.licence = licence
        self.sources = sources
    }
}

public struct ListingContribution: Codable, Hashable, Sendable {
    public let name: String
    public let url: String
    public let licence: String
    public init(name: String, url: String, licence: String) { self.name = name; self.url = url; self.licence = licence }
}

public struct SpacePhoto: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let spaceId: String
    public let sourceURL: URL
    public let author: String
    public let licence: String
    public let licenceURL: URL?
    public let attribution: String

    enum CodingKeys: String, CodingKey {
        case id, author, licence, attribution
        case spaceId = "space_id", sourceURL = "source_url", licenceURL = "licence_url"
    }

    public func url(api: URL?) -> URL? {
        api?.appendingPathComponent("public/space-photos").appendingPathComponent(id)
    }
}

/// A Bool that decodes as false when its key is missing (a field added after data was stored).
/// Synthesized `Decodable` otherwise requires the key even when the property has a default,
/// and a missing key failed the whole fixture decode, which crashed the app at launch.
@propertyWrapper
public struct DecodedFalseIfMissing: Codable, Hashable, Sendable {
    public var wrappedValue: Bool
    public init(wrappedValue: Bool) { self.wrappedValue = wrappedValue }
    public init(from decoder: Decoder) throws { wrappedValue = try decoder.singleValueContainer().decode(Bool.self) }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension KeyedDecodingContainer {
    public func decode(_ type: DecodedFalseIfMissing.Type, forKey key: Key) throws -> DecodedFalseIfMissing {
        DecodedFalseIfMissing(wrappedValue: try decodeIfPresent(Bool.self, forKey: key) ?? false)
    }
}

public struct EventItem: Codable, Hashable, Identifiable, Sendable {
    public var host: String?
    public var hostId: String?
    public var id: String
    public var title: String
    public var venue: String
    public var spaceId: String
    public var date: String
    public var time: String
    public var image: String
    public var description: String
    public var category: String
    public var attendees: [String]
    public var going: Bool
    /// Interested: private, shared only with the chosen audience (EventMarks.swift).
    /// Older stores, the demo fixtures and live payloads have no `interested` key: it reads as false.
    @DecodedFalseIfMissing public var interested = false
    public var address: String
    /// Curated interest ids (Interests.swift).
    public var interests: [String]? = nil
    public var x: Double
    public var y: Double
    public var latitude: Double?
    public var longitude: Double?
    // Real or composed events (not the sample fixtures; web types.ts EventItem):
    public var startsAt: String? = nil
    public var endsAt: String? = nil
    public var externalUrl: String? = nil
    public var listingSource: ListingSource? = nil
    /// The stored body, for the detail page and editing.
    public var body: EventBody? = nil
    public var audience: ItemAudience? = nil
    public var invitees: [String]? = nil
    public var rsvp: EventRsvp? = nil
    public var photos: [SpacePhoto]? = nil
    public var own: Bool? = nil
    public var revision: Int? = nil
    /// Cover media kind ("image" or "video"); the cover itself is in the post media store under the event id.
    public var cover: String? = nil
    public var ai: Bool? = nil
    /// An own item's server state other than published (PostStatus raw value).
    public var status: String? = nil
    public var moderationReason: String? = nil
    /// From the live core: never written to the demo JSON.
    public var live: Bool? = nil
    /// The address is shown only to people who signed up and this reader doesn't see it: the
    /// map shows `area` instead (web `addressHidden`, `area`).
    public var addressHidden: Bool? = nil
    public var area: EventAreaCircle? = nil
    public var parentEventId: String? = nil
    /// "Ticket required" badge (any event; docs/specs/conference-schedules.md). Missing in older stores.
    public var ticketRequired: Bool? = nil
    /// Imported sessions: the room (nil: "Room to be announced"), cancelled, and the feed's details.
    public var room: String? = nil
    public var cancelled: Bool? = nil
    public var imported: ImportedInfo? = nil
    /// A parent event's conference, or the conference of a search result.
    public var conference: ConferenceSummary? = nil
}

/// The circle shown instead of a hidden address: a randomly offset centre and its radius.
public struct EventAreaCircle: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var radiusM: Double
    public init(latitude: Double, longitude: Double, radiusM: Double) {
        self.latitude = latitude; self.longitude = longitude; self.radiusM = radiusM
    }
}

public struct CommunityPlace: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let address: String
    public let city: String?
    public let latitude: Double?
    public let longitude: Double?

    public init(address: String, city: String? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        func normalized(_ value: String) -> String {
            value.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        }
        id = normalized(city ?? "") + "\n" + normalized(address)
        self.address = address
        self.city = city
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct SpaceItem: Codable, Hashable, Identifiable, Sendable {
    public var host: String?
    public var hostId: String?
    public var city: String?
    public var id: String
    public var title: String
    public var distance: String
    public var rating: String
    public var image: String
    public var description: String
    public var category: String
    public var visitors: [String]
    public var saved: Bool
    public var address: String
    /// Curated interest ids (Interests.swift).
    public var interests: [String]? = nil
    public var hours: String
    public var x: Double
    public var y: Double
    public var latitude: Double?
    public var longitude: Double?
    public var listingSource: ListingSource? = nil
    /// The official website of a community listing.
    public var website: String? = nil
    public var live: Bool? = nil
    public var meetingPlaces: [CommunityPlace]? = nil
    public var photos: [SpacePhoto]? = nil
    public var own: Bool? = nil
    /// "community" or "venue" (a conference venue is only listed while it is active); nil: community.
    public var kind: String? = nil
    public var communityPlaces: [CommunityPlace] {
        if let meetingPlaces { return meetingPlaces }
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return [CommunityPlace(address: address, city: city, latitude: latitude, longitude: longitude)]
    }

}

/// A sticker, sent as its own message (no bubble): built-in (drawn from the app's packs by id)
/// or from the sender's own packs (`own`: its artwork travels with the message; web `types.ts`).
public struct MessageSticker: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var pack: String
    public var src: String
    public var alt: String
    public var own: OwnMessageSticker? = nil
    public init(id: String, pack: String, src: String, alt: String, own: OwnMessageSticker? = nil) {
        self.id = id; self.pack = pack; self.src = src; self.alt = alt; self.own = own
    }
}

/// A group event shown as a centred line in the chat (web `types.ts` GroupEvent,
/// docs/specs/group-chats.md).
public struct GroupEvent: Codable, Hashable, Sendable {
    /// `joined`: the joiner's own line after an invite link (`via: "link"`; `name` is the name
    /// they gave, for members who don't know them; docs/specs/group-invite-links.md).
    /// `timer`: the chat's disappearing-messages setting changed (`seconds`, 0 = off; one-to-one
    /// chats too; docs/specs/disappearing-messages.md, Disappearing.swift). `cleared` (any chat):
    /// someone cleared it for everyone up to `through` (docs/specs/chat-clear.md).
    public enum Kind: String, Codable, Sendable { case created, added, removed, left, renamed, photo, photo_removed, admin, joined, timer, cleared }
    public var type: Kind
    public var ids: [String]?
    public var name: String?
    public var admin: Bool?
    public var via: String?
    public var seconds: Int?
    public var through: Int?
    public init(type: Kind, ids: [String]? = nil, name: String? = nil, admin: Bool? = nil, via: String? = nil, seconds: Int? = nil,
                through: Int? = nil) {
        self.type = type; self.ids = ids; self.name = name; self.admin = admin; self.via = via; self.seconds = seconds
        self.through = through
    }
}

/// A group chat's details (web `types.ts` GroupMeta): the end-to-end encrypted name and photo,
/// the admins and the creator. `photo` holds the decrypted thumb (live) or the chosen one (demo).
public struct GroupMeta: Codable, Hashable, Sendable {
    public var name: String
    public var photo: Data?
    public var photoAi: Bool?
    public var admins: [String]
    public var creatorId: String
    /// This device waits for another device or an admin to add it.
    public var pending: Bool?
    /// The demo's invite link, kept with the group on this device (live: the core's sealed record).
    public var inviteLink: GroupInviteLink?
    /// The demo's open join requests (live: `LiveSession.joinRequests`).
    public var joinRequests: [GroupJoinRequest]?
    public init(name: String, photo: Data? = nil, photoAi: Bool? = nil, admins: [String], creatorId: String, pending: Bool? = nil,
                inviteLink: GroupInviteLink? = nil, joinRequests: [GroupJoinRequest]? = nil) {
        self.name = name; self.photo = photo; self.photoAi = photoAi; self.admins = admins; self.creatorId = creatorId; self.pending = pending
        self.inviteLink = inviteLink; self.joinRequests = joinRequests
    }
}

/// A photo or video in a chat message (web `types.ts` ChatMedia, docs/specs/chat-media.md). The
/// shape is known at once (width/height, the tiny `blur` preview as a data URL). Sizes come from
/// `local` files (just sent from this device), `stored` demo files, or the core (accounts).
public struct ChatMedia: Codable, Hashable, Sendable {
    /// Photos and videos (sizes, grid, viewer), voice messages and any other file (one part;
    /// docs/specs/chat-files.md).
    public enum Kind: String, Codable, Sendable { case image, video, audio, file }
    public var kind: Kind
    public var width: Int
    public var height: Int
    public var duration: Double?
    public var blur: String?
    public var filename: String?
    public var mime: String?
    /// Voice messages: 0…255 bars computed on the sender's device.
    public var waveform: [Int]? = nil
    /// Voice messages: the transcript made on the sender's device and sent encrypted with the
    /// audio (docs/specs/voice-transcription.md); nil when the sender had none.
    public var transcript: VoiceTranscript? = nil
    /// Voice messages: long pauses were shortened on the sender's device before sending
    /// (docs/specs/chat-files.md "Pauses"); the bubble says "Pauses removed".
    public var pausesRemoved: Bool? = nil
    /// Sender-generated document preview metadata, absent on older messages.
    public var thumbnail: Bool? = nil
    public var pages: Int? = nil
    public var summary: [String]? = nil
    /// Files: bytes.
    public var size: Int? = nil
    /// Files on this device by size (`thumb`, `feed`, `full`, `poster`): absolute paths of a just
    /// sent item, or names in the demo's chat media folder.
    public var local: [String: String]?
    public var stored: [String: String]?
    public init(kind: Kind, width: Int, height: Int, duration: Double? = nil, blur: String? = nil, filename: String? = nil,
                mime: String? = nil, local: [String: String]? = nil, stored: [String: String]? = nil) {
        self.kind = kind; self.width = width; self.height = height; self.duration = duration; self.blur = blur
        self.filename = filename; self.mime = mime; self.local = local; self.stored = stored
    }
}

/// The sender's own message while its media uploads (web `MessageUpload`).
public struct MessageUpload: Codable, Hashable, Sendable {
    /// `sent`: the server has it; its copy is read back next (docs/specs/chat-sending.md).
    public enum Phase: String, Codable, Sendable { case preparing, uploading, sending, sent, failed }
    public var phase: Phase
    public var done: Int
    public var total: Int
    public var error: String?
    public init(phase: Phase, done: Int = 0, total: Int = 0, error: String? = nil) {
        self.phase = phase; self.done = done; self.total = total; self.error = error
    }
}

public struct Message: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var authorId: String
    public var text: String
    public var time: String
    public var sticker: MessageSticker?
    public var sentAt: Date?
    /// Group events (joins, leaves, renames …): a system line, not a bubble.
    public var system: GroupEvent?
    /// Photos and videos (ChatMediaLogic.swift).
    public var media: [ChatMedia]?
    /// Name of a legacy encrypted file attachment.
    public var attachment: String?
    /// Only on the sender's device while sending.
    public var upload: MessageUpload?
    /// A call's history line ("Voice call · 4:12"; Calls.swift).
    public var call: CallRecord?
    /// A call's transcript sections (CallTranscribe.swift), shown instead of the text.
    public var callTranscript: CallTranscriptRecord?
    /// A call's AI summary (CallSummaries.swift), shown instead of the text with the AI sparkle.
    public var callSummary: CallSummaryRecord? = nil
    /// An AI summary of another message (`target`/`part`), shown there and never on its own (MessageSummaries.swift).
    public var messageSummary: MessageSummaryRecord? = nil
    public var details: ChatMessageDetails?
    /// Disappearing messages (docs/specs/disappearing-messages.md): when this message vanishes on
    /// every device (accounts: the core's `expires_at`; demo: stamped while the chat's timer is on).
    public var expiresAt: Date? = nil
    public init(id: String, authorId: String, text: String, time: String, sticker: MessageSticker? = nil, sentAt: Date? = nil,
                system: GroupEvent? = nil, media: [ChatMedia]? = nil, upload: MessageUpload? = nil) {
        self.id = id; self.authorId = authorId; self.text = text; self.time = time; self.sticker = sticker; self.sentAt = sentAt
        self.system = system; self.media = media; self.upload = upload
    }
}

public struct ChatCommunity: Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var moderation: CommunityReviewPolicy?

    public init(id: String, title: String, moderation: CommunityReviewPolicy? = nil) {
        self.id = id
        self.title = title
        self.moderation = moderation
    }
}

public struct Conversation: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var personIds: [String]
    public var title: String
    public var unread: Int
    public var messages: [Message]
    /// Chat list actions (web `types.ts`, browser-local there too; optional so older saved
    /// state decodes): pinned first, archived out of the list, muted until an ISO time or
    /// "always", a reminder at an ISO time.
    public var pinned: Bool?
    public var archived: Bool?
    public var mutedUntil: String?
    public var reminder: String?
    /// Reply reminders (web `types.ts`, `ReplyReminders.swift`): for account chats the server
    /// says since when the chat waits for your reply (`serverWaiting` true; `waitingSince` nil
    /// when you wrote last). Demo chats keep the time they were first seen waiting in
    /// `waitingStamp`. `replyRemindedFor` is the wait this device already reminded about.
    /// How far the account has read on any device (server sequence).
    public var readThrough: Int? = nil
    public var waitingSince: String?
    public var serverWaiting: Bool?
    public var waitingStamp: String?
    public var replyRemindedFor: String?
    /// Group chats only (GroupChats.swift).
    public var group: GroupMeta? = nil
    public var community: ChatCommunity? = nil
    /// Accounts, direct chats: this newly signed-in device isn't in the chat's encrypted group
    /// yet; it can read but not send until the other person or another of the account's devices
    /// opens SocialHub (groups: `group.pending`; web `Conversation.enrolling`).
    public var enrolling: Bool? = nil
    /// A message request in the regular chat UI (RequestChats.swift): built on this device, never
    /// a server chat.
    public var request: ChatRequest? = nil
    /// Accounts: the chat runs on the hybrid post-quantum suite for every member (core
    /// `post_quantum`; EncryptionLabel.swift; web `Conversation.postQuantum`). Unset: classical.
    public var postQuantum: Bool? = nil
    /// Account chats (docs/specs/chat-list.md; web `Conversation.listSequence`/`previewPending`):
    /// the server sequence the shown last message belongs to, and whether that message is still
    /// loading (a placeholder line instead of "Say hello", wrong for a chat with history).
    public var listSequence: Int? = nil
    public var previewPending: Bool? = nil
    /// `messages` holds only the cached last message (not read yet on this device).
    public var previewOnly: Bool? = nil
    /// Direct chats that started through a profile link (docs/specs/profile-links.md; web
    /// `Conversation.link`): "received" (they wrote via your link) or "sent" (you wrote via theirs).
    public var link: String? = nil
    /// 1:1 account chats: whether the other person is marked as met (an active connection, from
    /// the server's `met`). Only then can you call (`CallMet`; web `Conversation.met`).
    public var met: Bool? = nil
    /// Disappearing messages (docs/specs/disappearing-messages.md; web `Conversation.disappearing`):
    /// seconds after sending that new messages vanish for everyone (nil or 0: off). Accounts: from
    /// the core (`chat_disappearing`), with `disappearingCanChange` (groups: admins only).
    public var disappearing: Int? = nil
    public var disappearingCanChange: Bool? = nil
    /// Live chats: delivered and read receipts (ChatReceipts.swift; never saved in the cache).
    public var receipts: ChatReceipts? = nil
    /// Account chats: the server's time of the last message this account can see, sent or
    /// received (ISO; docs/specs/chat-list.md "Order"; web `Conversation.lastActivityAt`).
    public var lastActivityAt: String? = nil
}

public struct SharePreset: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var displayName: String
    public var channels: [String]
    public var color: String
}

public struct Project: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var description: String
    public var image: String
    public var memberIds: [String]
    public var spaceId: String
    public var postIds: [String]?
    public var eventIds: [String]?
    public var following: Bool?
    // Real or composed projects (web types.ts Project):
    public var body: ProjectBody? = nil
    public var audience: ItemAudience? = nil
    public var ownerId: String? = nil
    public var own: Bool? = nil
    public var links: [ItemLink]? = nil
    public var interests: [String]? = nil
    /// Media count (the media are in the post media store under the project id).
    public var mediaCount: Int? = nil
    public var ai: Bool? = nil
    public var status: String? = nil
    public var moderationReason: String? = nil
    public var live: Bool? = nil
}

/// Who sees an event or project: everyone, people you've met, close friends, or (events) invited connections.
public enum ItemAudience: String, Codable, CaseIterable, Hashable, Sendable {
    case everyone = "public", met, close, invited
}

public enum RsvpStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case going, interested
    case notGoing = "not_going"
}

/// A person as an event shows them (connections going, attendees).
public struct ItemPerson: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

/// RSVP state from the server: plain counts, your answer, and only your own connections who are going.
public struct EventRsvp: Codable, Hashable, Sendable {
    public var going: Int
    public var interested: Int
    public var mine: RsvpStatus?
    public var connectionsGoing: [ItemPerson]
    /// Sign-ups the host approves: your sign-up's state; `pending` counts waiting sign-ups (host only).
    public var approval: SignupApproval? = nil
    public var pending: Int? = nil
    public init(going: Int = 0, interested: Int = 0, mine: RsvpStatus? = nil, connectionsGoing: [ItemPerson] = [],
                approval: SignupApproval? = nil, pending: Int? = nil) {
        self.going = going; self.interested = interested; self.mine = mine; self.connectionsGoing = connectionsGoing
        self.approval = approval; self.pending = pending
    }
    /// Older payloads and fixtures have no `interested` count: read it as 0 instead of failing the whole decode.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        going = try c.decodeIfPresent(Int.self, forKey: .going) ?? 0
        interested = try c.decodeIfPresent(Int.self, forKey: .interested) ?? 0
        mine = try c.decodeIfPresent(RsvpStatus.self, forKey: .mine)
        connectionsGoing = try c.decodeIfPresent([ItemPerson].self, forKey: .connectionsGoing) ?? []
        approval = try c.decodeIfPresent(SignupApproval.self, forKey: .approval)
        pending = try c.decodeIfPresent(Int.self, forKey: .pending)
    }
}

/// A sign-up the host approves: waiting, accepted or declined.
public enum SignupApproval: String, Codable, Hashable, Sendable { case pending, accepted, declined }

/// Who sees a public event's address: everyone, or only people who signed up (others see an area).
public enum AddressVisibility: String, Codable, Hashable, Sendable { case everyone, attendees }

/// The area circle as the core sends it (`item.place.area`).
public struct EventArea: Codable, Hashable, Sendable {
    public var latE6: Int
    public var lonE6: Int
    public var radiusM: Int
    enum CodingKeys: String, CodingKey { case latE6 = "lat_e6", lonE6 = "lon_e6", radiusM = "radius_m" }
    public init(latE6: Int, lonE6: Int, radiusM: Int) { self.latE6 = latE6; self.lonE6 = lonE6; self.radiusM = radiusM }
}

/// One custom text question of an event's sign-up form.
public struct SignupQuestion: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var required: Bool
    public init(id: String, text: String, required: Bool) { self.id = id; self.text = text; self.required = required }
}

/// An event's sign-up rules: approval by the host and the sign-up form
/// (docs/specs/events-projects.md "Address and sign-ups").
public struct EventSignup: Codable, Hashable, Sendable {
    public var approval: Bool?
    public var questions: [SignupQuestion]?
    public init(approval: Bool? = nil, questions: [SignupQuestion]? = nil) { self.approval = approval; self.questions = questions }
}

public struct ItemLink: Codable, Hashable, Sendable {
    public var url: String
    public var label: String?
    public init(url: String, label: String? = nil) { self.url = url; self.label = label }
}

/// Where an event takes place: the address (required unless online) and its map position. A
/// place only attendees see comes back as `{visibility: attendees, hidden: true, area}` for
/// everyone else (no address).
public struct EventPlace: Codable, Hashable, Sendable {
    public var address: String
    public var label: String?
    public var latE6: Int?
    public var lonE6: Int?
    public var visibility: AddressVisibility?
    public var hidden: Bool?
    public var area: EventArea?
    public var spaceId: String?
    public var osmId: String?
    enum CodingKeys: String, CodingKey {
        case address, label, latE6 = "lat_e6", lonE6 = "lon_e6", visibility, hidden, area
        case spaceId = "space_id", osmId = "osm_id"
    }
    public init(address: String, label: String? = nil, latE6: Int? = nil, lonE6: Int? = nil,
                visibility: AddressVisibility? = nil, hidden: Bool? = nil, area: EventArea? = nil,
                spaceId: String? = nil, osmId: String? = nil) {
        self.address = address; self.label = label; self.latE6 = latE6; self.lonE6 = lonE6
        self.visibility = visibility; self.hidden = hidden; self.area = area
        self.spaceId = spaceId; self.osmId = osmId
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        label = try c.decodeIfPresent(String.self, forKey: .label)
        latE6 = try c.decodeIfPresent(Int.self, forKey: .latE6)
        lonE6 = try c.decodeIfPresent(Int.self, forKey: .lonE6)
        visibility = try c.decodeIfPresent(AddressVisibility.self, forKey: .visibility)
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden)
        area = try c.decodeIfPresent(EventArea.self, forKey: .area)
        spaceId = try c.decodeIfPresent(String.self, forKey: .spaceId)
        osmId = try c.decodeIfPresent(String.self, forKey: .osmId)
    }
    /// Saving sends what the host typed and chose; the circle and the hidden flag are the server's.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(address, forKey: .address)
        try c.encodeIfPresent(label, forKey: .label)
        try c.encodeIfPresent(latE6, forKey: .latE6)
        try c.encodeIfPresent(lonE6, forKey: .lonE6)
        try c.encodeIfPresent(visibility, forKey: .visibility)
        try c.encodeIfPresent(spaceId, forKey: .spaceId)
        try c.encodeIfPresent(osmId, forKey: .osmId)
    }
}

/// The body of an event as the core stores it (encrypted for private audiences).
public struct EventBody: Codable, Hashable, Sendable {
    public var title: String
    public var text: String
    public var startsAt: String
    public var endsAt: String
    public var timezone: String
    public var place: EventPlace?
    public var online: ItemLink?
    public var external: ItemLink?
    public var interests: [String]?
    public var signup: EventSignup?
    public var parentEventId: String?
    public var ticketRequired: Bool?
    enum CodingKeys: String, CodingKey {
        case title, text, timezone, place, online, external, interests, signup
        case startsAt = "starts_at", endsAt = "ends_at", parentEventId = "parent_event_id", ticketRequired = "ticket_required"
    }
    public init(title: String, text: String, startsAt: String, endsAt: String, timezone: String,
                place: EventPlace? = nil, online: ItemLink? = nil, external: ItemLink? = nil, interests: [String]? = nil,
                signup: EventSignup? = nil, parentEventId: String? = nil, ticketRequired: Bool? = nil) {
        self.ticketRequired = ticketRequired
        self.title = title; self.text = text; self.startsAt = startsAt; self.endsAt = endsAt; self.timezone = timezone
        self.place = place; self.online = online; self.external = external; self.interests = interests; self.signup = signup; self.parentEventId = parentEventId
    }
}

public struct ProjectBody: Codable, Hashable, Sendable {
    public var title: String
    public var text: String
    public var links: [ItemLink]?
    public var interests: [String]?
    public var startsAt: String?
    /// A place typed as text (not a space).
    public var location: String?
    /// The space the project happens at (privacy-architecture.md PA-34): inside the sealed body
    /// for met and close-friends projects, public only for public projects.
    public var space: ProjectSpace?
    /// Or the event it happens at (a hackathon): same rules as `space`; at most one of the two.
    public var event: ProjectSpace?
    /// Spaces, events and projects named with "@" in the text (snapshots, like chat mentions).
    public var mentions: [ProjectMention]?
    enum CodingKeys: String, CodingKey { case title, text, links, interests, location, space, event, mentions; case startsAt = "starts_at" }
    public init(title: String, text: String, links: [ItemLink]? = nil, interests: [String]? = nil,
                startsAt: String? = nil, location: String? = nil, space: ProjectSpace? = nil, event: ProjectSpace? = nil,
                mentions: [ProjectMention]? = nil) {
        self.title = title; self.text = text; self.links = links; self.interests = interests
        self.startsAt = startsAt; self.location = location; self.space = space; self.event = event; self.mentions = mentions
    }
}

/// `{id, name?}` of a project's space or event (PA-34 sealed body shape).
public struct ProjectSpace: Codable, Hashable, Sendable {
    public var id: String
    public var name: String?
    public init(id: String, name: String? = nil) { self.id = id; self.name = name }
}

/// A mention snapshot in a project body, snake_case like the core's chat mentions.
public struct ProjectMention: Codable, Hashable, Sendable {
    public var kind: ChatMention.Kind
    public var id: String
    public var name: String
    public var startsAt: String?
    public var area: String?
    enum CodingKeys: String, CodingKey { case kind, id, name, area; case startsAt = "starts_at" }
    public init(_ mention: ChatMention) {
        kind = mention.kind; id = mention.id; name = mention.name; startsAt = mention.startsAt; area = mention.area
    }
    public var mention: ChatMention { ChatMention(kind: kind, id: id, name: name, startsAt: startsAt, area: area) }
}

public struct StickerPack: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var stickers: [MessageSticker]
}

public struct EmojiItem: Codable, Hashable, Sendable {
    public var char: String
    public var name: String
    public var keywords: [String]
}

public struct EmojiCategory: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var label: String
    public var icon: String
    public var items: [EmojiItem]
}

/// "instagram" | "whatsapp" | "signal" | "telegram" | "link" | "text"
public enum ContactPlatform: String, Codable, Hashable, Sendable, CaseIterable {
    case instagram, whatsapp, signal, telegram, linkedin, tiktok, bluesky, mastodon, link, text
}

/// One scanned/pasted account. `raw` is exactly what was scanned; the rest is derived for display.
public struct LinkedAccount: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var platform: ContactPlatform
    public var kind: String
    public var raw: String
    public var href: String?
    public var label: String
    public var handle: String?
    public var phone: String?
    public var note: String?
    public var addedAt: String
    /// "camera" | "photo" | "paste" | "typed" (native adds "nfc")
    public var via: String
    public init(id: String, platform: ContactPlatform, kind: String, raw: String, href: String?, label: String,
                handle: String? = nil, phone: String? = nil, note: String? = nil, addedAt: String, via: String) {
        self.id = id; self.platform = platform; self.kind = kind; self.raw = raw; self.href = href
        self.label = label; self.handle = handle; self.phone = phone; self.note = note
        self.addedAt = addedAt; self.via = via
    }
}

/// A contact you created on this device (add-contact flow).
public struct SavedContact: Codable, Hashable, Identifiable, Sendable {
    public var imported: Bool?
    public var notMet: Bool?
    public var importSource: String?
    public var backgroundId: String?
    public var id: String
    public var name: String
    public var email: String
    public var phone: String
    public var notes: String
    public var accounts: [LinkedAccount]?
    public var addedAt: String?
    public var updatedAt: String?
    public var photoId: String?
    public var homeCities: [String]?
    public var meetingPlace: MeetingPlace?
    public var homeAddress: HomeAddress?
    /// Centres of home cities picked from suggestions, keyed by "City, Country" (People map).
    public var homeCityPoints: [String: GeoPoint]?
    public var closeFriend: Bool?
    /// A birthday entered by hand or read from the phone contact card; private to the owner.
    public var birthday: BirthdayDay?
    /// The owner's order of ways to reach the contact (platform keys; first = used by Message).
    /// Part of the contact's encrypted data (core field `messenger_order`).
    public var messengerOrder: [String]?
    public init(id: String, name: String, email: String = "", phone: String = "", notes: String = "",
                accounts: [LinkedAccount]? = nil, addedAt: String? = nil, updatedAt: String? = nil,
                photoId: String? = nil, homeCities: [String]? = nil, meetingPlace: MeetingPlace? = nil,
                homeAddress: HomeAddress? = nil, homeCityPoints: [String: GeoPoint]? = nil, closeFriend: Bool? = nil, backgroundId: String? = nil, birthday: BirthdayDay? = nil) {
        self.birthday = birthday
        self.id = id; self.name = name; self.email = email; self.phone = phone; self.notes = notes
        self.accounts = accounts; self.addedAt = addedAt; self.updatedAt = updatedAt; self.photoId = photoId
        self.homeCities = homeCities; self.meetingPlace = meetingPlace; self.homeAddress = homeAddress
        self.homeCityPoints = homeCityPoints; self.closeFriend = closeFriend; self.backgroundId = backgroundId
    }
}

/// Top-level sections, in the bottom bar order, plus the two full-screen routes.
public enum AppSection: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case people, posts, events, spaces, chats
    case addContact = "add_contact"
    case profile
    public var id: String { rawValue }
    /// The five bottom-bar sections, in order (web `sectionOrder`).
    public static let tabs: [AppSection] = [.people, .posts, .events, .spaces, .chats]
    public var title: String {
        switch self {
        case .people: L10n.Common.people
        case .posts: L10n.Common.posts
        case .events: L10n.Common.events
        case .spaces: L10n.Common.spaces
        case .chats: L10n.Common.chats
        case .addContact: L10n.Shell.sectionAddContact
        case .profile: L10n.Common.profile
        }
    }
    /// +1 when `to` is to the right of `self` in the bottom bar, -1 when left, 0 otherwise (web `sectionDirection`).
    public func direction(to other: AppSection) -> Int {
        guard let a = Self.tabs.firstIndex(of: self), let b = Self.tabs.firstIndex(of: other), a != b else { return 0 }
        return b > a ? 1 : -1
    }
}

/// Maps a web static path to the asset-catalog name written by `export-apple-fixtures.mjs`:
/// "/images/marco.jpg" → "photo-marco", "/stickers/hello/wave.svg" → "sticker-hello-wave".
public enum AssetName {
    public static func forWebPath(_ path: String) -> String? {
        var clean = path.hasPrefix("/") ? String(path.dropFirst()) : path
        if let dot = clean.lastIndex(of: "."), !clean[dot...].contains("/") { clean = String(clean[..<dot]) }
        let parts = clean.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        let prefix: String
        switch parts[0] {
        case "images": prefix = "photo"
        case "stickers": prefix = "sticker"
        case "figma": prefix = "figma"
        default: return nil
        }
        return ([prefix] + parts.dropFirst()).joined(separator: "-")
    }
}
