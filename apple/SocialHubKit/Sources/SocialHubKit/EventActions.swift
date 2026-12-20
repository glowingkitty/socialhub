// What leaves the app from an event or space page: the calendar entry ("Add to calendar") and
// the directions links ("Navigate"). Foundation only, so both are testable without system UI.
import Foundation

/// The prefilled calendar entry. Only what this reader can see: a hidden address brings neither a
/// location nor coordinates (the event's latitude/longitude are then the area circle's centre).
public struct CalendarPrefill: Equatable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var timeZone: TimeZone
    public var location: String
    public var latitude: Double?
    public var longitude: Double?
    public var url: URL
    public var notes: String

    static let noteLimit = 200

    public init(event: EventItem, link: URL, now: Date = Date()) {
        let hidden = event.addressHidden == true
        let online = event.body?.online?.url
        title = event.title
        let begins = ItemDates.date(event.startsAt) ?? now
        start = begins
        let ends = ItemDates.date(event.endsAt) ?? begins
        end = ends > begins ? ends : begins.addingTimeInterval(3600)
        timeZone = event.body.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
        let venue = hidden ? "" : event.venue
        let address = hidden ? "" : event.address
        if let online {
            location = online
        } else {
            location = address.localizedCaseInsensitiveContains(venue) || venue.isEmpty ? address
                : address.isEmpty ? venue : "\(venue), \(address)" // i18n-ignore: place data joined with a comma
        }
        let point = !hidden && online == nil
        latitude = point ? event.latitude : nil
        longitude = point ? event.longitude : nil
        url = link
        let text = event.description.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let short = text.count > Self.noteLimit ? String(text.prefix(Self.noteLimit)) + "…" : text
        notes = [short, event.externalUrl ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The same entry as an iCalendar file: macOS has no system event editor, so Calendar opens it.
    public func ics(uid: String, now: Date = Date()) -> String {
        let utc: (Date) -> String = {
            SharedFormatters.string($0, .format("yyyyMMdd'T'HHmmss'Z'"), locale: Locale(identifier: "en_US_POSIX"),
                                    timeZone: TimeZone(identifier: "UTC") ?? .current)
        }
        let text: (String) -> String = {
            $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "\\n")
        }
        // i18n-ignore: iCalendar file format
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//SocialHub//Events//EN", "BEGIN:VEVENT",
                     "UID:\(uid)@socialhub.events", "DTSTAMP:\(utc(now))", "DTSTART:\(utc(start))", "DTEND:\(utc(end))", // i18n-ignore: iCalendar fields
                     "SUMMARY:\(text(title))", "DESCRIPTION:\(text(notes))", "LOCATION:\(text(location))", // i18n-ignore: iCalendar fields
                     "URL:\(url.absoluteString)"] // i18n-ignore: iCalendar field
        if let latitude, let longitude { lines.append("GEO:\(latitude);\(longitude)") } // i18n-ignore: iCalendar field
        lines += ["END:VEVENT", "END:VCALENDAR", ""] // i18n-ignore: iCalendar file format
        return lines.joined(separator: "\r\n")
    }
}

/// Where "Navigate" leads: the coordinates when the item has its own, else the address text.
public struct MapDestination: Equatable, Sendable {
    public var name: String
    public var address: String
    public var latitude: Double?
    public var longitude: Double?

    public init(name: String, address: String, latitude: Double?, longitude: Double?) {
        self.name = name.isEmpty ? address : name
        self.address = address
        let valid = latitude.map { (-90...90).contains($0) } == true && longitude.map { (-180...180).contains($0) } == true
        self.latitude = valid ? latitude : nil
        self.longitude = valid ? longitude : nil
    }

    private var target: String {
        if let latitude, let longitude { return "\(latitude),\(longitude)" }
        return address.isEmpty ? name : address
    }

    /// The Google Maps universal link (web `googleDirections`); the fragment keeps the name.
    public var googleWeb: URL? {
        var url = URLComponents(string: "https://www.google.com/maps/dir/")
        url?.queryItems = [.init(name: "api", value: "1"), .init(name: "destination", value: target)]
        url?.fragment = name
        return url?.url
    }

    public var googleApp: URL? {
        var url = URLComponents(string: "comgooglemaps://")
        url?.queryItems = [.init(name: "daddr", value: target)]
        return url?.url
    }

    /// Apple Maps directions (coordinates when known). The in-app chooser opens `MKMapItem` when
    /// there are coordinates; the Live Activity's Navigate uses this link (`MapsApp.navigateURL`).
    public var appleMaps: URL? {
        var url = URLComponents(string: "maps://")
        url?.queryItems = [.init(name: "daddr", value: target)]
        return url?.url
    }
}
