import Foundation
import XCTest
@testable import SocialHubKit

final class ShareIntakeTests: XCTestCase {
    // MARK: Items

    func testSafariLinkWithPageTitle() throws {
        let share = ShareIntake.parse([.url(URL(string: "https://example.org/article")!)], title: "  An article ")
        XCTAssertEqual(share.url?.absoluteString, "https://example.org/article")
        XCTAssertEqual(share.title, "An article")
        XCTAssertNil(share.text)
        XCTAssertEqual(share.kinds, [.link])
        XCTAssertTrue(share.allowsEvent)
        XCTAssertEqual(share.composedText, "https://example.org/article")
    }

    func testTextThatIsOnlyALinkBecomesTheLink() {
        let share = ShareIntake.parse([.text(" https://lu.ma/abc123 \n")])
        XCTAssertEqual(share.url?.absoluteString, "https://lu.ma/abc123")
        XCTAssertNil(share.text)
        XCTAssertTrue(share.isEventPage)
    }

    func testTextWithALinkKeepsTheTextAndFindsTheLink() {
        let share = ShareIntake.parse([.text("Come along! https://www.meetup.com/swift/events/301/ see you")])
        XCTAssertEqual(share.url?.absoluteString, "https://www.meetup.com/swift/events/301/")
        XCTAssertEqual(share.text, "Come along! https://www.meetup.com/swift/events/301/ see you")
        XCTAssertEqual(share.composedText, "Come along! https://www.meetup.com/swift/events/301/ see you")
        XCTAssertEqual(share.kinds, [.link, .text])
    }

    func testPlainTextHasNoLinkAndNoEvent() {
        let share = ShareIntake.parse([.text("Just a thought")], title: "Just a thought")
        XCTAssertNil(share.url)
        XCTAssertEqual(share.text, "Just a thought")
        XCTAssertNil(share.title)
        XCTAssertEqual(share.kinds, [.text])
        XCTAssertFalse(share.allowsEvent)
        XCTAssertEqual(share.composedText, "Just a thought")
    }

    func testSecondLinkStaysInTextAndNonWebSchemesAreText() {
        let share = ShareIntake.parse([.url(URL(string: "https://a.example/1")!), .url(URL(string: "https://b.example/2")!),
                                       .url(URL(string: "mailto:x@example.org")!)])
        XCTAssertEqual(share.url?.absoluteString, "https://a.example/1")
        XCTAssertEqual(share.text, "https://b.example/2\nmailto:x@example.org")
    }

    func testFileURLsAreIgnoredAsLinks() {
        let share = ShareIntake.parse([.url(URL(fileURLWithPath: "/tmp/x.pdf"))])
        XCTAssertTrue(share.isEmpty)
    }

    func testImagesVideosPdfsAndFilesByTypeAndExtension() {
        let share = ShareIntake.parse([
            .file(name: "IMG_0001.HEIC", typeIdentifiers: ["public.heic", "public.image"], byteCount: 10, path: "0-IMG_0001.HEIC"),
            .file(name: "clip.mov", typeIdentifiers: ["com.apple.quicktime-movie"], byteCount: 20, path: "1-clip.mov"),
            .file(name: "ticket.pdf", typeIdentifiers: ["com.adobe.pdf"], byteCount: 30, path: "2-ticket.pdf"),
            .file(name: "notes.docx", typeIdentifiers: ["public.data"], byteCount: 40, path: "3-notes.docx"),
            .file(name: "photo.png", typeIdentifiers: ["public.data"], byteCount: 50, path: "4-photo.png"),
            .file(name: "talk.mp4", typeIdentifiers: [], byteCount: 60, path: "5-talk.mp4"),
            .file(name: "scan", typeIdentifiers: ["com.adobe.pdf"], byteCount: 70, path: "6-scan"),
        ])
        XCTAssertEqual(share.files.map(\.kind), [.image, .video, .pdf, .file, .image, .video, .pdf])
        XCTAssertEqual(share.files.map(\.mimeType), ["image/heic", "video/quicktime", "application/pdf",
                                                    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                                                    "image/png", "video/mp4", "application/pdf"])
        XCTAssertEqual(share.kinds, [.image, .video, .pdf, .file])
        XCTAssertEqual(share.itemCount, 7)
        XCTAssertFalse(share.allowsEvent)
    }

    func testAtMostTenFiles() {
        let items = (0..<14).map { RawSharedItem.file(name: "\($0).jpg", typeIdentifiers: ["public.jpeg"], byteCount: 1, path: "\($0).jpg") }
        XCTAssertEqual(ShareIntake.parse(items).files.count, ShareIntake.maxFiles)
    }

