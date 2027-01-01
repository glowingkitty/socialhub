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
    public static var eventAudiences: [AudienceOption] { [
        AudienceOption(audience: .everyone, label: L10n.Events.audienceEveryone, hint: L10n.Events.audiencePublicHint),
        AudienceOption(audience: .met, label: L10n.Events.audienceMet, hint: L10n.Events.audienceMetHint),
        AudienceOption(audience: .close, label: L10n.Events.audienceClose, hint: L10n.Events.audienceCloseHint),
        AudienceOption(audience: .invited, label: L10n.Events.audienceInvited, hint: L10n.Events.audienceInvitedHint),
    ] }
    public static var projectAudiences: [AudienceOption] { eventAudiences.filter { $0.audience != .invited } }

    public static func badge(_ audience: ItemAudience) -> String {
        switch audience {
        case .everyone: L10n.Events.badgePublic
        case .met: L10n.Events.audienceMet
        case .close: L10n.Events.audienceClose
        case .invited: L10n.Events.badgeInvited
        }
    }

    public static var onlineNudgeTitle: String { L10n.Events.onlineNudgeTitle }
    public static var onlineNudge: String { L10n.Events.onlineNudge }
    public static var meetInPerson: String { L10n.Events.meetInPerson }
    public static var externalCheck: String { L10n.Events.externalCheck }
    public static var externalHint: String { L10n.Events.externalHint }
    public static var addressHint: String { L10n.Events.addressRequiredHint }
    public static var onMap: String { L10n.Events.onTheMap }
    public static var nothingFound: String { L10n.Events.nothingFound }
    public static var editAudience: String { L10n.Events.audienceFixed }
    public static var noConnections: String { L10n.Events.connectFirst }
    public static var publicFooter: String { L10n.plain(L10n.Events.publicChecked) }
    public static var privateFooter: String { L10n.Events.privateEncrypted }
    public static var createHeading: String { L10n.Events.composerHeading }
    public static var projectHeading: String { L10n.Events.projectComposerHeading }

    // Address and sign-ups (web gatherings.ts "address and sign-ups").
    /// The area circle's radius (the server's `AREA_RADIUS_M`).
    public static let areaRadiusM = 500.0
    public static var addressChoiceLegend: String { L10n.Events.addressChoiceLegend }
    public static var addressChoices: [(AddressVisibility, String, String)] { [
        (.attendees, L10n.Events.addressAttendees, L10n.Events.addressAttendeesHint),
        (.everyone, L10n.Events.addressEveryone, L10n.Events.addressEveryoneHint),
    ] }
    public static var addressPrivateHint: String { L10n.Events.addressPrivateHint }
    public static var addressHidden: String { L10n.Events.addressHidden }
    public static var addressPending: String { L10n.Events.addressPending }
    public static var addressArea: String { L10n.Events.addressArea }
    public static var signupLegend: String { L10n.Events.signupLegend }
    public static var approvalLabel: String { L10n.Events.approvalLabel }
    public static var approvalHint: String { L10n.Events.approvalHint }
    public static var questionsLabel: String { L10n.Events.questionsLabel }
    public static var questionsHint: String { L10n.Events.questionsHint }
    public static var addQuestion: String { L10n.Events.addQuestion }
    public static var requiredLabel: String { L10n.Events.required }
    public static var questionPlaceholder: String { L10n.Events.questionPlaceholder }
    public static var signupFormHint: String { L10n.Events.signupFormHint }
    public static var hostListHint: String { L10n.Events.hostListHint }
    public static let maxQuestions = 10
    public static let maxQuestion = 200
    public static let maxAnswer = 1000
    public static var ask: String { L10n.Events.rsvpAsk }
    public static var pending: String { L10n.Events.rsvpPending }
    public static var declined: String { L10n.Events.rsvpDeclined }
    public static var askedHost: String { L10n.Events.askedHost }
    public static func signupTitle(_ title: String) -> String { L10n.Events.signupFor(title: title) }
    public static func approvalText(_ a: SignupApproval) -> String {
        switch a {
        case .pending: L10n.Events.approvalPending
        case .accepted: L10n.Events.approvalAccepted
        case .declined: L10n.Events.approvalDeclined
        }
    }
    public static func seeWhoIsComing(pending: Int) -> String {
        pending > 0 ? L10n.Events.seeComingWaiting(count: pending) : L10n.Events.seeComing
    }
    public static func decided(_ name: String, accepted: Bool) -> String {
        accepted ? L10n.Events.decisionAccepted(name: name) : L10n.Events.decisionDeclined(name: name)
    }
    /// What a reader who can't see the address is told.
    public static func hiddenAddress(_ rsvp: EventRsvp?) -> String {
        rsvp?.approval == .pending ? addressPending : addressHidden
    }

    public static var join: String { L10n.Events.rsvpJoin }
    public static var leave: String { L10n.Events.rsvpLeave }
    public static var interested: String { L10n.Events.rsvpInterested }
    public static var notGoing: String { L10n.Events.rsvpNotGoing }
    public static var over: String { L10n.Events.eventOver }
    public static var externalNote: String { L10n.Events.externalNote }
    public static var joinOnline: String { L10n.Events.joinOnline }
    public static var onlineEvent: String { L10n.Events.onlineEvent }
    public static var nobodyAnswered: String { L10n.Events.nobodyAnswered }
    public static var hostOnly: String { L10n.Events.hostOnlyList }
    public static var noConnectionsGoing: String { L10n.Events.noConnectionsGoing }
    public static var deleteQuestion: String { L10n.Events.deleteConfirmBody }
    public static var deleteProjectQuestion: String { L10n.Events.deleteProjectBody }

    /// What the toast says after answering (web `RSVP_NOTICE`); nil: left.
    public static func rsvpNotice(_ status: RsvpStatus?) -> String {
        switch status {
        case .going: L10n.Events.rsvpNoticeGoing
        case .interested: L10n.Events.rsvpNoticeInterested
        case .notGoing: L10n.Events.rsvpNoticeNotGoing
        case nil: L10n.Events.rsvpNoticeLeave
        }
    }

    /// "Tickets / details on lu.ma".
    public static func externalLabel(_ host: String?) -> String {
        host.map { L10n.Events.externalLinkOn(host: $0) } ?? L10n.Events.externalLink
    }

    /// "3 going": the plain count, the same for everyone (interested people stay private).
    public static func summary(_ rsvp: EventRsvp?) -> String? {
        rsvp.map { L10n.Events.rsvpSummary(going: "\($0.going)") }
    }

    public static func notice(_ kind: ItemNoticeKind, title: String, count: Int? = nil) -> String {
        switch kind {
        case .invited: L10n.Events.noticeInvited(title: title)
        case .changed: L10n.Events.noticeChanged(title: title)
        case .cancelled: L10n.Events.noticeCancelled(title: title)
        case .signup: L10n.Events.noticeSignup(title: title)
        case .accepted: L10n.Events.noticeAccepted(title: title)
        case .declined: L10n.Events.noticeDeclined(title: title)
        case .rush: L10n.Events.noticeRush(count: count ?? 1, title: title)
        }
    }

    /// The composer's status line while saving (web EventComposer `progressText`).
    public static func progress(_ stage: PostingStage?, project: Bool = false) -> String {
        switch stage {
        case nil, .preparing?, .done?: ""
        case .uploading(let done, let total, let file, let files)?:
            project ? L10n.Events.progressUploading
                : Self.uploading(done: done, total: total, file: file, files: files)
        case .checking?: L10n.Events.progressChecking
        case .sending?: project ? L10n.Events.progressSavingProject : L10n.Events.progressSavingEvent
        }
    }

    /// The toast after saving (web EventComposer / ProjectComposer).
    public static func saved(status: String, editing: Bool, project: Bool) -> String {
        if project {
            if status == "held" { return L10n.Events.projectHeld }
            return editing ? L10n.Events.projectUpdated : L10n.Events.projectCreated
        }
        switch status {
        case "held": return L10n.Events.eventHeld
        case "pending_moderation": return L10n.Events.eventPending
        default: return editing ? L10n.Events.eventUpdated : L10n.Events.eventCreated
        }
    }

    /// "Uploading file 2 of 3… 40%" / "Uploading the cover… 40%".
    static func uploading(done: Int, total: Int, file: Int, files: Int) -> String {
        let percent = "\(total > 0 ? Int((Double(done) / Double(total) * 100).rounded()) : 0)" // i18n-ignore: number
        return files > 1 ? L10n.Events.progressUploadingFile(file: "\(file)", files: "\(files)", percent: percent)
            : L10n.Events.progressUploadingCover(percent: percent)
    }

    public static func blocked(_ reason: String?, project: Bool) -> String {
        guard let reason else { return project ? L10n.Events.projectBlocked : L10n.Events.eventBlocked }
        return project ? L10n.Events.projectBlockedReason(reason: reason) : L10n.Events.eventBlockedReason(reason: reason)
    }

    static var errors: [(String, String)] { [
        ("address_required", L10n.Events.errorAddressRequired),
        ("space_required", L10n.Events.errorSpaceRequired),
        ("online_link_required", L10n.Events.errorOnlineLinkRequired),
        ("invalid_event_place", L10n.Events.errorInvalidPlace),
        ("invalid_event_time", L10n.Events.errorInvalidTime),
        ("invalid_external_link", L10n.Events.errorInvalidLink),
        ("invalid_link", L10n.Events.errorInvalidLink),
        ("title_required", L10n.Events.errorTitleRequired),
        ("invites_required", L10n.Events.errorInvitesRequired),
        ("invite_not_connected", L10n.Events.errorInviteNotConnected),
        ("audience_change_not_allowed", L10n.Events.errorAudienceChange),
        ("event_rate_limited", L10n.Events.errorEventRateLimited),
        ("project_rate_limited", L10n.Events.errorProjectRateLimited),
        ("item_edit_rate_limited", L10n.Events.errorEditRateLimited),
        ("rsvp_rate_limited", L10n.Events.errorRsvpRateLimited),
        ("public_posting_paused", L10n.Events.errorPublicPaused),
        ("account_suspended", L10n.Events.errorSuspended),
        ("account_required", L10n.Events.errorAccountRequired),
        ("event_over", L10n.Events.errorEventOver),
        ("item_not_editable", L10n.Events.errorNotEditable),
        ("too_many_media", L10n.Events.errorTooManyMedia),
        ("host_only", L10n.Events.errorHostOnly),
        ("answers_required", L10n.Events.errorAnswersRequired),
        ("answer_too_long", L10n.Events.errorAnswerTooLong),
        ("event_plus_only", L10n.Events.errorPlusOnly),
        ("signup_declined", L10n.Events.errorSignupDeclined),
        ("address_choice_public_only", L10n.Events.errorAddressChoicePublic),
        ("question_required", L10n.Events.errorQuestionRequired),
        ("invalid_signup", L10n.Events.errorQuestionRequired),
        ("too_many_questions", L10n.Events.errorTooManyQuestions),
        ("no_signup", L10n.Events.errorNoSignup),
        ("transport_failed", L10n.Events.errorTransport),
    ] }

    /// The sentence for an error (web `itemError`).
    public static func error(_ error: Error, fallback: String = CoreErrors.fallback) -> String {
        // Paid plans: publishing needs a subscription, the planning horizon, the storage cap (CoreErrors).
        if UpgradeReason.from(error, fallback: .general) != nil || String(describing: error).contains("quota_storage") {
            return CoreErrors.message(error, fallback: fallback)
        }
        return message(String(describing: error), fallback: fallback)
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

    /// "Sat 5 Dec" (web `eventDateLabel`: en-GB in English, the language's own order otherwise).
    public static func dateLabel(_ value: String, timeZone: TimeZone = .current) -> String {
        guard let d = parse(value) else { return "" }
        guard L10n.language == "en" else { return L10nFormat.date(d, template: "EEEdMMM", timeZone: timeZone) }
        return SharedFormatters.string(d, .format("EEE d MMM"), locale: Locale(identifier: "en_GB"), timeZone: timeZone) // i18n-ignore: date pattern
    }

    static func clock(_ d: Date, _ timeZone: TimeZone) -> String {
        guard L10n.language == "en" else { return L10nFormat.date(d, template: "HHmm", timeZone: timeZone) }
        return SharedFormatters.string(d, .format("HH:mm"), locale: Locale(identifier: "en_GB"), timeZone: timeZone) // i18n-ignore: date pattern
    }

    /// "14:00–17:00", or across days "22:00 – Sun 6 Dec 02:00" (web `eventTimeLabel`).
    public static func timeLabel(_ start: String, _ end: String, timeZone: TimeZone = .current) -> String {
        guard let s = parse(start), let e = parse(end) else { return "" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // i18n-ignore: range punctuation (web eventTimeLabel builds the same)
        if calendar.isDate(s, inSameDayAs: e) { return "\(clock(s, timeZone))–\(clock(e, timeZone))" }
        return "\(clock(s, timeZone)) – \(dateLabel(end, timeZone: timeZone)) \(clock(e, timeZone))" // i18n-ignore
    }

    /// "Times are in Europe/Berlin." with underscores as spaces.
    public static func zoneHint(_ zone: String) -> String {
        L10n.Events.timesAreIn(zone: zone.replacingOccurrences(of: "_", with: " "))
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
        // An in-person event happens at an existing space (the server checks it exists).
        if let place = body.place, (place.spaceId ?? "").isEmpty { throw ItemValidationError("space_required") }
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
        while existing.contains(where: { $0.id == "q\(n)" }) { n += 1 } // i18n-ignore: id
        return "q\(n)" // i18n-ignore: id
    }

    public static func check(_ body: ProjectBody) throws {
        if body.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ItemValidationError("title_required") }
        if (body.links ?? []).contains(where: { !ItemLinks.validHttps($0.url) }) { throw ItemValidationError("invalid_link") }
    }
}

