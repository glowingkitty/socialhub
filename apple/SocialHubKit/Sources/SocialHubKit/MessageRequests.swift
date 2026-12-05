// Message requests (docs/specs/message-requests.md "Message requests"): a short, end-to-end
// encrypted first message (text only, 1–500 characters) from a signed-up account to someone it
// hasn't met. The recipient sees them in their own section at the top of People ("Wants to
// message you", one swipeable card at a time); Accept opens a normal 1:1 chat whose first
// message is the request, Decline is silent and can be undone in Settings. Here: the request
// model (as the core's `message_requests` op returns it, text already opened on this device),
// the discovery and public-profile settings, the text check (mirrors the core's `checked_text`),
// the wording, and the demo's requests for fixture mode.
//
// Web counterparts: frontend/src/lib/public-directory.ts (MessageRequest, checkRequestText),
// frontend/src/lib/components/MessageRequestCards.tsx, RequestComposer.tsx,
// MessageRequestSettings.tsx, PublicProfileForm.tsx, frontend/src/lib/demo.ts (demo message requests)
import Foundation

/// One message request, incoming or outgoing.
public struct MessageRequest: Identifiable, Equatable, Sendable {
    /// The other person's public fields.
    public struct Person: Equatable, Sendable {
        /// Account id (no prefix).
        public var id: String
        public var username: String
        public var name: String
        public var city: String?
        public var photoVersion: Int?
        public init(id: String, username: String, name: String, city: String? = nil, photoVersion: Int? = nil) {
            self.id = id; self.username = username; self.name = name; self.city = city; self.photoVersion = photoVersion
        }
    }

    public var id: String
    /// `pending`, `accepted` or `declined` (an outgoing decline still reads `pending`).
    public var state: String
    /// The 1:1 chat an accepted request opened.
    public var chatId: String?
    public var createdAt: String
    /// The first message, opened on this device; nil when it can't be read here.
    public var text: String?
    public var unreadable: Bool
    public var person: Person
    /// The card's person id in the app (live: `acct:<id>`; demo: the fixture id).
    public var personId: String
    /// The card picture (live: the public picture URL; demo: the fixture avatar).
    public var avatar: String

    public init(id: String, state: String = "pending", chatId: String? = nil, createdAt: String = "", text: String?,
                unreadable: Bool = false, person: Person, personId: String? = nil, avatar: String = "") {
        self.id = id; self.state = state; self.chatId = chatId; self.createdAt = createdAt; self.text = text
        self.unreadable = unreadable; self.person = person
        self.personId = personId ?? LiveMirror.personPrefix + person.id; self.avatar = avatar
    }

    /// A row of the core's `message_requests` op; nil without an id or person.
    public init?(_ json: JSONValue, api: URL? = nil) {
        guard let id = json["id"].text, let personId = json["person"]["id"].text else { return nil }
        let username = json["person"]["username"].string ?? ""
        let name = json["person"]["name"].text ?? username
        let person = Person(id: personId, username: username, name: name, city: json["person"]["city"].text,
                            photoVersion: json["person"]["photo_version"].int)
        let text = json["text"].string
        self.init(id: id, state: json["state"].text ?? "pending", chatId: json["chat_id"].text,
                  createdAt: json["created_at"].string ?? "", text: text,
                  unreadable: json["unreadable"].bool ?? (text == nil), person: person,
                  avatar: PublicPreviewAPI.photoURL(api: api, author: personId, version: person.photoVersion))
    }

    /// The name on the card: the public name, else the username.
    public var name: String { person.name.isEmpty ? person.username : person.name }
    public var isPending: Bool { state == "pending" }
}

extension InAppBanner {
    /// A new message request (web social.ts): "<name> wants to message you".
    public static func messageRequest(_ request: MessageRequest) -> InAppBanner {
        InAppBanner(id: "message-request-\(request.id)", kind: .request, title: MessageRequestCopy.banner(request.name),
                    body: MessageRequestCopy.bannerDetail, avatar: request.avatar, target: .requests, personId: request.personId)
    }
}

/// `message_requests`: incoming (shown in People or, with `declined`, in Settings) and outgoing.
public struct MessageRequestList: Equatable, Sendable {
    public var incoming: [MessageRequest]
    public var outgoing: [MessageRequest]
    public init(incoming: [MessageRequest] = [], outgoing: [MessageRequest] = []) { self.incoming = incoming; self.outgoing = outgoing }
    public init(_ json: JSONValue, api: URL? = nil) {
        incoming = (json["incoming"].array ?? []).compactMap { MessageRequest($0, api: api) }
        outgoing = (json["outgoing"].array ?? []).compactMap { MessageRequest($0, api: api) }
    }