    func testFileSuppressesSourceURLAndCaption() {
        let share = ShareIntake.parse([
            .file(name: "a.jpg", typeIdentifiers: ["public.jpeg"], byteCount: 1, path: "a.jpg"),
            .text("Look at this"), .url(URL(string: "https://example.org/p")!),
        ])
        XCTAssertEqual(share.kinds, [.image])
        XCTAssertEqual(share.itemCount, 1)
        XCTAssertEqual(share.composedText, "")
        XCTAssertNil(share.url)
        XCTAssertFalse(share.allowsEvent)
    }

    func testDirectFileLinksCannotCreateEvents() {
        for address in ["https://example.org/paper%2Epdf?token=sample", "https://example.org/photo.PNG", "https://example.org/clip.mp4"] {
            XCTAssertFalse(ShareIntake.parse([.url(URL(string: address)!)]).allowsEvent, address)
        }
    }

    func testMultipleRecipientsRoundTrip() throws {
        let selection = ShareDestination.chats(ids: ["one", "group", "channel"], message: "hi", voice: "voice.m4a")
        XCTAssertEqual(try JSONDecoder().decode(ShareDestination.self, from: JSONEncoder().encode(selection)), selection)
        XCTAssertEqual(selection.voice, "voice.m4a")
    }

    func testInterruptedDeliveryKeepsAcknowledgedRecipientsAndStableRetryIDs() throws {
        var delivery = ShareDeliveryState()
        let first = delivery.prepare(recipient: "one", part: "content")
        let second = delivery.prepare(recipient: "group", part: "content")
        XCTAssertNotEqual(first.id, second.id)
        delivery.acknowledge(recipient: "one", part: "content")
        delivery.needsRetry = true
        let saved = try JSONEncoder().encode(delivery)
        var resumed = try JSONDecoder().decode(ShareDeliveryState.self, from: saved)
        XCTAssertTrue(resumed.needsRetry)
        XCTAssertTrue(resumed.prepare(recipient: "one", part: "content").sent)
        XCTAssertEqual(resumed.prepare(recipient: "group", part: "content"), second)
        XCTAssertFalse(resumed.prepare(recipient: "one", part: "link").sent)
    }

    func testShareRequestRoundTripAndAppURL() throws {
        let request = ShareRequest(share: IncomingShare(url: URL(string: "https://example.org")!), destination: .chat(id: "c1", message: "hi"))
        let decoded = try JSONDecoder().decode(ShareRequest.self, from: JSONEncoder().encode(request))
        XCTAssertEqual(decoded, request)
        XCTAssertEqual(ShareRequest.id(from: request.appURL), request.id)
        XCTAssertNil(ShareRequest.id(from: URL(string: "socialhub://share/not-a-uuid")!))
        XCTAssertNil(ShareRequest.id(from: URL(string: "socialhub://profile/own/posts/1")!))
        XCTAssertFalse(request.expired(at: request.createdAt.addingTimeInterval(3600)))
        XCTAssertTrue(request.expired(at: request.createdAt.addingTimeInterval(ShareRequest.lifetime + 1)))
    }

    // MARK: Event links

    func testEventPlatforms() {
        let yes = ["https://lu.ma/x1y2", "https://luma.com/evt-abc", "https://www.meetup.com/berlin-swift/events/30001/",
                   "https://ra.co/events/2000001", "https://www.eventbrite.de/e/party-tickets-123", "https://www.eventbrite.co.uk/e/talk-1"]
        let no = ["https://lu.ma/", "https://www.meetup.com/berlin-swift/", "https://ra.co/dj/someone",
                  "https://www.eventbrite.com/d/germany/events/", "https://example.org/events/1"]
        for link in yes { XCTAssertTrue(EventLinks.isEventPage(URL(string: link)!), link) }
        for link in no { XCTAssertFalse(EventLinks.isEventPage(URL(string: link)!), link) }
    }

    // MARK: Chats

    private func chat(_ id: String, _ title: String, people: [String] = ["p"], group: GroupMeta? = nil,
                      community: ChatCommunity? = nil, enrolling: Bool? = nil, archived: Bool? = nil) -> Conversation {
        var chat = Conversation(id: id, personIds: people, title: title, unread: 0, messages: [])
        chat.group = group
        chat.community = community
        chat.enrolling = enrolling
        chat.archived = archived
        return chat
    }

