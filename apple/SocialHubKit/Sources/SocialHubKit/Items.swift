// Events and projects (docs/specs/events-projects.md): the wording shared with the web, the
// error sentences, date and time helpers in the device's time zone, the mapping from core views
// to `EventItem`/`Project`, and the on-device demo (fixture mode). Production logic (encryption,
// signatures, validation, calendar files for real events) stays in the shared Rust core.
//
// Web counterparts: frontend/src/lib/gatherings.ts (wording, ITEM_ERRORS, dates, toEventItem,
// toProject, fixtureEvents, fixtureProjects, demoIcs, fileName),
// frontend/src/lib/components/EventDetailParts.tsx (RSVP_NOTICE, rsvpSummary)
import Foundation

// MARK: Wording (the web uses the same copy)

public struct AudienceOption: Hashable, Sendable {
    public var audience: ItemAudience
    public var label: String
    public var hint: String
}

public enum ItemCopy {
    public static let eventAudiences: [AudienceOption] = [
        AudienceOption(audience: .everyone, label: "Everyone", hint: "Public: anyone can find it, also on the map."),
        AudienceOption(audience: .met, label: "People you’ve met", hint: "End-to-end encrypted: only people you’ve met in person."),
        AudienceOption(audience: .close, label: "Close friends", hint: "End-to-end encrypted: only your close friends."),
        AudienceOption(audience: .invited, label: "Only people I invite", hint: "End-to-end encrypted: only the people you pick."),
    ]
    public static let projectAudiences = eventAudiences.filter { $0.audience != .invited }

    public static func badge(_ audience: ItemAudience) -> String {
        switch audience {
        case .everyone: "Public"
        case .met: "People you’ve met"
        case .close: "Close friends"
        case .invited: "Invited only"
        }
    }

    public static let onlineNudgeTitle = "Events work noticeably better in person"
    public static let onlineNudge = "People who meet face to face get to know each other far better. Could this happen somewhere you can all meet? If it really has to be online, add the link people use to join."
    public static let meetInPerson = "Meet in person instead"
    public static let externalCheck = "This event is on an external platform"
    public static let externalHint = "Add the link to the event page. SocialHub never opens or copies that page: you enter the details here yourself."
    public static let addressHint = "Required: events are about meeting in person. Find it on the map so people nearby see it."
    public static let onMap = "On the map."
    public static let nothingFound = "Nothing found. You can keep the address as typed."
    public static let editAudience = "Who can see it stays as it was created."
    public static let noConnections = "Connect with people first to invite them."
    public static let publicFooter = "Public events are checked against the community guidelines."
    public static let privateFooter = "End-to-end encrypted. Reports are still possible."
    public static let createHeading = "Make a plan. Invite your people."
    public static let projectHeading = "Share what you’re making"