    /// The pending incoming requests (the People section's cards).
    public var pendingIncoming: [MessageRequest] { incoming.filter(\.isPending) }

    /// Whether a request to `accountId` was sent ("Request sent"); declines look pending.
    public func sent(to accountId: String) -> Bool {
        outgoing.contains { $0.person.id == PublicDirectory.accountId(accountId) }
    }
}

/// Settings → Privacy and security (`GET|PUT /settings/discovery`).
public struct DiscoverySettings: Equatable, Sendable {
    /// Listed in People (the setting shows the inverse: "Hide me from People discovery").
    public var listed: Bool
    /// "Allow message requests from people you haven't met".
    public var messageRequests: Bool
    public init(listed: Bool = true, messageRequests: Bool = true) { self.listed = listed; self.messageRequests = messageRequests }
    public init(_ json: JSONValue) {
        listed = json["listed"].bool ?? true
        messageRequests = json["message_requests"].bool ?? true
    }
    public var hidden: Bool { !listed }
}

/// Your own public profile fields (`GET|PUT /me/public-profile`), edited in place in About me.
public struct OwnPublicProfile: Equatable, Sendable {
    public var name: String?
    public var city: String?
    /// The city's centre (the server keeps two decimals, about 1 km: the city, not an address).
    public var cityPoint: GeoPoint?
    public var username: String?
    /// The public "about me" (moderated) and the messenger links marked public (OwnAbout.swift).
    public var about: String?
    public var links: [PublicLink]
    /// The About me story's public items, in order (AboutStory.swift).
    public var story: [StoryItem] = []
    public init(name: String? = nil, city: String? = nil, cityPoint: GeoPoint? = nil, username: String? = nil,
                about: String? = nil, links: [PublicLink] = []) {
        self.name = name; self.city = city; self.cityPoint = cityPoint; self.username = username
        self.about = about; self.links = links
    }
    public init(_ json: JSONValue) {
        name = json["name"].text
        city = json["city"].text
        if let point = json["city_point"].array, point.count == 2, let lat = point[0].double, let lon = point[1].double {
            cityPoint = GeoPoint(latitude: lat, longitude: lon)
        } else { cityPoint = nil }
        username = json["username"].text
        about = json["about"].text
        links = PublicLink.list(json["links"])
        story = StoryItem.list(json["story"], visibility: .everyone)
    }
}

/// The first message check (mirrors the core's `checked_text`): trimmed, 1–500 characters,
/// no control characters except newline and tab.
public enum MessageRequestText {
    public static let maxChars = 500

    public enum Problem: String, Error, Equatable, Sendable {
        case empty = "message_request_empty"
        case tooLong = "message_request_too_long"
        case invalid = "message_request_invalid"
    }

    public static func checked(_ text: String) -> Result<String, Problem> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .failure(.empty) }
        if trimmed.unicodeScalars.count > maxChars { return .failure(.tooLong) }
        if trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t" }) {
            return .failure(.invalid)
        }
        return .success(trimmed)
    }

    public static func isValid(_ text: String) -> Bool {
        if case .success = checked(text) { return true }
        return false
    }

    /// The counter under the field: "N/500" (characters of the trimmed text, as the core counts).
    public static func counter(_ text: String) -> String {
        "\(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count)/\(maxChars)"
    }
}

/// The wording (web MessageRequestCards / RequestComposer / MessageRequestSettings).
public enum MessageRequestCopy {
    // People section
    public static let title = "Wants to message you"
    /// The accept stamp and the caption under the check (web MESSAGE_COPY.accept).
    public static let accept = "Reply"
    public static let rejectStamp = "Decline"
    public static let report = "Report"
    public static let block = "Block"
    public static func more(_ count: Int) -> String? {
        count <= 0 ? nil : count == 1 ? "1 more request" : "\(count) more requests"
    }
    /// The line under the name on the card.
    public static func detail(_ request: MessageRequest) -> String {
        request.person.city.map { "Message request · \($0)" } ?? "Message request"
    }
    public static func acceptLabel(_ name: String) -> String { "Accept message request from \(name)" }
    public static func declineLabel(_ name: String) -> String { "Decline message request from \(name)" }
    public static let declineHint = "They aren’t told."
    public static func accepted(_ name: String) -> String { "Chat with \(name) opened." }
    public static func declined(_ name: String) -> String { "Declined \(name). You can undo this in Settings." }
    public static func cardLabel(_ name: String) -> String { "\(name) wants to message you." }
    public static let unreadable = "This message couldn’t be opened on this device."
    public static func blockQuestion(_ name: String) -> String { "Block \(name)?" }
    public static func blockConfirm(_ name: String) -> String {
        "\(name) can’t send you message requests or see you in People anymore. They aren’t told."
    }
    public static func blocked(_ name: String) -> String { "\(name) is blocked. They can’t send you requests anymore." }
    public static let reported = "Thanks for reporting. A person will look at it."