    func testTargetsKeepOrderAndSkipChatsThatCantSend() {
        let targets = ShareTarget.from([
            chat("a", "Ana", people: ["ana"]),
            chat("b", "Climbing", people: ["x", "y"]),
            chat("c", "General", people: [], community: ChatCommunity(id: "k", title: "Berlin Makers")),
            chat("d", "New device", enrolling: true),
            chat("e", "Old", archived: true),
        ])
        XCTAssertEqual(targets.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(targets.map(\.kind), [.direct, .group, .channel])
        XCTAssertEqual(targets[0].personId, "ana")
        XCTAssertEqual(targets[2].subtitle, "Berlin Makers")
    }

    func testOneListMostRecentFirstAndSearchCoversAll() {
        let times: [String: Date] = ["a": Date(timeIntervalSince1970: 10), "b": Date(timeIntervalSince1970: 30),
                                     "m": Date(timeIntervalSince1970: 20)]
        var pinned = chat("a", "Ana", people: ["ana"])
        pinned.pinned = true
        let targets = ShareTarget.from([
            pinned,
            chat("b", "Ben", people: ["ben"]),
            chat("c", "New chat", people: ["cy"]),
            chat("m", "General", people: [], community: ChatCommunity(id: "k", title: "Café Makers")),
        ], activity: { times[$0.id] })
        XCTAssertEqual(targets.map(\.id), ["b", "m", "a", "c"])
        XCTAssertEqual(ShareTargetList.list(targets).count, 4)
        XCTAssertEqual(ShareTargetList.list(targets, query: " cafe ").map(\.id), ["m"])
    }

    // MARK: Links to chats (same cases as the web's share-intake.spec.ts)

    func testASharedLinkGoesAsItsOwnMessageWithTheSharingAppsTitle() {
        let url = URL(string: "https://www.youtube.com/watch?v=abc")!
        let share = IncomingShare(title: " A  talk ", text: "Watch \(url.absoluteString)", url: url)
        let parts = share.chatParts(message: " Look ", hasFiles: false)
        XCTAssertEqual(parts.text, "Look\nWatch")
        XCTAssertEqual(parts.link, url)
        XCTAssertEqual(share.sharedLinkPreview?.title, "A talk")
        XCTAssertNil(IncomingShare(url: url).sharedLinkPreview)
        let withFiles = IncomingShare(title: "T", url: url).chatParts(message: "Hi", hasFiles: true)
        XCTAssertEqual(withFiles.text, "Hi")
        XCTAssertNil(withFiles.link)
    }

    func testLinkPreviewCleansTextAndFillsGaps() {
        let long = String(repeating: "word ", count: 100)
        let page = ChatLinkPreview(title: "Page title", thumbnail: "abc", description: " Line\none \(long)")!
        XCTAssertTrue(page.description!.hasPrefix("Line one word"))
        XCTAssertEqual(page.description!.count, ChatLinkPreview.maxDescription)
        XCTAssertNil(ChatLinkPreview(title: "  ", thumbnail: nil, description: "Only this"))
        let merged = ChatLinkPreview(title: "Shared title", thumbnail: nil)!.filled(from: page)
        XCTAssertEqual(merged.title, "Shared title")
        XCTAssertEqual(merged.thumbnail, "abc")
        XCTAssertEqual(ChatLinkPreview(wire: merged.wire)?.description, page.description)
    }

    func testOldChatDestinationsStillDecode() throws {
        let old = Data(#"{"chat":{"id":"c1","message":"hi"}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ShareDestination.self, from: old), .chat(id: "c1", message: "hi", voice: nil))
    }

    #if canImport(CryptoKit)
    // MARK: Hand-over

    func testQueuedShareLeaseIsExclusiveAndReleased() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = ShareInbox(directory: root, shareKey: Data(repeating: 3, count: 32))
        let id = UUID()
        try inbox.prepare(id)
        do {
            let first = try XCTUnwrap(inbox.lease(id))
            XCTAssertNil(try inbox.lease(id))
            withExtendedLifetime(first) {}
        }
        XCTAssertNotNil(try inbox.lease(id))
    }

    func testInboxSealsRequestsAndTargets() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = Data((0..<32).map { UInt8($0) })
        let inbox = ShareInbox(directory: root, shareKey: key)
        let request = ShareRequest(share: IncomingShare(text: "secret plans"), destination: .chat(id: "c1", message: "for you"))
        try inbox.write(request)
        let raw = try Data(contentsOf: inbox.folder(request.id).appendingPathComponent("request.sealed"))
        XCTAssertNil(raw.range(of: Data("secret".utf8)), "manifest is sealed")
        XCTAssertEqual(inbox.read(request.id), request)
        XCTAssertEqual(inbox.pending().map(\.id), [request.id])
        XCTAssertNil(ShareInbox(directory: root, shareKey: Data(repeating: 9, count: 32)).read(request.id), "other key")

        try inbox.writeTargets([ShareTarget(id: "c1", title: "Ana", kind: .direct)])
        XCTAssertEqual(inbox.readTargets().map(\.title), ["Ana"])

        let file = IncomingShareFile(name: "a.jpg", kind: .image, mimeType: "image/jpeg", byteCount: 1, path: "0-a.jpg")
        XCTAssertEqual(inbox.url(of: file, in: request.id)?.lastPathComponent, "0-a.jpg")
        XCTAssertNil(inbox.url(of: IncomingShareFile(name: "x", kind: .file, mimeType: "", byteCount: 0, path: "../x"), in: request.id))

        XCTAssertEqual(inbox.purge(now: request.createdAt.addingTimeInterval(60)), [])
        XCTAssertEqual(inbox.purge(now: request.createdAt.addingTimeInterval(ShareRequest.lifetime + 60)), [request.id])
        XCTAssertTrue(inbox.pending().isEmpty)
    }
    #endif
}