    // Address and sign-ups (web gatherings.ts "address and sign-ups").
    /// The area circle's radius (the server's `AREA_RADIUS_M`).
    public static let areaRadiusM = 500.0
    public static let addressChoiceLegend = "Who sees the address"
    public static let addressChoices: [(AddressVisibility, String, String)] = [
        (.attendees, "Only people who sign up", "Everyone else sees an area of about 500 m on the map, not the exact place."),
        (.everyone, "Show it to everyone", "Anyone who can see the event sees the address."),
    ]
    public static let addressPrivateHint = "Only the people who can see this event see the address."
    public static let addressHidden = "The exact address is shown to people who sign up."
    public static let addressPending = "You’ll see the exact address once the host accepts your sign-up."
    public static let addressArea = "Somewhere in this area"
    public static let signupLegend = "Sign-ups"
    public static let approvalLabel = "Approve each sign-up"
    public static let approvalHint = "People who sign up wait until you accept them."
    public static let questionsLabel = "Questions for people who sign up (optional)"
    public static let questionsHint = "Only you see the answers. They’re deleted 30 days after the event."
    public static let addQuestion = "Add a question"
    public static let requiredLabel = "Required"
    public static let questionPlaceholder = "What should people tell you?"
    public static let signupFormHint = "Only the host sees your answers."
    public static let hostListHint = "Only you as the host see this list and the answers."
    public static let maxQuestions = 10
    public static let maxQuestion = 200
    public static let maxAnswer = 1000
    public static let ask = "Ask to join"
    public static let pending = "Waiting for the host · Withdraw"
    public static let declined = "The host declined your sign-up."
    public static let askedHost = "Asked the host. You’ll get a notice when they decide."
    public static func signupTitle(_ title: String) -> String { "Sign up for \(title)" }
    public static func approvalText(_ a: SignupApproval) -> String {
        switch a {
        case .pending: "Waiting for you"
        case .accepted: "Accepted"
        case .declined: "Declined"
        }
    }
    public static func seeWhoIsComing(pending: Int) -> String {
        pending > 0 ? "See who’s coming (\(pending) waiting)" : "See who’s coming"
    }
    public static func decided(_ name: String, accepted: Bool) -> String {
        accepted ? "\(name) can come. They get a notice." : "\(name)’s sign-up was declined."
    }
    /// What a reader who can't see the address is told.
    public static func hiddenAddress(_ rsvp: EventRsvp?) -> String {
        rsvp?.approval == .pending ? addressPending : addressHidden
    }

    public static let join = "Join event"
    public static let leave = "Going · Leave event"
    public static let interested = "Interested"
    public static let notGoing = "Not going"
    public static let over = "This event is over."
    public static let externalNote = "The host added this link. SocialHub doesn’t check that page."
    public static let joinOnline = "Join online"
    public static let onlineEvent = "Online event"
    public static let nobodyAnswered = "Nobody has answered yet."
    public static let hostOnly = "Only you as the host see this list."
    public static let noConnectionsGoing = "None of your connections are going yet."
    public static let deleteQuestion = "Delete this event? People who answered are told it was cancelled."
    public static let deleteProjectQuestion = "Delete this project? Its photos and videos are deleted too."

    /// What the toast says after answering (web `RSVP_NOTICE`); nil: left.
    public static func rsvpNotice(_ status: RsvpStatus?) -> String {
        switch status {
        case .going: "You’re going! Added to your events."
        case .interested: "Marked as interested."
        case .notGoing: "Thanks for letting the host know."
        case nil: "You’re no longer marked as going."
        }
    }

    /// "Tickets / details on lu.ma".
    public static func externalLabel(_ host: String?) -> String {
        host.map { "Tickets / details on \($0)" } ?? "Tickets / details"
    }

    /// "3 going · 1 interested": plain counts, the same for everyone.
    public static func summary(_ rsvp: EventRsvp?) -> String? {
        rsvp.map { "\($0.going) going · \($0.interested) interested" }
    }

    public static func notice(_ kind: ItemNoticeKind, title: String) -> String {
        switch kind {
        case .invited: "You’re invited to \(title)."
        case .changed: "\(title) has changed. Check the time and place."
        case .cancelled: "\(title) was cancelled."
        case .signup: "Someone asked to join \(title)."
        case .accepted: "You’re in! The host accepted your sign-up for \(title)."
        case .declined: "The host declined your sign-up for \(title)."
        }
    }

    /// The composer's status line while saving (web EventComposer `progressText`).
    public static func progress(_ stage: PostingStage?, project: Bool = false) -> String {
        switch stage {
        case nil, .preparing?, .done?: ""
        case .uploading(let done, let total, let file, let files)?:
            project ? "Uploading…"
                : "Uploading \(files > 1 ? "file \(file) of \(files)" : "the cover")… \(total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0)%"
        case .checking?: "Checking against the community guidelines…"
        case .sending?: project ? "Saving your project…" : "Saving your event…"
        }
    }

