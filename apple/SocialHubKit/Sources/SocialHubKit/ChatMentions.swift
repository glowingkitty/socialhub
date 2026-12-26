// Space and event mentions in chats (docs/specs/chat-mentions.md).
// Web counterpart: frontend/src/lib/chat-mentions.ts; core: crates/socialhub-client-core/src/mentions.rs.
//
// Typing "@" in a chat's composer opens a picker of spaces and events searched only on this device.
// The chosen item becomes "@Name" in the text plus a snapshot (id, name, date or area) that travels
// inside the encrypted message.
import Foundation

public struct ChatMention: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case space, event, project }

    public var accessibilityOpenLabel: String {
        switch kind {
        case .space: L10n.Chats.a11yOpenSpace(name: name)
        case .event: L10n.Chats.a11yOpenEvent(name: name)
        case .project: L10n.Chats.a11yOpenProject(name: name)
        }
    }
    public var kind: Kind
    public var id: String
    public var name: String
    /// Events: ISO 8601 start.
    public var startsAt: String?
    /// Spaces: city or district; events: the venue.
    public var area: String?

    public init(kind: Kind, id: String, name: String, startsAt: String? = nil, area: String? = nil) {
        self.kind = kind; self.id = id; self.name = name; self.startsAt = startsAt; self.area = area
    }

    /// From the core's projection (`mentions` items, snake_case).
    public init?(wire: JSONValue) {
        guard let kind = wire["kind"].text.flatMap(Kind.init(rawValue:)),
              let id = wire["id"].text, !id.isEmpty,
              let name = wire["name"].text, !name.isEmpty else { return nil }
        self.init(kind: kind, id: id, name: name, startsAt: wire["starts_at"].text, area: wire["area"].text)
    }

    public var wire: JSONValue {
        var value: [String: JSONValue] = ["kind": .string(kind.rawValue), "id": .string(id), "name": .string(name)]
        if let startsAt { value["starts_at"] = .string(startsAt) }
        if let area { value["area"] = .string(area) }
        return .object(value)
    }

    /// Stable key for lists (a space and an event may share an id).
    public var key: String { "\(kind.rawValue):\(id)" }
}

public struct ChatMentionCandidate: Hashable, Identifiable, Sendable {
    public var mention: ChatMention
    /// Saved, going or interested, or been there.
    public var mine: Bool
    /// Events that have ended.
    public var past: Bool
    /// "Saved", L10n.Chats.mentionBeenThere, "Going", "Interested" or "Ended".
    public var badge: String?
    /// Under the name: date and venue (events) or category and area (spaces).
    public var detail: String
    public var id: String { mention.key }
}

public enum ChatMentions {
    /// At most this many mentions per message (the core drops the rest).
    public static let maxMentions = 10
    /// Results per section once something is typed (3 before).
    public static let pickerLimit = 6

