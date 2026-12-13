// Reads a shared event page on this device only (docs/specs/share-extension.md "Event links"):
// the server never fetches external event links. An ephemeral session (no cookies, no cache),
// at most `EventPageMetadata.maxBytes`, 10 seconds; the person checks every field before saving.
// UI tests (`-SHUITest`) read a built-in sample page instead of the network.
//
// Web counterpart: none (a browser can't read another site's page; the web prefills the link and
// the shared title only).
import Foundation
import SocialHubKit

enum EventPageLookup {
    static func read(_ url: URL) async -> EventPageMetadata? {
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") {
            return EventPageMetadata.parse(html: ShareFixtures.eventPage)
        }
        guard ShareIntake.webLink(url) != nil else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            var data = Data()
            data.reserveCapacity(64 * 1024)
            for try await byte in bytes {
                data.append(byte)
                if data.count >= EventPageMetadata.maxBytes { break }
            }
            let html = String(decoding: data, as: UTF8.self)
            let metadata = EventPageMetadata.parse(html: html)
            return metadata.isEmpty ? nil : metadata
        } catch {
            return nil
        }
    }
}

extension ShareFixtures {
    /// A synthetic event page for UI tests (schema.org JSON-LD, like the event platforms').
    static let eventPage = [
        #"<html><head><title>Sample meetup</title>"#, // i18n-ignore: fixture page
        #"<script type="application/ld+json">{"@type":"Event","name":"Sample meetup","#, // i18n-ignore: fixture page
        #""startDate":"2027-05-14T19:00:00+02:00","endDate":"2027-05-14T22:00:00+02:00","#,
        #""location":{"@type":"Place","name":"Community hall","address":{"streetAddress":"Example Street 1","#, // i18n-ignore: fixture page
        #""postalCode":"10115","addressLocality":"Berlin"}},"description":"Bring a friend."}</script></head></html>"#, // i18n-ignore: fixture page
    ].joined()
}