    /// The toast after saving (web EventComposer / ProjectComposer).
    public static func saved(status: String, editing: Bool, project: Bool) -> String {
        if project {
            if status == "held" { return "Your project is waiting for a person to review it." }
            return editing ? "Project updated." : "Project created."
        }
        switch status {
        case "held": return "Your event is waiting for a person to review it. Only you can see it until then."
        case "pending_moderation": return "Your event is being checked. It appears once the check is done."
        default: return editing ? "Event updated. People who answered get a notice." : "Event created."
        }
    }

    public static func blocked(_ reason: String?, project: Bool) -> String {
        "This \(project ? "project" : "event") wasn’t published: \(reason ?? "it breaks the community guidelines.")"
    }

    static let errors: [(String, String)] = [
        ("address_required", "Add the address where you’ll meet. Events are about meeting in person."),
        ("online_link_required", "Add the link people use to join online (starting with https://)."),
        ("invalid_event_place", "Choose either an address or an online link."),
        ("invalid_event_time", "Check the times: the event has to end after it starts, and it can’t be over already."),
        ("invalid_external_link", "Links have to start with https://."),
        ("invalid_link", "Links have to start with https://."),
        ("title_required", "Give it a title."),
        ("invites_required", "Choose at least one person to invite."),
        ("invite_not_connected", "You can only invite people you’re connected with."),
        ("audience_change_not_allowed", "Who can see it can’t be changed after it was created. Delete it and create it again."),
        ("event_rate_limited", "You’ve created a lot of events recently. Try again later. Your draft is still here."),
        ("project_rate_limited", "You’ve created a lot of projects recently. Try again later. Your draft is still here."),
        ("item_edit_rate_limited", "You’ve made a lot of changes recently. Try again in a few minutes."),
        ("rsvp_rate_limited", "That was a lot of answers at once. Try again in a moment."),
        ("public_posting_paused", "Public posting is paused for your account. Choose People you’ve met or Close friends, or try later. Your draft is still here."),
        ("account_suspended", "Your account is suspended, so you can’t create anything right now."),
        ("account_required", "Create an account to create events and projects or to answer invitations."),
        ("event_over", "This event is already over."),
        ("item_not_editable", "This can’t be changed while it’s being checked. Try again in a moment."),
        ("too_many_media", "Events have one cover photo or video."),
        ("host_only", "Only the host sees who is coming."),
        ("answers_required", "Answer the required questions."),
        ("answer_too_long", "Answers can be at most 1,000 characters."),
        ("signup_declined", "The host declined your sign-up for this event."),
        ("address_choice_public_only", "Only public events can hide the address."),
        ("question_required", "Each question needs some text."),
        ("invalid_signup", "Each question needs some text."),
        ("too_many_questions", "An event can have at most 10 questions."),
        ("no_signup", "This sign-up is no longer there."),
        ("transport_failed", "The server can’t be reached. Check your connection."),
    ]

    /// The sentence for an error (web `itemError`).
    public static func error(_ error: Error, fallback: String = CoreErrors.fallback) -> String {
        message(String(describing: error), fallback: fallback)
    }

    public static func message(_ raw: String, fallback: String = CoreErrors.fallback) -> String {
        errors.first { raw.contains($0.0) }?.1 ?? fallback
    }
}

/// An error code raised before calling the core (the same codes the core uses).
public struct ItemValidationError: Error, Equatable, Sendable, CustomStringConvertible {
    public var code: String
    public init(_ code: String) { self.code = code }
    public var description: String { code }
}

// MARK: Dates and links

public enum ItemDates {
    static func parse(_ value: String) -> Date? {
        SharedFormatters.parseISO(value)
    }

    public static func date(_ value: String?) -> Date? { value.flatMap(parse) }

    /// RFC 3339 with the zone's offset at that moment ("2026-12-05T14:00:00+01:00").
    public static func rfc3339(_ date: Date, timeZone: TimeZone = .current) -> String {
        SharedFormatters.string(date, .format("yyyy-MM-dd'T'HH:mm:ssxxx"), locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone)
    }