final class EventPageMetadataTests: XCTestCase {
    func testJSONLDEventWithPlaceAndAddress() throws {
        let html = """
        <html><head><title>Ignored</title>
        <meta property="og:title" content="OG title">
        <script type="application/ld+json">
        {"@context":"https://schema.org","@type":"MusicEvent","name":"Late Night &amp; Friends",
         "startDate":"2026-12-31T22:00:00+01:00","endDate":"2027-01-01T06:00:00+01:00",
         "location":{"@type":"Place","name":"Club Example","address":{"@type":"PostalAddress",
           "streetAddress":"Holzmarktstraße 25","postalCode":"10243","addressLocality":"Berlin","addressCountry":"DE"}},
         "description":"  Dance   all night "}
        </script></head></html>
        """
        let meta = EventPageMetadata.parse(html: html)
        XCTAssertEqual(meta.title, "Late Night & Friends")
        XCTAssertEqual(meta.description, "Dance all night")
        XCTAssertEqual(meta.place, "Club Example, Holzmarktstraße 25, 10243 Berlin, DE")
        XCTAssertEqual(meta.startsAt, ISO8601DateFormatter().date(from: "2026-12-31T21:00:00Z"))
        XCTAssertEqual(meta.endsAt, ISO8601DateFormatter().date(from: "2027-01-01T05:00:00Z"))
        XCTAssertFalse(meta.online)
    }

    func testGraphArrayAndOnlineEvent() {
        let html = """
        <script type='application/ld+json'>{"@graph":[{"@type":"Organization","name":"Org"},
        {"@type":["Event"],"name":"Swift talk","startDate":"2027-02-03T18:30:00.000Z",
         "eventAttendanceMode":"https://schema.org/OnlineEventAttendanceMode",
         "location":{"@type":"VirtualLocation","url":"https://example.org/live"}}]}</script>
        """
        let meta = EventPageMetadata.parse(html: html)
        XCTAssertEqual(meta.title, "Swift talk")
        XCTAssertTrue(meta.online)
        XCTAssertNil(meta.place)
        XCTAssertEqual(meta.startsAt, ISO8601DateFormatter().date(from: "2027-02-03T18:30:00Z"))
    }

    func testOpenGraphFallbackAndEntities() {
        let html = """
        <head><title>Fallback</title>
        <meta content="Rooftop &#8211; Summer" property="og:title" />
        <meta name="description" content="Drinks &quot;on top&quot;">
        <meta property="event:start_time" content="2027-06-01T19:00">
        <meta property="event:location" content="Tempelhof">
        </head>
        """
        let meta = EventPageMetadata.parse(html: html)
        XCTAssertEqual(meta.title, "Rooftop – Summer")
        XCTAssertEqual(meta.description, "Drinks \"on top\"")
        XCTAssertEqual(meta.place, "Tempelhof")
        XCTAssertNotNil(meta.startsAt)
    }

    func testTitleTagOnlyAndBrokenJSON() {
        let html = "<title> A page </title><script type=\"application/ld+json\">{not json</script>"
        let meta = EventPageMetadata.parse(html: html)
        XCTAssertEqual(meta.title, "A page")
        XCTAssertNil(meta.startsAt)
        XCTAssertTrue(EventPageMetadata.parse(html: "<p>nothing</p>").isEmpty)
    }

    func testDateOnly() {
        let date = EventPageMetadata.date("2027-03-04")
        XCTAssertNotNil(date)
        XCTAssertEqual(Calendar.current.component(.day, from: date!), 4)
    }
}