// MARK: Notices

public enum ItemNoticeKind: String, Codable, Sendable { case invited, changed, cancelled, signup, accepted, declined, rush }

public struct ItemNotice: Equatable, Identifiable, Sendable {
    public var id: String
    public var postId: String
    public var kind: ItemNoticeKind
    public var title: String?
    public var seen: Bool
    /// `rush`: how many people wait for the host.
    public var count: Int?
    public init(id: String, postId: String, kind: ItemNoticeKind, title: String? = nil, seen: Bool = false, count: Int? = nil) {
        self.id = id; self.postId = postId; self.kind = kind; self.title = title; self.seen = seen; self.count = count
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
    /// Joined without an account.
    public var guest: Bool
    /// When they answered.
    public var at: Date?
    public init(id: String, name: String, status: RsvpStatus, approval: SignupApproval? = nil,
                answers: [String: String] = [:], answersUnreadable: Bool = false, guest: Bool = false, at: Date? = nil) {
        self.guest = guest; self.at = at
        self.id = id; self.name = name; self.status = status
        self.approval = approval; self.answers = answers; self.answersUnreadable = answersUnreadable
    }
}

/// The host's setting and the state of the rush guard (`event_joining`).
public struct EventJoining: Equatable, Sendable {
    public var who: WhoCanJoin
    public var waiting: Int
    public init(who: WhoCanJoin, waiting: Int = 0) { self.who = who; self.waiting = waiting }
    init(_ view: JSONValue) {
        self.init(who: view["who"].string.flatMap(WhoCanJoin.init(rawValue:)) ?? .everyone, waiting: view["waiting"].int ?? 0)
    }
}

/// What the host's list of people who want to join shows (web HostRequests.tsx).
public enum HostRequestsList {
    /// Shown before "Show all".
    public static let first = 3
    /// Those still waiting, latest first.
    public static func waiting(_ people: [ItemAttendee]) -> [ItemAttendee] {
        people.filter { $0.approval == .pending }.sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
    }
    public static func title(_ people: [ItemAttendee]) -> String {
        if people.isEmpty { return L10n.Events.requestsNone }
        return people.allSatisfy(\.guest) ? L10n.Events.requestsGuests(count: people.count) : L10n.Events.requestsPeople(count: people.count)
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
                            answers: answers, answersUnreadable: a["answers_unreadable"].bool == true,
                            guest: a["guest"].bool == true, at: ItemDates.date(a["updated_at"].string))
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
                             venue: body.place?.label ?? "", spaceId: view["space_id"].text ?? "",
                             date: ItemDates.dateLabel(body.startsAt, timeZone: timeZone),
                             time: ItemDates.timeLabel(body.startsAt, body.endsAt, timeZone: timeZone),
                             image: "", description: body.text, category: "", attendees: [],
                             going: view["rsvp"]["mine"].string == "going" || view["joined"].bool == true, address: body.place?.address ?? "", x: 0, y: 0,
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
        item.interested = !item.going && (view["interested"].bool == true || view["rsvp"]["mine"].string == "interested")
        if item.latitude == nil || item.longitude == nil { item.latitude = nil; item.longitude = nil }
        if let publicAPI, view["visibility"].string == "public",
           let variant = view["card_cover"].string.flatMap(PostMediaPart.init(rawValue:)), variant != .feed {
            item.image = PublicPreviewAPI.mediaURL(api: publicAPI, post: id, index: 0, part: variant).absoluteString
        }
        item.startsAt = body.startsAt
        item.photos = decode(view["space_photos"], as: [SpacePhoto].self)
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
        item.whoCanJoin = view["who_can_join"].string.flatMap(WhoCanJoin.init(rawValue:))
        item.moderationReason = item.status == nil ? nil : view["moderation"]["reason"].text
        item.interests = body.interests ?? []
        item.live = true
        item.parentEventId = body.parentEventId
        ConferenceViews.apply(view, body: body, to: &item)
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
            return ItemNotice(id: id, postId: post, kind: kind, title: n["title"].text, seen: n["seen"].bool ?? false, count: n["count"].int)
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
        // i18n-ignore: iCalendar file format
        return [
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//SocialHub//Events demo//EN", "BEGIN:VEVENT",
            // i18n-ignore: iCalendar fields
            "UID:\(item.id)@socialhub.events", "DTSTAMP:\(utc(ItemDates.rfc3339(now)))", "DTSTART:\(utc(start))", "DTEND:\(utc(end))",
            "SUMMARY:\(text(item.title))", "DESCRIPTION:\(text(item.description))", // i18n-ignore: iCalendar fields
            // i18n-ignore: iCalendar field
            "LOCATION:\(text(item.address.isEmpty ? item.body?.online?.url ?? "" : item.address))",
            "END:VEVENT", "END:VCALENDAR", "",
        ].joined(separator: "\r\n")
    }

    #if DEBUG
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
        item.ticketRequired = body.ticketRequired
        if let index { state.events[index] = item } else { state.events.insert(item, at: 0) }
        item.parentEventId = body.parentEventId
        return item.id
    }
    #endif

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
        item.interested = status == .interested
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