    /// "Sat 5 Dec" (web `eventDateLabel`, en-GB).
    public static func dateLabel(_ value: String, timeZone: TimeZone = .current) -> String {
        guard let d = parse(value) else { return "" }
        return SharedFormatters.string(d, .format("EEE d MMM"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
    }

    static func clock(_ d: Date, _ timeZone: TimeZone) -> String {
        SharedFormatters.string(d, .format("HH:mm"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
    }

    /// "14:00–17:00", or across days "22:00 – Sun 6 Dec 02:00" (web `eventTimeLabel`).
    public static func timeLabel(_ start: String, _ end: String, timeZone: TimeZone = .current) -> String {
        guard let s = parse(start), let e = parse(end) else { return "" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(s, inSameDayAs: e) { return "\(clock(s, timeZone))–\(clock(e, timeZone))" }
        return "\(clock(s, timeZone)) – \(dateLabel(end, timeZone: timeZone)) \(clock(e, timeZone))"
    }

    /// "Times are in Europe/Berlin." with underscores as spaces.
    public static func zoneHint(_ zone: String) -> String {
        "Times are in \(zone.replacingOccurrences(of: "_", with: " "))."
    }

    public static func isOver(_ end: String?, now: Date = Date()) -> Bool {
        date(end).map { $0 < now } ?? false
    }
}

public enum ItemLinks {
    /// The host name shown next to an external link ("lu.ma"); never fetched.
    public static func host(_ url: String) -> String? {
        guard let host = URLComponents(string: url.trimmingCharacters(in: .whitespaces))?.host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// `https://` with at least three more characters, no spaces, at most 2000 characters.
    public static func validHttps(_ url: String) -> Bool {
        let u = url.trimmingCharacters(in: .whitespaces)
        return u.hasPrefix("https://") && u.count >= "https://".count + 3 && url.count <= 2000
            && !u.contains(where: { $0.isWhitespace })
    }
}

// MARK: Validation before saving (the web composer's checks; the core checks again)

public enum ItemValidation {
    public static func check(_ body: EventBody, audience: ItemAudience, invitees: [String], now: Date = Date()) throws {
        if body.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ItemValidationError("title_required") }
        guard let start = ItemDates.date(body.startsAt), let end = ItemDates.date(body.endsAt), end > start, end > now else {
            throw ItemValidationError("invalid_event_time")
        }
        if body.place == nil && body.online == nil { throw ItemValidationError("address_required") }
        if let place = body.place, place.address.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 {
            throw ItemValidationError("address_required")
        }
        if let online = body.online, !ItemLinks.validHttps(online.url) { throw ItemValidationError("online_link_required") }
        if let external = body.external, !ItemLinks.validHttps(external.url) { throw ItemValidationError("invalid_external_link") }
        if audience == .invited && invitees.isEmpty { throw ItemValidationError("invites_required") }
        let questions = body.signup?.questions ?? []
        if questions.count > ItemCopy.maxQuestions { throw ItemValidationError("too_many_questions") }
        if questions.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.text.count > ItemCopy.maxQuestion }) {
            throw ItemValidationError("question_required")
        }
    }

    /// Required questions answered, nothing too long (web `checkAnswers`; the core checks again).
    public static func checkAnswers(_ questions: [SignupQuestion], _ answers: [String: String]) -> String? {
        for q in questions {
            let a = (answers[q.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if q.required && a.isEmpty { return "answers_required" }
            if a.count > ItemCopy.maxAnswer { return "answer_too_long" }
        }
        return nil
    }

    /// A fresh question id (web `questionId`).
    public static func questionId(_ existing: [SignupQuestion]) -> String {
        var n = existing.count + 1
        while existing.contains(where: { $0.id == "q\(n)" }) { n += 1 }
        return "q\(n)"
    }

    public static func check(_ body: ProjectBody) throws {
        if body.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ItemValidationError("title_required") }
        if (body.links ?? []).contains(where: { !ItemLinks.validHttps($0.url) }) { throw ItemValidationError("invalid_link") }
    }
}

// MARK: Notices

public enum ItemNoticeKind: String, Codable, Sendable { case invited, changed, cancelled, signup, accepted, declined }

public struct ItemNotice: Equatable, Identifiable, Sendable {
    public var id: String
    public var postId: String
    public var kind: ItemNoticeKind
    public var title: String?
    public var seen: Bool
    public init(id: String, postId: String, kind: ItemNoticeKind, title: String? = nil, seen: Bool = false) {
        self.id = id; self.postId = postId; self.kind = kind; self.title = title; self.seen = seen
    }
}

public struct ItemAttendee: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var status: RsvpStatus
    /// A sign-up the host approves (nil: no approval needed).
    public var approval: SignupApproval?
    /// The sign-up form's answers by question id, opened on the host's device.
    public var answers: [String: String]
    public var answersUnreadable: Bool
    public init(id: String, name: String, status: RsvpStatus, approval: SignupApproval? = nil,
                answers: [String: String] = [:], answersUnreadable: Bool = false) {
        self.id = id; self.name = name; self.status = status
        self.approval = approval; self.answers = answers; self.answersUnreadable = answersUnreadable
    }
}

// MARK: Core views → items

public enum ItemViews {
    public static func audience(_ view: JSONValue) -> ItemAudience {
        if view["visibility"].string == "public" { return .everyone }
        switch view["audience_kind"].string {
        case "close": return .close
        case "invited": return .invited
        default: return .met
        }
    }

    static func status(_ view: JSONValue) -> String? {
        guard let s = view["status"].text, s != "published", s != "development_fixture" else { return nil }
        return s
    }

    static func decode<T: Decodable>(_ json: JSONValue, as: T.Type) -> T? {
        guard let data = try? JSONEncoder().encode(json) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func ai(_ view: JSONValue) -> Bool? {
        (view["labels"].array ?? []).contains { $0["ai"].bool == true } ? true : nil
    }

    static func rsvp(_ view: JSONValue, person: (String, String) -> ItemPerson) -> EventRsvp {
        let r = view["rsvp"]
        return EventRsvp(going: r["going"].int ?? 0, interested: r["interested"].int ?? 0,
                         mine: r["mine"].string.flatMap(RsvpStatus.init(rawValue:)),
                         connectionsGoing: (r["connections_going"].array ?? []).compactMap { p in
                             p["id"].text.map { person($0, p["username"].string ?? "") }
                         },
                         approval: r["approval"].string.flatMap(SignupApproval.init(rawValue:)),
                         pending: r["pending"].int)
    }

    /// The host's list (`event_attendees`) → entries with approval and opened answers.
    public static func attendee(_ a: JSONValue, person: (String, String) -> ItemPerson) -> ItemAttendee? {
        guard let account = a["id"].text, let status = a["status"].string.flatMap(RsvpStatus.init(rawValue:)) else { return nil }
        let p = person(account, a["username"].string ?? "")
        var answers: [String: String] = [:]
        for (key, value) in a["answers"].object ?? [:] { if let text = value.string { answers[key] = text } }
        return ItemAttendee(id: p.id, name: p.name, status: status,
                            approval: a["approval"].string.flatMap(SignupApproval.init(rawValue:)),
                            answers: answers, answersUnreadable: a["answers_unreadable"].bool == true)
    }

    /// One event view (`events`, `event_get`, `author_items`) → the card/detail item (web `toEventItem`).
    /// `person` maps an account id and username to the app's person id and shown name.
    public static func event(_ view: JSONValue, ownId: String?, hostPerson: String?,
                             timeZone: TimeZone = .current, publicAPI: URL? = nil,
                             person: (String, String) -> ItemPerson) -> EventItem? {
        guard view["body_access"].string == "available", let id = view["id"].text,
              let body = decode(view["item"], as: EventBody.self) else { return nil }
        let source = decode(view["listing_source"], as: ListingSource.self)
        let own = view["author_id"].text.map { $0 == ownId } ?? false
        let cover = (view["media"].array ?? []).first.map { ($0["mime"].string ?? "").hasPrefix("video/") ? "video" : "image" }
        var item = EventItem(host: own || source != nil ? nil : view["author"].string,
                             hostId: source == nil ? hostPerson : nil, id: id, title: body.title,
                             venue: body.place?.label ?? "", spaceId: "",
                             date: ItemDates.dateLabel(body.startsAt, timeZone: timeZone),
                             time: ItemDates.timeLabel(body.startsAt, body.endsAt, timeZone: timeZone),
                             image: "", description: body.text, category: "", attendees: [],
                             going: view["rsvp"]["mine"].string == "going", address: body.place?.address ?? "", x: 0, y: 0,
                             latitude: body.place?.latE6.map { Double($0) / 1e6 }, longitude: body.place?.lonE6.map { Double($0) / 1e6 })
        // A place only attendees see: everyone else gets the area circle instead of the address.
        if body.place?.visibility == .attendees && (body.place?.address ?? "").isEmpty {
            let area = body.place?.area ?? decode(view["area"], as: EventArea.self)
            item.addressHidden = true
            item.address = ""
            item.venue = ""
            item.latitude = area.map { Double($0.latE6) / 1e6 }
            item.longitude = area.map { Double($0.lonE6) / 1e6 }
            item.area = area.map { EventAreaCircle(latitude: Double($0.latE6) / 1e6, longitude: Double($0.lonE6) / 1e6, radiusM: Double($0.radiusM)) }
        }
        if let approval = view["rsvp"]["approval"].string, approval == "pending" || approval == "declined" { item.going = false }
        if item.latitude == nil || item.longitude == nil { item.latitude = nil; item.longitude = nil }
        if let publicAPI, view["visibility"].string == "public",
           let variant = view["card_cover"].string.flatMap(PostMediaPart.init(rawValue:)), variant != .feed {
            item.image = PublicPreviewAPI.mediaURL(api: publicAPI, post: id, index: 0, part: variant).absoluteString
        }
        item.startsAt = body.startsAt
        item.endsAt = body.endsAt
        item.externalUrl = body.external?.url
        item.listingSource = source
        item.body = body
        item.audience = audience(view)
        item.invitees = view["invitees"].array?.compactMap(\.text)
        item.rsvp = source == nil ? rsvp(view, person: person) : nil
        item.own = own
        item.revision = view["revision"].int ?? 0
        item.cover = cover
        item.ai = ai(view)
        item.status = status(view)
        item.moderationReason = item.status == nil ? nil : view["moderation"]["reason"].text
        item.interests = body.interests ?? []
        item.live = true
        item.parentEventId = body.parentEventId
        return item
    }

    /// One project view → the card/page item (web `toProject`).
    public static func project(_ view: JSONValue, ownId: String?, memberId: String) -> Project? {
        guard view["body_access"].string == "available", let id = view["id"].text,
              let body = decode(view["item"], as: ProjectBody.self) else { return nil }
        let audience = audience(view)
        var project = Project(id: id, title: body.title, description: body.text, image: "", memberIds: [memberId], spaceId: "",
                              postIds: nil, eventIds: nil, following: nil)
        project.body = body
        project.audience = audience == .invited ? .met : audience
        project.ownerId = memberId
        project.own = view["author_id"].text == ownId
        project.links = body.links ?? []
        project.interests = body.interests ?? []
        project.mediaCount = view["media"].array?.count ?? 0
        project.ai = ai(view)
        project.status = status(view)
        project.moderationReason = project.status == nil ? nil : view["moderation"]["reason"].text
        project.live = true
        return project
    }

    public static func notices(_ result: JSONValue) -> [ItemNotice] {
        (result["notices"].array ?? []).compactMap { n in
            guard let id = n["id"].text, let post = n["post_id"].text,
                  let kind = n["kind"].string.flatMap(ItemNoticeKind.init(rawValue:)) else { return nil }
            return ItemNotice(id: id, postId: post, kind: kind, title: n["title"].text, seen: n["seen"].bool ?? false)
        }
    }

    /// Any Encodable as the core's JSON (nil fields are left out).
    public static func json(_ value: some Encodable) -> JSONValue {
        guard let data = try? JSONEncoder().encode(value), let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { return .null }
        return json
    }
}

/// One media entry of an item when saving: an existing one kept by index, or a new prepared file.
public enum ItemMediaRef: Equatable, Sendable {
    case keep(Int)
    case new(PreparedPostMedia)
}

// MARK: The demo on this device (fixture mode)

public enum ItemFixtures {
    /// "picnic-in-the-park.ics" (web `fileName`).
    public static func fileName(_ title: String) -> String {
        let slug = title.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
        let collapsed = slug.split(separator: "-", omittingEmptySubsequences: true).joined(separator: "-")
        return "\(collapsed.isEmpty ? "event" : String(collapsed.prefix(60))).ics"
    }

    /// The demo's calendar file (web `demoIcs`).
    public static func ics(_ item: EventItem, now: Date = Date()) -> String {
        let utc: (String) -> String = { value in
            let d = ItemDates.date(value) ?? now
            return SharedFormatters.string(d, .format("yyyyMMdd'T'HHmmss'Z'"), locale: Locale(identifier: "en_US_POSIX"),
                                           timeZone: TimeZone(identifier: "UTC") ?? .current)
        }
        let text: (String) -> String = {
            $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
        }
        let start = item.startsAt ?? ItemDates.rfc3339(now)
        let end = item.endsAt ?? start
        return [
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//SocialHub//Events demo//EN", "BEGIN:VEVENT",
            "UID:\(item.id)@socialhub.events", "DTSTAMP:\(utc(ItemDates.rfc3339(now)))", "DTSTART:\(utc(start))", "DTEND:\(utc(end))",
            "SUMMARY:\(text(item.title))", "DESCRIPTION:\(text(item.description))",
            "LOCATION:\(text(item.address.isEmpty ? item.body?.online?.url ?? "" : item.address))",
            "END:VEVENT", "END:VCALENDAR", "",
        ].joined(separator: "\r\n")
    }

    /// Create or edit an event in the demo state (web `fixtureEvents.save`). `cover`: the kind of
    /// a new cover, nil to keep the existing one (`keepCover`) or have none.
    @discardableResult
    public static func saveEvent(_ body: EventBody, audience: ItemAudience, invitees: [String], cover: String?, keepCover: Bool,
                                 id: String?, meId: String, in state: inout DemoState, timeZone: TimeZone = .current,
                                 now: Date = Date()) throws -> String {
        try ItemValidation.check(body, audience: audience, invitees: invitees, now: now)
        let index = id.flatMap { id in state.events.firstIndex { $0.id == id } }
        let existing = index.map { state.events[$0] }
        var item = existing ?? EventItem(host: nil, hostId: meId, id: UUID().uuidString.lowercased(), title: "", venue: "", spaceId: "",
                                         date: "", time: "", image: "", description: "", category: "", attendees: [], going: false,
                                         address: "", x: 0, y: 0, latitude: nil, longitude: nil)
        item.hostId = meId
        item.host = nil
        item.title = body.title.trimmingCharacters(in: .whitespacesAndNewlines)
        item.description = body.text
        item.startsAt = body.startsAt
        item.endsAt = body.endsAt
        item.date = ItemDates.dateLabel(body.startsAt, timeZone: timeZone)
        item.time = ItemDates.timeLabel(body.startsAt, body.endsAt, timeZone: timeZone)
        item.address = body.place?.address ?? ""
        item.venue = body.place?.label ?? ""
        item.externalUrl = body.external?.url
        item.latitude = body.place?.latE6.map { Double($0) / 1e6 }
        item.longitude = body.place?.lonE6.map { Double($0) / 1e6 }
        if item.latitude == nil || item.longitude == nil { item.latitude = nil; item.longitude = nil }
        if !(keepCover && cover == nil) { item.image = "" }
        item.body = body
        item.audience = audience
        item.invitees = invitees
        item.own = true
        item.revision = existing.map { ($0.revision ?? 0) + 1 } ?? 0
        item.rsvp = existing?.rsvp ?? EventRsvp()
        item.cover = cover ?? (keepCover ? existing?.cover : nil)
        item.interests = body.interests ?? []
        if let index { state.events[index] = item } else { state.events.insert(item, at: 0) }
        item.parentEventId = body.parentEventId
        return item.id
    }

    /// The demo's sign-up with the form (web `fixtureEvents.signup`): no host on the other side,
    /// so an approval sign-up stays waiting.
    public static func signup(_ id: String, answers: [String: String], in state: inout DemoState) throws {
        guard let index = state.events.firstIndex(where: { $0.id == id }) else { return }
        if let problem = ItemValidation.checkAnswers(state.events[index].body?.signup?.questions ?? [], answers) {
            throw ItemValidationError(problem)
        }
        rsvp(id, status: .going, in: &state)
        if state.events[index].body?.signup?.approval == true, var r = state.events[index].rsvp {
            r.going -= 1
            r.approval = .pending
            state.events[index].rsvp = r
            state.events[index].going = false
        }
    }

    /// The demo's RSVP: counts follow your answer (web `fixtureEvents.rsvp`).
    public static func rsvp(_ id: String, status: RsvpStatus?, in state: inout DemoState) {
        guard let index = state.events.firstIndex(where: { $0.id == id }) else { return }
        var item = state.events[index]
        var rsvp = item.rsvp ?? EventRsvp(going: item.attendees.count + (item.going ? 1 : 0), interested: 0,
                                          mine: item.going ? .going : nil,
                                          connectionsGoing: item.attendees.map { ItemPerson(id: $0, name: "") })
        if rsvp.approval == .pending {
            rsvp.going += 1
            rsvp.approval = nil
        }
        if rsvp.mine == .going { rsvp.going -= 1 }
        if rsvp.mine == .interested { rsvp.interested -= 1 }
        rsvp.mine = status
        if status == .going { rsvp.going += 1 }
        if status == .interested { rsvp.interested += 1 }
        item.rsvp = rsvp
        item.going = status == .going
        state.events[index] = item
    }

    @discardableResult
    public static func saveProject(_ body: ProjectBody, audience: ItemAudience, mediaCount: Int, id: String?, meId: String,
                                   in state: inout DemoState) throws -> String {
        try ItemValidation.check(body)
        let index = id.flatMap { id in state.projects.firstIndex { $0.id == id } }
        var project = index.map { state.projects[$0] }
            ?? Project(id: UUID().uuidString.lowercased(), title: "", description: "", image: "", memberIds: [meId], spaceId: "",
                       postIds: nil, eventIds: nil, following: nil)
        project.title = body.title.trimmingCharacters(in: .whitespacesAndNewlines)
        project.description = body.text
        project.body = body
        project.audience = audience == .invited ? .met : audience
        project.own = true
        project.ownerId = meId
        project.links = body.links ?? []
        project.interests = body.interests ?? []
        project.mediaCount = mediaCount
        if let index { state.projects[index] = project } else { state.projects.insert(project, at: 0) }
        return project.id
    }
}