    /// The "@query" being typed at the end of the text: the text before "@" and the query.
    /// "@" starts a word; the query has no line break and at most 40 characters; typing on after a
    /// picked "@Name " is ordinary text again.
    public static func query(in text: String, picked: [String] = []) -> (prefix: String, query: String)? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at > text.startIndex {
            let before = text[text.index(before: at)]
            guard before.isWhitespace || "(“\"'".contains(before) else { return nil }
        }
        let query = String(text[text.index(after: at)...])
        guard query.count <= 40, !query.contains("\n"), !query.contains("@"),
              !(query.first?.isWhitespace ?? false), !query.hasSuffix("  ") else { return nil }
        if picked.contains(where: { query.count > $0.count && query.hasPrefix($0) }) { return nil }
        return (String(text[..<at]), query)
    }

    /// The text with the "@query" at its end replaced by "@Name ".
    public static func insert(_ name: String, prefix: String) -> String { prefix + "@" + name + " " }

    /// The chosen mentions still named in the text, without duplicates.
    public static func inText(_ text: String, _ chosen: [ChatMention]) -> [ChatMention] {
        var kept: [ChatMention] = []
        for mention in chosen where text.contains("@" + mention.name) && !kept.contains(where: { $0.key == mention.key }) {
            kept.append(mention)
            if kept.count == maxMentions { break }
        }
        return kept
    }

    /// 0 name starts with it, 1 a word does, 2 the name contains it, 3 another field does.
    static func matchRank(_ query: String, name: String, others: [String?]) -> Int? {
        let needle = SearchText.fold(query.trimmingCharacters(in: .whitespaces))
        if needle.isEmpty { return 0 }
        let folded = SearchText.fold(name)
        if folded.hasPrefix(needle) { return 0 }
        let separators = CharacterSet(charactersIn: " -–·,/&")
        if folded.components(separatedBy: separators).contains(where: { $0.hasPrefix(needle) }) { return 1 }
        if folded.contains(needle) { return 2 }
        return others.contains(where: { ($0.map(SearchText.fold) ?? "").contains(needle) }) ? 3 : nil
    }

    public static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        if let date = SharedFormatters.parseISO(value) { return date }
        if value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            return SharedFormatters.parseISO(value + "T00:00:00Z")
        }
        return nil
    }

    /// "Fri 11 Dec, 18:00", or "Fri 11 Dec" for a date (web `mentionDate`, en-GB).
    public static func dateLabel(_ startsAt: String?, fallback: String = "", timeZone: TimeZone = .current) -> String {
        guard let startsAt, let at = date(startsAt) else { return fallback }
        let locale = L10n.locale.language.languageCode?.identifier == "en" ? Locale(identifier: "en_GB") : L10n.locale
        let zone = startsAt.count == 10 ? TimeZone(identifier: "UTC") ?? timeZone : timeZone
        let day = SharedFormatters.string(at, .template("EEE d MMM"), locale: locale, timeZone: zone) // i18n-ignore: ICU date skeleton
        if startsAt.count == 10 { return day }
        return "\(day), \(SharedFormatters.string(at, .template("HHmm"), locale: locale, timeZone: zone))"
    }

    /// What a mention card shows under the name: the date and venue (events) or the area (spaces).
    public static func detail(_ mention: ChatMention) -> String {
        if mention.kind == .space { return mention.area ?? L10n.Places.gatheringSpace }
        let parts = [dateLabel(mention.startsAt), mention.area ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? (mention.kind == .project ? L10n.Shell.kindProject : L10n.Shell.kindEvent) : parts.joined(separator: " · ")
    }

    static func spaceArea(_ space: SpaceItem) -> String? {
        let parts = space.address.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let area = parts.count >= 2 ? parts.suffix(2).joined(separator: ", ") : (space.city ?? parts.first)
        return area?.isEmpty == false ? area : nil
    }

    /// Sample events carry only labels ("Fri, Oct 23", "18:00–21:00"): their start this year.
    static func labelStart(_ event: EventItem, now: Date) -> String? {
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        let time = event.time.range(of: #"^\d{1,2}:\d{2}"#, options: .regularExpression).map { String(event.time[$0]) } ?? "00:00"
        // i18n-ignore: parses the original fixture format
        guard let at = SharedFormatters.date("\(event.date) \(year) \(time)", .format("EEE, MMM d yyyy HH:mm"),
                                             locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return SharedFormatters.isoSeconds(at)
    }

    /// The snapshot sent for a space.
    public static func mention(_ space: SpaceItem) -> ChatMention {
        ChatMention(kind: .space, id: space.id, name: space.title.trimmingCharacters(in: .whitespaces), area: spaceArea(space))
    }

    /// The snapshot sent for an event.
    public static func mention(_ event: EventItem, now: Date = Date()) -> ChatMention {
        let area = event.venue.isEmpty ? event.address.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces) } : event.venue
        return ChatMention(kind: .event, id: event.id, name: event.title.trimmingCharacters(in: .whitespaces),
                           startsAt: event.startsAt ?? labelStart(event, now: now), area: area?.isEmpty == false ? area : nil)
    }

    public static func namesProject(_ title: String, in text: String) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        let compact = name.filter { !$0.isWhitespace }
        let forms = [name, compact].map { NSRegularExpression.escapedPattern(for: $0) }
        let pattern = #"(?:^|[^\p{L}\p{N}_.])@(?:"# + forms.joined(separator: "|") + #")(?![\p{L}\p{N}_])"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public static func mention(_ project: Project) -> ChatMention {
        ChatMention(kind: .project, id: project.id, name: project.title.trimmingCharacters(in: .whitespaces),
                    startsAt: project.body?.startsAt, area: project.body?.location)
    }

    private struct Ranked {
        var candidate: ChatMentionCandidate
        var tier: Int, match: Int, distance: Double, when: Double, name: String
        static func before(_ a: Ranked, _ b: Ranked) -> Bool {
            if a.tier != b.tier { return a.tier < b.tier }
            if a.match != b.match { return a.match < b.match }
            if a.distance != b.distance { return a.distance < b.distance }
            if a.when != b.when { return a.when < b.when }
            return a.name.localizedCompare(b.name) == .orderedAscending
        }
    }

    /// The picker's results per section: yours first (saved, going or interested, been there),
    /// then by how well the name matches, by distance from `here`, events by date; past events last.
    public static func candidates(_ query: String, spaces: [SpaceItem], events: [EventItem], projects: [Project] = [], meId: String,
                                  here: GeoPoint? = nil, now: Date = Date(), limit: Int? = nil)
        -> (spaces: [ChatMentionCandidate], events: [ChatMentionCandidate]) {
        let limit = limit ?? (query.trimmingCharacters(in: .whitespaces).isEmpty ? 3 : pickerLimit)
        func distance(_ latitude: Double?, _ longitude: Double?) -> Double {
            guard let here, let latitude, let longitude else { return .greatestFiniteMagnitude }
            return PrivateProfile.metres(here, GeoPoint(latitude: latitude, longitude: longitude))
        }
        var seen = Set<String>()
        var rankedSpaces: [Ranked] = []
        for space in spaces where !space.title.trimmingCharacters(in: .whitespaces).isEmpty && !seen.contains("s:" + space.id) {
            guard let match = matchRank(query, name: space.title, others: [space.category, space.address, space.city]) else { continue }
            seen.insert("s:" + space.id)
            let been = space.visitors.contains(meId)
            let mine = space.saved || been
            let mention = mention(space)
            let detail = [space.category, mention.area ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            rankedSpaces.append(Ranked(
                candidate: .init(mention: mention, mine: mine, past: false, badge: space.saved ? L10n.Spaces.saved : been ? L10n.Chats.mentionBeenThere : nil, detail: detail),
                tier: mine ? 0 : 1, match: match, distance: distance(space.latitude, space.longitude), when: 0, name: space.title))
        }
        var rankedEvents: [Ranked] = []
        for event in events where !event.title.trimmingCharacters(in: .whitespaces).isEmpty && !seen.contains("e:" + event.id) {
            guard let match = matchRank(query, name: event.title, others: [event.venue, event.category, event.address]) else { continue }
            seen.insert("e:" + event.id)
            let end = date(event.endsAt).map { $0.timeIntervalSince1970 }
                ?? date(event.startsAt).map { $0.timeIntervalSince1970 + 3 * 3600 }
            let past = end.map { $0 < now.timeIntervalSince1970 } ?? false
            let status = event.rsvp?.mine ?? (event.going ? .going : nil)
            let mine = !past && (status == .going || status == .interested)
            let mention = mention(event, now: now)
            let fallback = [event.date, event.time.components(separatedBy: "–").first ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
            let detail = [dateLabel(mention.startsAt, fallback: fallback), event.venue].filter { !$0.isEmpty }.joined(separator: " · ")
            let start = date(event.startsAt)?.timeIntervalSince1970
            rankedEvents.append(Ranked(
                candidate: .init(mention: mention, mine: mine, past: past,
                                 badge: mine ? (status == .interested ? "Interested" : "Going") : past ? "Ended" : nil, detail: detail),
                tier: past ? 2 : mine ? 0 : 1, match: match, distance: distance(event.latitude, event.longitude),
                when: start.map { past ? -$0 : $0 } ?? 0, name: event.title))
        }
        let projectRows = projects.compactMap { project -> Ranked? in
            guard project.status == nil || project.status == "published",
                  let match = matchRank(query, name: project.title, others: project.interests ?? []) else { return nil }
            let name = project.title.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            let mine = project.own == true || project.ownerId == meId || project.memberIds.contains(meId)
            let mention = mention(project)
            return Ranked(candidate: .init(mention: mention, mine: mine, past: false, detail: detail(mention)),
                          tier: mine ? 0 : 1, match: match, distance: 0, when: 0, name: name)
        }.sorted(by: Ranked.before).prefix(limit).map(\.candidate)
        return (rankedSpaces.sorted(by: Ranked.before).prefix(limit).map(\.candidate),
                rankedEvents.sorted(by: Ranked.before).prefix(limit).map(\.candidate) + projectRows)
    }

    /// The refined bubble shows a mentioned project with its picture on top, so its name isn't repeated
    /// where the text starts or ends with it. `skipped`: the characters left out at the start.
    public static func withoutProjectsAtEnds(_ runs: [(text: String, mention: ChatMention?)]) -> (runs: [(text: String, mention: ChatMention?)], skipped: Int) {
        var rest = runs
        var skipped = 0
        func named(_ run: (text: String, mention: ChatMention?)?) -> Bool {
            guard let run else { return false }
            if let mention = run.mention { return mention.kind == .project }
            return run.text.allSatisfy(\.isWhitespace)
        }
        while named(rest.first) { skipped += rest.removeFirst().text.count }
        while named(rest.last) { rest.removeLast() }
        if let first = rest.first, first.mention == nil {
            let text = String(first.text.drop(while: \.isWhitespace))
            skipped += first.text.count - text.count
            rest[0].text = text
        }
        return (rest, skipped)
    }

    /// Message text split into plain runs and "@Name" mentions, for the bubble.
    public static func parts(_ text: String, _ mentions: [ChatMention]) -> [(text: String, mention: ChatMention?)] {
        guard !mentions.isEmpty else { return [(text, nil)] }
        let sorted = mentions.sorted { $0.name.count > $1.name.count }
        var parts: [(text: String, mention: ChatMention?)] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            var best: (range: Range<Substring.Index>, mention: ChatMention)?
            for mention in sorted {
                if let range = rest.range(of: "@" + mention.name), best.map({ range.lowerBound < $0.range.lowerBound }) ?? true {
                    best = (range, mention)
                }
            }
            guard let best else { parts.append((String(rest), nil)); break }
            if best.range.lowerBound > rest.startIndex { parts.append((String(rest[..<best.range.lowerBound]), nil)) }
            parts.append((String(rest[best.range]), best.mention))
            rest = rest[best.range.upperBound...]
        }
        return parts
    }
}