    // A public profile (the request itself is written in a request chat, RequestChats.swift)
    public static let message = "Message"
    /// The profile's Message button once a request is pending.
    public static let sent = "Request sent"
    public static let guest = "Sign up to send message requests"

    // Settings → Privacy and security
    public static let settingsTitle = "Message requests and People"
    public static let allowSetting = "Allow message requests from people you haven’t met"
    public static let allowHelp = "When off, your Message button is hidden for people you haven’t met."
    public static let hideSetting = "Hide me from People discovery"
    public static let hideHelp = "Your public profile stays reachable by link, but isn’t listed in People."
    public static let declinedList = "Declined message requests"
    public static let declinedNote = "They aren’t told. To them, the request still looks sent, and they can’t send another until you undo it."
    public static let noDeclined = "No declined message requests."
    public static func undoLabel(_ name: String) -> String { "Undo decline: \(name)" }
    public static func restored(_ name: String) -> String { "\(name) is back in your requests in People." }

    // Notifications
    public static let emailSetting = "New message requests"
    public static func banner(_ name: String) -> String { "\(name) wants to message you" }
    public static let bannerDetail = "Tap to read their first message in People"
    public static let push = "New message request"
    /// The chat's first message when it came from an accepted request.
    public static let chatLabel = "Message request"

    // Edit profile
    public static let publicProfileTitle = "Public profile"
    public static let publicCity = "Public city"
    public static let publicCityHelp = "Shown on your public profile and used to sort People by distance. Only the city, never your address."
    public static let publicName = "Public display name"
    public static let savePublicProfile = "Save public profile"

    // People directory
    public static let directoryFailed = "Public profiles couldn’t load."
    public static let directoryMoreFailed = "More public profiles couldn’t load."
    public static let directoryLoading = "Loading more people…"

    /// A request chat's error for a core/server error (web `messageRequestError`).
    public static func error(_ message: String) -> String {
        if message.contains("message_request_empty") { return "Write a first message." }
        if message.contains("message_request_too_long") { return "Keep it to \(MessageRequestText.maxChars) characters." }
        if message.contains("message_requests_off") { return "They don’t take message requests right now." }
        if message.contains("rate_limited") || message.contains("429") { return "You sent many message requests today. Try again tomorrow." }
        if message.contains("message_request_waiting") { return "They already sent you a request. Look in People." }
        if message.contains("already_connected") { return "You’re already connected. Open your chat instead." }
        if message.contains("signup_required") { return "Sign up to send message requests." }
        return "Couldn’t send it. Try again."
    }
}

/// The demo's message requests (fixture mode): a fixture person you haven't met wrote a first message
/// (web demo-message-requests.ts; jonas only: other requesters would be connections).
/// Declines are kept in `DemoState.dismissedMessageRequests` (person ids); accepting opens a
/// demo chat whose first message is the request text.
public enum DemoMessageRequests {
    public static let prefix = "demo-message-request-"
    public static let requesters: [(personId: String, text: String)] = [
        ("jonas", "Hi! Our Sunday canal loop passes your street. Want to join us this week?"),
    ]

    static func view(_ person: SocialHubKit.Person, text: String) -> MessageRequest {
        let city = PeopleDirectory.firstPart(person.homeCity ?? person.location)
        return MessageRequest(id: prefix + person.id, text: text,
                              person: .init(id: person.id, username: person.handle, name: person.name, city: city.isEmpty ? nil : city),
                              personId: person.id, avatar: person.avatar)
    }

    /// Requests still open: not declined and not accepted.
    public static func pending(people: [SocialHubKit.Person], dismissed: [String]?, accepted: [String] = []) -> [MessageRequest] {
        requesters.compactMap { entry in
            guard !(dismissed ?? []).contains(entry.personId), !accepted.contains(entry.personId),
                  let person = people.first(where: { $0.id == entry.personId }) else { return nil }
            return view(person, text: entry.text)
        }
    }

    /// Declined requests (Settings → Declined message requests, with Undo).
    public static func declined(people: [SocialHubKit.Person], dismissed: [String]?) -> [MessageRequest] {
        requesters.compactMap { entry in
            guard (dismissed ?? []).contains(entry.personId), let person = people.first(where: { $0.id == entry.personId }) else { return nil }
            return view(person, text: entry.text)
        }
    }

    public static func personId(ofRequest id: String) -> String {
        id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id
    }

    /// The first message of a demo request (the accepted chat starts with it).
    public static func text(ofRequest id: String) -> String? {
        let person = personId(ofRequest: id)
        return requesters.first { $0.personId == person }?.text
    }
}
