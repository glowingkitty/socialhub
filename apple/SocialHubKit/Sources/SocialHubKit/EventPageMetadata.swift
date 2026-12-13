// Event details from a shared event page (docs/specs/share-extension.md "Event links"). The
// server never fetches external event links: the creator's device reads the page (the app,
// EventPageLookup.swift), this parses it, and the person checks and edits every field before
// saving. Sources, best first: schema.org Event in JSON-LD (Luma, Meetup, Resident Advisor and
// Eventbrite publish it), then OpenGraph and `event:` meta tags, then <title>.
// Web counterpart: frontend/src/lib/event-page.ts.
import Foundation

public struct EventPageMetadata: Equatable, Sendable {
    public var title: String?
    public var description: String?
    public var startsAt: Date?
    public var endsAt: Date?
    /// The venue's name and address, one line ("Kater Blau, Holzmarktstraße 25, Berlin").
    public var place: String?
    /// The page says the event happens online.
    public var online = false

    public init(title: String? = nil, description: String? = nil, startsAt: Date? = nil, endsAt: Date? = nil,
                place: String? = nil, online: Bool = false) {
        self.title = title
        self.description = description
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.place = place
        self.online = online
    }

    public var isEmpty: Bool { title == nil && description == nil && startsAt == nil && place == nil }

    /// The most a page read may download (a larger page is cut there; JSON-LD sits in <head>).
    public static let maxBytes = 1_500_000

    public static func parse(html: String) -> EventPageMetadata {
        var result = EventPageMetadata()
        if let event = jsonLDEvents(in: html).first { result = fromSchema(event) }
        let meta = metaTags(in: html)
        if result.title == nil { result.title = clean(meta["og:title"] ?? meta["twitter:title"] ?? titleTag(in: html)) }
        if result.description == nil { result.description = clean(meta["og:description"] ?? meta["description"]) }
        if result.startsAt == nil { result.startsAt = (meta["event:start_time"] ?? meta["og:start_time"]).flatMap(date) }
        if result.endsAt == nil { result.endsAt = (meta["event:end_time"] ?? meta["og:end_time"]).flatMap(date) }
        if result.place == nil { result.place = clean(meta["event:location"] ?? meta["og:location"]) }
        return result
    }

    // MARK: JSON-LD

    static func jsonLDEvents(in html: String) -> [[String: Any]] {
        var events: [[String: Any]] = []
        for block in matches(#"<script[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#, in: html) {
            guard let data = block.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) else { continue }
            collect(json, into: &events)
        }
        return events
    }

    private static func collect(_ json: Any, into events: inout [[String: Any]]) {
        if let list = json as? [Any] {
            for item in list { collect(item, into: &events) }
        } else if let object = json as? [String: Any] {
            if isEvent(object["@type"]) { events.append(object) }
            if let graph = object["@graph"] { collect(graph, into: &events) }
        }
    }

    private static func isEvent(_ type: Any?) -> Bool {
        if let type = type as? String { return type == "Event" || type.hasSuffix("Event") }
        if let types = type as? [Any] { return types.contains { isEvent($0) } }
        return false
    }

    static func fromSchema(_ event: [String: Any]) -> EventPageMetadata {
        var result = EventPageMetadata()
        result.title = clean(event["name"] as? String)
        result.description = clean(event["description"] as? String)
        result.startsAt = (event["startDate"] as? String).flatMap(date)
        result.endsAt = (event["endDate"] as? String).flatMap(date)
        if let mode = event["eventAttendanceMode"] as? String, mode.hasSuffix("OnlineEventAttendanceMode") { result.online = true }
        let locations: [Any] = (event["location"] as? [Any]) ?? (event["location"].map { [$0] } ?? [])
        for location in locations {
            if let text = location as? String {
                result.place = result.place ?? clean(text)
            } else if let object = location as? [String: Any] {
                if (object["@type"] as? String) == "VirtualLocation" {
                    result.online = true
                } else if result.place == nil {
                    result.place = placeLine(object)
                }
            }
        }
        return result
    }

    private static func placeLine(_ place: [String: Any]) -> String? {
        var parts: [String] = []
        if let name = clean(place["name"] as? String) { parts.append(name) }
        if let address = place["address"] as? String, let text = clean(address) {
            parts.append(text)
        } else if let address = place["address"] as? [String: Any] {
            for key in ["streetAddress", "postalCode", "addressLocality", "addressCountry"] {
                let value = address[key] as? String ?? (address[key] as? [String: Any])?["name"] as? String
                if let text = clean(value), !parts.contains(text) { parts.append(text) }
            }
        }
        // "12345 Berlin": join postal code and city with a space.
        if let index = parts.firstIndex(where: { $0.allSatisfy(\.isNumber) }), index + 1 < parts.count {
            parts[index] = parts[index] + " " + parts[index + 1]
            parts.remove(at: index + 1)
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: Meta tags

    static func metaTags(in html: String) -> [String: String] {
        var tags: [String: String] = [:]
        for tag in matches(#"<meta\b([^>]*)>"#, in: html) {
            let attributes = self.attributes(tag)
            guard let key = (attributes["property"] ?? attributes["name"])?.lowercased(),
                  let content = attributes["content"], tags[key] == nil else { continue }
            tags[key] = content
        }
        return tags
    }

    private static func attributes(_ tag: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = #"([a-zA-Z:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        for match in regex.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
            guard let nameRange = Range(match.range(at: 1), in: tag) else { continue }
            let valueRange = Range(match.range(at: 2), in: tag) ?? Range(match.range(at: 3), in: tag)
            result[tag[nameRange].lowercased()] = valueRange.map { decodeEntities(String(tag[$0])) } ?? ""
        }
        return result
    }

    private static func titleTag(in html: String) -> String? {
        matches(#"<title[^>]*>([\s\S]*?)</title>"#, in: html).first.map(decodeEntities)
    }

    // MARK: Helpers

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let decoded = decodeEntities(text)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? nil : String(decoded.prefix(2000))
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        for (entity, value) in [("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"),
                                ("&nbsp;", " "), ("&#x27;", "'"), ("&#x2F;", "/")] {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        if let regex = try? NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]+);"#) {
            for match in regex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed() {
                guard let whole = Range(match.range, in: result), let digits = Range(match.range(at: 2), in: result) else { continue }
                let hex = Range(match.range(at: 1), in: result).map { !result[$0].isEmpty } ?? false
                if let code = UInt32(result[digits], radix: hex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                    result.replaceSubrange(whole, with: String(Character(scalar)))
                }
            }
        }
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }

    /// ISO 8601 with or without seconds, fractions or zone (a missing zone is this device's), or
    /// a date alone (local midnight).
    static func date(_ text: String) -> Date? {
        let text = text.trimmingCharacters(in: .whitespaces)
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mmZZZZZ", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return date }
        }
        return nil
    }
}
