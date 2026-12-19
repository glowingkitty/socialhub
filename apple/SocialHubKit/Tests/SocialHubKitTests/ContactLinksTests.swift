// Contact-link parsing, the add-contact field, saved contacts and SVG path parsing. The cases
// mirror the web unit specs one to one. They run only on
// Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/unit/contact-links.spec.ts, frontend/tests/unit/contact-input.spec.ts
import XCTest
@testable import SocialHubKit

final class ContactLinksTests: XCTestCase {
    @discardableResult
    func expectParsed(_ raw: String, platform: ContactPlatform? = nil, kind: String? = nil, handle: String?? = .none,
                      phone: String?? = .none, label: String? = nil, href: String?? = .none,
                      file: StaticString = #filePath, line: UInt = #line) -> ParsedContactLink? {
        guard let parsed = ContactLinks.parse(raw) else {
            XCTFail("\(raw) did not parse", file: file, line: line)
            return nil
        }
        XCTAssertEqual(parsed.raw, raw, "raw text is kept exactly", file: file, line: line)
        if let platform { XCTAssertEqual(parsed.platform, platform, "\(raw) → platform", file: file, line: line) }
        if let kind { XCTAssertEqual(parsed.kind, kind, "\(raw) → kind", file: file, line: line) }
        if case .some(let value) = handle { XCTAssertEqual(parsed.handle, value, "\(raw) → handle", file: file, line: line) }
        if case .some(let value) = phone { XCTAssertEqual(parsed.phone, value, "\(raw) → phone", file: file, line: line) }
        if let label { XCTAssertEqual(parsed.label, label, "\(raw) → label", file: file, line: line) }
        if case .some(let value) = href { XCTAssertEqual(parsed.href, value, "\(raw) → href", file: file, line: line) }
        return parsed
    }

    func account(_ result: TypedAccountResult) -> ParsedContactLink? {
        if case .account(let parsed) = result { return parsed }
        return nil
    }

    func isError(_ result: TypedAccountResult) -> Bool {
        if case .error = result { return true }
        return false
    }

    func testInstagramProfileQRAndShareLinksYieldTheUsername() {
        expectParsed("https://www.instagram.com/natgeo?igsh=MWQ1ZGUxMzBkMA==&utm_source=qr", platform: .instagram, kind: "profile",
                     handle: "natgeo", label: "@natgeo", href: "https://www.instagram.com/natgeo/")
        expectParsed("https://instagram.com/natgeo?utm_source=qr", handle: "natgeo")
        expectParsed("instagram.com/natgeo/", handle: "natgeo")
        expectParsed("https://www.instagram.com/robin.sketches_demo/?hl=de", handle: "robin.sketches_demo")
        expectParsed("https://m.instagram.com/natgeo", handle: "natgeo")
        expectParsed("https://www.instagram.com/_u/natgeo", handle: "natgeo")
        expectParsed("https://www.instagram.com/stories/natgeo/3312345678901234567/", handle: "natgeo")
        expectParsed("https://ig.me/m/natgeo", handle: "natgeo", href: "https://www.instagram.com/natgeo/")
        expectParsed("instagram://user?username=natgeo", handle: "natgeo", href: "https://www.instagram.com/natgeo/")
    }

    func testInstagramLinksThatAreNotProfilesKeepNoUsername() {
        expectParsed("https://www.instagram.com/p/C1a2b3c4d5e/", platform: .instagram, kind: "post", handle: .some(nil))
        expectParsed("https://www.instagram.com/reel/C9xYz123abc/?igsh=abc", kind: "post", handle: .some(nil))
        expectParsed("https://www.instagram.com/explore/tags/berlin/", handle: .some(nil))
        expectParsed("https://www.instagram.com/share/BAexampleCode", kind: "share", handle: .some(nil))
    }

    func testSocialProfileCodesPreserveRawTextAndRoundTripThroughTheCoreContactForm() throws {
        let linkedIn = try XCTUnwrap(expectParsed("https://www.linkedin.com/in/socialhub-example/?fromQR=1",
            platform: .linkedin, kind: "linkedin-profile", handle: "socialhub-example",
            href: "https://www.linkedin.com/in/socialhub-example/"))
        expectParsed("de.linkedin.com/in/SocialHub-Example", platform: .linkedin)
        expectParsed("https://www.tiktok.com/@socialhub.example?lang=en", platform: .tiktok,
                     kind: "tiktok-profile", handle: "socialhub.example", href: "https://www.tiktok.com/@socialhub.example")
        expectParsed("https://bsky.app/profile/SocialHub.Example", platform: .bluesky,
                     kind: "bluesky-profile", handle: "socialhub.example", href: "https://bsky.app/profile/socialhub.example")
        expectParsed("https://bsky.app/profile/did:plc:abcdefghijklmnopqrstuvwx", platform: .bluesky, label: "Bluesky profile")
        for raw in [
            "https://linkedin.com.example.org/in/socialhub-example",
            "https://other@linkedin.com/in/socialhub-example",
            "https://www.linkedin.com/company/socialhub-example",
            "https://www.tiktok.com/@socialhub.example/video/1",
            "https://vm.tiktok.com/some-code/",
            "https://bsky.app/profile/socialhub.example/post/1",
        ] {
            expectParsed(raw, platform: .link, kind: "https")
        }

        var draft = ContactDraft()
        draft.accounts = [linkedIn.linkedAccount(id: "example", addedAt: "", via: "camera")]
        let accounts = LiveContactMap.coreForm(draft, existing: nil)["accounts"]
        XCTAssertEqual(accounts.array?.first?["platform"].string, "link")
        let saved = try XCTUnwrap(LiveContactMap.savedContact(["id": "test", "accounts": accounts]))
        XCTAssertEqual(saved.accounts?.first?.raw, linkedIn.raw)
        XCTAssertEqual(saved.accounts?.first?.platform, .linkedin)
        XCTAssertEqual(PrivateMessengers.entries(saved).first?.profilePlatform, .linkedin)
    }

    func testMastodonScannerAndManualFederatedAccounts() throws {
        let link = try XCTUnwrap(expectParsed("https://social.example.org/@robin?from=qr", platform: .mastodon,
             kind: "mastodon-profile", handle: "robin@social.example.org", label: "@robin@social.example.org",
             href: "https://social.example.org/@robin"))
        let same = try XCTUnwrap(account(ContactLinks.typedAccount(.mastodon, "@Robin@Social.Example.org")))
        let other = try XCTUnwrap(ContactLinks.parse("https://mastodon.social/@robin"))
        XCTAssertTrue(ContactLinks.sameAccount(link, same))
        XCTAssertFalse(ContactLinks.sameAccount(link, other))
        XCTAssertTrue(isError(ContactLinks.typedAccount(.mastodon, "@robin")))
        expectParsed("https://www.youtube.com/@robin", platform: .link)
        expectParsed("https://social.example.org/@robin/1234", platform: .link)
        let draft = try XCTUnwrap(PrivateMessengers.with(ContactDraft(), .bluesky, "@Robin.Bsky.Social").draft)
        let saved = try XCTUnwrap(PrivateMessengers.with(draft, .mastodon, link.raw).draft)
        XCTAssertEqual(PrivateMessengers.entries(saved).map(\.field), [.bluesky, .mastodon])
        XCTAssertEqual(saved.accounts.first?.href, "https://bsky.app/profile/robin.bsky.social")
    }

    func testWhatsAppQRCodesAreOpaqueAndNumberLinksKeepTheNumber() {
        let qr = expectParsed("https://wa.me/qr/A1B2C3D4E5F6G1", platform: .whatsapp, kind: "qr", phone: .some(nil),
                              href: "https://wa.me/qr/A1B2C3D4E5F6G1")
        XCTAssertTrue(qr?.note?.lowercased().contains("no phone number") == true)
        expectParsed("https://wa.me/4915123456789", kind: "phone", phone: "+4915123456789", href: "https://wa.me/4915123456789")
        expectParsed("wa.me/4915123456789?text=Hi", phone: "+4915123456789")
        expectParsed("https://api.whatsapp.com/send?phone=4915123456789&text=hello", phone: "+4915123456789")
        expectParsed("https://api.whatsapp.com/send/?phone=4915123456789&type=phone_number&app_absent=0", phone: "+4915123456789")
        expectParsed("whatsapp://send?phone=4915123456789", phone: "+4915123456789", href: "https://wa.me/4915123456789")
        expectParsed("https://wa.me/message/ABCDEF123456", kind: "business", phone: .some(nil))
        expectParsed("https://chat.whatsapp.com/AbCdEfGhIjK1234567890", kind: "group", phone: .some(nil))
    }

    func testSignalLinksFollowTheCoreRuleAndNeverInventANumber() {
        let username = expectParsed("https://signal.me/#eu/opaque-username-token", platform: .signal, kind: "username-link",
                                    handle: .some(nil), phone: .some(nil), href: "https://signal.me/#eu/opaque-username-token")
        XCTAssertTrue(username?.note?.contains("doesn't reveal") == true)
        expectParsed("https://signal.me/#eu/CiAx9Qs0rQZgJk7zWmWJ8Lp2b_m8yJp4h0mX7aV1yT2nRBAB", kind: "username-link")
        expectParsed("https://signal.me/#p/+49123456", kind: "phone", phone: "+49123456")
        for link in ["https://user@signal.me/#p/+1", "https://signal.me:443/#p/+1", "https://signal.me/"] {
            XCTAssertFalse(ContactLinks.isCoreSignalLink(link), link)
            XCTAssertNotEqual(ContactLinks.parse(link)?.platform, .signal, link)
        }
        // The same link without a scheme, with http:// or with Signal's sgnl:// is read as its
        // https link (core `signal_https`), long #eu/ hashes included.
        let hash = "Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g"
        for link in ["signal.me/#eu/\(hash)", "http://signal.me/#eu/\(hash)", "sgnl://signal.me/#eu/\(hash)", " https://signal.me/#eu/\(hash)\n"] {
            expectParsed(link, platform: .signal, kind: "username-link", href: "https://signal.me/#eu/\(hash)")
        }
        expectParsed("signal.me/#p/+491512345678", platform: .signal, kind: "phone", phone: "+491512345678",
                     href: "https://signal.me/#p/+491512345678")
        XCTAssertFalse(ContactLinks.isCoreSignalLink("http://signal.me/#p/+1"))
        XCTAssertEqual(ContactLinks.parse("https://evil.test/#p/+1")?.platform, .link)
        XCTAssertNil(ContactLinks.parse("https://evil.test/#p/+1")?.phone)
        XCTAssertTrue(ContactLinks.isCoreSignalLink("https://signal.me/#p/+49123456"))
        expectParsed("https://signal.group/#CjQKIExampleGroupLinkData", platform: .signal, kind: "group")
    }

    func testTelegramUsernamesPhoneLinksInvitesAndTemporaryProfileLinks() {
        expectParsed("https://t.me/durov", platform: .telegram, kind: "profile", handle: "durov", href: "https://t.me/durov")
        expectParsed("t.me/durov", handle: "durov")
        expectParsed("https://telegram.me/durov", handle: "durov", href: "https://t.me/durov")
        expectParsed("https://durov.t.me/", handle: "durov")
        expectParsed("tg://resolve?domain=durov", handle: "durov", href: "https://t.me/durov")
        expectParsed("https://t.me/+4915123456789", kind: "phone", phone: "+4915123456789")
        expectParsed("tg://resolve?phone=4915123456789", kind: "phone", phone: "+4915123456789")
        expectParsed("https://t.me/+AbCdEfGhIjKlMnOp", kind: "invite", handle: .some(nil))
        expectParsed("https://t.me/joinchat/AAAAAEHbEkejzxUjAUCzYg", kind: "invite")
        expectParsed("https://t.me/contact/abcDEF123456", kind: "contact-token", handle: .some(nil), phone: .some(nil))
        expectParsed("https://t.me/telegram/123", kind: "post", handle: "telegram")
        expectParsed("https://t.me/s/telegram", kind: "channel", handle: "telegram")
        expectParsed("https://t.me/addstickers/Animals", kind: "link", handle: .some(nil))
    }

    func testOtherLinksAndTextFallBackSafely() {
        expectParsed("https://example.org/robin", platform: .link, label: "example.org/robin", href: "https://example.org/robin")
        expectParsed("mailto:robin@example.org", platform: .link, href: "mailto:robin@example.org")
        expectParsed("tel:+4930123456", platform: .link, href: "tel:+4930123456")
        for raw in ["javascript:alert(1)", "data:text/html,<script>alert(1)</script>", "file:///etc/passwd", "sgnl://example.org/#eu/x"] {
            XCTAssertNotNil(ContactLinks.parse(raw), raw)
            XCTAssertNil(ContactLinks.parse(raw)?.href, raw)
        }
        // Signal's own app scheme becomes its https link, never a sgnl:// href.
        XCTAssertEqual(ContactLinks.parse("sgnl://signal.me/#eu/x")?.href, "https://signal.me/#eu/x")
        expectParsed("BEGIN:VCARD\nVERSION:3.0\nFN:Robin Lee\nEND:VCARD", platform: .text, href: .some(nil))
        expectParsed("Hello, find me at the bar", platform: .text, href: .some(nil))
        let padded = expectParsed("  https://t.me/durov\n", platform: .telegram, handle: "durov")
        XCTAssertEqual(padded?.raw, "  https://t.me/durov\n")
        XCTAssertNil(ContactLinks.parse("   "))
    }

    func testTypedHandlesAndNumbersBecomeAccountsForTheChosenApp() {
        let instagram = account(ContactLinks.typedAccount(.instagram, "@robin.sketches"))
        XCTAssertEqual(instagram?.platform, .instagram)
        XCTAssertEqual(instagram?.handle, "robin.sketches")
        XCTAssertEqual(instagram?.href, "https://www.instagram.com/robin.sketches/")
        XCTAssertEqual(instagram?.raw, "@robin.sketches")
        XCTAssertEqual(account(ContactLinks.typedAccount(.telegram, "@robin_demo"))?.href, "https://t.me/robin_demo")
        XCTAssertTrue(isError(ContactLinks.typedAccount(.telegram, "@ab")))
        let whatsapp = account(ContactLinks.typedAccount(.whatsapp, "+49 151 2345 6789"))
        XCTAssertEqual(whatsapp?.phone, "+4915123456789")
        XCTAssertEqual(whatsapp?.href, "https://wa.me/4915123456789")
        XCTAssertEqual(account(ContactLinks.typedAccount(.whatsapp, "0049 151 2345 6789"))?.phone, "+4915123456789")
        XCTAssertTrue(isError(ContactLinks.typedAccount(.whatsapp, "0151 234567")))
        let signalPhone = account(ContactLinks.typedAccount(.signal, "+49 151 2345 6789"))
        XCTAssertEqual(signalPhone?.phone, "+4915123456789")
        XCTAssertEqual(signalPhone?.href, "https://signal.me/#p/+4915123456789")
        XCTAssertTrue(ContactLinks.isCoreSignalLink(signalPhone?.href ?? ""))
        let signalName = account(ContactLinks.typedAccount(.signal, "robin.42"))
        XCTAssertEqual(signalName?.kind, "username")
        XCTAssertEqual(signalName?.handle, "robin.42")
        XCTAssertNotNil(signalName)
        XCTAssertNil(signalName?.href)
        XCTAssertTrue(isError(ContactLinks.typedAccount(.signal, "robin")))
        XCTAssertTrue(ContactLinks.looksTyped("@robin"))
        XCTAssertTrue(ContactLinks.looksTyped("robin.sketches"))
        XCTAssertTrue(ContactLinks.looksTyped("+49 151 2345678"))
        XCTAssertFalse(ContactLinks.looksTyped("https://t.me/durov"))
        XCTAssertFalse(ContactLinks.looksTyped("instagram.com/natgeo"))
    }

    func testTheSameAccountIsRecognisedAcrossLinkShapes() throws {
        let a = try XCTUnwrap(ContactLinks.parse("https://www.instagram.com/NatGeo?utm_source=qr"))
        let b = try XCTUnwrap(ContactLinks.parse("instagram://user?username=natgeo"))
        XCTAssertTrue(ContactLinks.sameAccount(a, b))
        XCTAssertTrue(ContactLinks.sameAccount(try XCTUnwrap(ContactLinks.parse("https://wa.me/4915123456789")),
                                               try XCTUnwrap(ContactLinks.parse("https://api.whatsapp.com/send?phone=4915123456789"))))
        XCTAssertFalse(ContactLinks.sameAccount(try XCTUnwrap(ContactLinks.parse("https://t.me/durov")),
                                                try XCTUnwrap(ContactLinks.parse("https://instagram.com/durov"))))
        XCTAssertFalse(ContactLinks.sameAccount(try XCTUnwrap(ContactLinks.parse("https://wa.me/qr/AAAA")),
                                                try XCTUnwrap(ContactLinks.parse("https://wa.me/qr/BBBB"))))
    }

    func testWebURLMatchesTheBrowserDetailsTheParserUses() throws {
        let url = try XCTUnwrap(WebURL.parse("HTTPS://Signal.ME:443/#p/+1"))
        XCTAssertEqual(url.hostname, "signal.me")
        XCTAssertEqual(url.port, "")
        XCTAssertEqual(url.href, "https://signal.me/#p/+1")
        XCTAssertEqual(try XCTUnwrap(WebURL.parse("https://example.org")).href, "https://example.org/")
        XCTAssertEqual(try XCTUnwrap(WebURL.parse("mailto:robin@example.org")).path, "robin@example.org")
        XCTAssertEqual(try XCTUnwrap(WebURL.parse("http://127.0.0.1:5187/?person=marco#people")).origin, "http://127.0.0.1:5187")
        XCTAssertNil(WebURL.parse("signal.me/#eu/x"))
        XCTAssertNil(WebURL.parse("https://exa mple.org/"))
    }
}

final class ContactInputTests: XCTestCase {
    var people: [Person] = []

    override func setUpWithError() throws {
        people = try SocialHubKitTests.fixtures().people
    }

    func testLinksAreDetectedAsPlatformAccounts() {
        guard case .link(let instagram) = ContactInputClassifier.classify("https://www.instagram.com/natgeo?igsh=abc&utm_source=qr", people: people) else {
            return XCTFail("not a link")
        }
        XCTAssertEqual(instagram.platform, .instagram)
        XCTAssertEqual(instagram.handle, "natgeo")
        guard case .link(let whatsapp) = ContactInputClassifier.classify("wa.me/qr/A1B2C3D4E5F6G1", people: people) else { return XCTFail() }
        XCTAssertEqual(whatsapp.kind, "qr")
        guard case .link(let signal) = ContactInputClassifier.classify("https://signal.me/#eu/opaque-token", people: people) else { return XCTFail() }
        XCTAssertEqual(signal.kind, "username-link")
        guard case .link(let telegram) = ContactInputClassifier.classify("t.me/durov", people: people) else { return XCTFail() }
        XCTAssertEqual(telegram.handle, "durov")
        guard case .link(let other) = ContactInputClassifier.classify("https://example.org/me", people: people) else { return XCTFail() }
        XCTAssertEqual(other.platform, .link)
    }

    func testSocialHubProfileLinksOpenThePerson() throws {
        let marco = try XCTUnwrap(people.first { $0.id == "marco" })
        XCTAssertEqual(ContactInputClassifier.classify("https://socialhub-ui-demo.vercel.app/?person=marco&panel=profile:marco#people", people: people),
                       .socialHubLink(marco))
        XCTAssertEqual(ContactInputClassifier.socialHubPerson("http://127.0.0.1:5187/?person=marco#people", people: people), marco)
        XCTAssertNil(ContactInputClassifier.socialHubPerson("https://evil.example/?person=marco", people: people))
        XCTAssertNil(ContactInputClassifier.socialHubPerson("https://socialhub-ui-demo.vercel.app/?person=nobody", people: people))
        XCTAssertEqual(ContactInputClassifier.socialHubPerson("https://app.example/?person=marco", people: people, origin: "https://app.example"), marco)
    }

    func testBareUsernamesSearchSocialHubAndLeaveThePlatformOpen() throws {
        let amina = ContactInputClassifier.classify("amina", people: people)
        XCTAssertEqual(amina.kind, "handle")
        XCTAssertEqual(amina.matches.map(\.id), ["amina"])
        if case .handle(let value, _) = ContactInputClassifier.classify("@robin.sketches", people: people) {
            XCTAssertEqual(value, "@robin.sketches")
        } else {
            XCTFail("not a handle")
        }
        XCTAssertEqual(ContactInputClassifier.classify("marco.makes", people: people).kind, "handle")
        var ada = people[3]
        ada.id = "ada"; ada.name = "Ada Lovelace"; ada.handle = "ada"
        let name = ContactInputClassifier.classify("Ada Lovelace", people: people + [ada])
        XCTAssertEqual(name.kind, "text")
        XCTAssertEqual(name.matches.first?.id, "ada")
        XCTAssertEqual(ContactInputClassifier.searchSocialHub("a", people: people), [])
        XCTAssertEqual(ContactInputClassifier.searchSocialHub("ZZZ-nobody", people: people), [])
        XCTAssertTrue(ContactInputClassifier.searchSocialHub("@lena", people: people).map(\.id).contains("lena"))
    }

    func testPhoneNumbersAreRecognised() {
        XCTAssertEqual(ContactInputClassifier.classify("+49 151 2345 6789", people: people),
                       .phone(value: "+49 151 2345 6789", phone: "+4915123456789", matches: []))
        if case .phone(_, let phone, _) = ContactInputClassifier.classify("0049 (151) 2345-6789", people: people) {
            XCTAssertEqual(phone, "+4915123456789")
        } else {
            XCTFail("not a phone")
        }
        XCTAssertEqual(ContactInputClassifier.classify("0151 2345678", people: people).kind, "handle")
        XCTAssertNil(ContactInputClassifier.phoneFrom("+12"))
        XCTAssertEqual(ContactInputClassifier.classify("   ", people: people), .empty)
        XCTAssertEqual(ContactInputClassifier.classify("Hello there, see you!", people: people).kind, "text")
    }

    func contact(_ id: String, _ addedAt: String, homeCities: [String] = [], place: MeetingPlace? = nil) -> SavedContact {
        SavedContact(id: id, name: id, accounts: [], addedAt: addedAt, homeCities: homeCities, meetingPlace: place)
    }

    func testContactsJoinCityGridsHomeFirstThenMetNewestFirst() {
        let contacts = [
            contact("met-old", "2026-11-01T10:00:00Z", place: MeetingPlace(name: "Café", city: "Berlin", source: "nearby")),
            contact("home-old", "2026-11-02T10:00:00Z", homeCities: ["Berlin, Germany"]),
            contact("met-new", "2026-11-20T10:00:00Z", place: MeetingPlace(name: "Park", city: "berlin", source: "search")),
            contact("home-new", "2026-11-19T10:00:00Z", homeCities: ["Lisbon, Portugal", "Berlin, Germany"]),
            contact("nowhere", "2026-11-18T10:00:00Z"),
        ]
        XCTAssertEqual(ContactBook.inCity(contacts, city: "Berlin").map(\.id), ["home-new", "home-old", "met-new", "met-old"])
        XCTAssertEqual(ContactBook.withoutCity(contacts).map(\.id), ["nowhere"])
        let card = ContactBook.person(contacts[3])
        XCTAssertEqual(card.id, "contact:home-new")
        XCTAssertTrue(card.connected)
        XCTAssertEqual(card.currentCity, "Lisbon")
        XCTAssertEqual(ContactBook.person(contacts[0]).tagline, "Met at Café")
    }

    func testContactPhotoReachesCardsAndMapPins() {
        let address = HomeAddress(label: "Torstraße 1, Berlin", street: "Torstraße 1", city: "Berlin", country: "Germany",
                                  latitude: 52.53, longitude: 13.40, source: "search")
        let withPhoto = SavedContact(id: "ana", name: "Ana Lopez", addedAt: "2026-11-20T10:00:00Z", photoId: "p1",
                                     homeCities: ["Berlin, Germany"], homeAddress: address, backgroundId: "b1")
        let without = SavedContact(id: "ben", name: "Ben", addedAt: "2026-11-19T10:00:00Z", homeCities: ["Berlin, Germany"])
        XCTAssertEqual(ContactBook.person(withPhoto).avatar, "contact-photo:p1")
        // The cover is the contact's own background photo (web contact-cards.ts), never the profile photo.
        XCTAssertEqual(ContactBook.person(withPhoto).cover, "contact-photo:b1")
        XCTAssertEqual(ContactBook.person(without).cover, "")
        XCTAssertEqual(ContactBook.person(without).avatar, "")
        XCTAssertEqual(PeopleDirectory.contactPerson(withPhoto).avatar, "contact-photo:p1")
        XCTAssertEqual(ContactBook.photoId(fromPath: "contact-photo:p1"), "p1")
        XCTAssertNil(ContactBook.photoId(fromPath: "/images/lena.jpg"))
        XCTAssertNil(AssetName.forWebPath("contact-photo:p1"))
        let pins = PeopleDirectory.mapPins([PeopleDirectory.contactPerson(withPhoto)], contacts: [withPhoto])
        XCTAssertEqual(pins.map(\.avatar), ["contact-photo:p1"])
    }

    func testSavingADraftCreatesThenUpdatesAContact() throws {
        var contacts: [SavedContact] = []
        var draft = ContactDraft()
        XCTAssertFalse(draft.canSave)
        draft.name = "  Robin  "
        draft.homeCities = ["Berlin, Germany", " "]
        draft.homeCityPoints = ["Berlin, Germany": GeoPoint(latitude: 52.52, longitude: 13.405), "Old, Gone": GeoPoint(latitude: 0, longitude: 0)]
        let parsed = try XCTUnwrap(ContactLinks.parse("https://t.me/durov"))
        draft.accounts = [parsed.linkedAccount(id: "a1", addedAt: "2026-11-22T10:00:00.000Z", via: "camera")]
        let saved = ContactBook.save(draft, in: &contacts, newId: "c1", now: "2026-11-22T10:00:00.000Z")
        XCTAssertEqual(saved.name, "Robin")
        XCTAssertEqual(saved.homeCities, ["Berlin, Germany"])
        XCTAssertEqual(saved.homeCityPoints?.keys.sorted(), ["Berlin, Germany"])
        XCTAssertEqual(contacts.map(\.id), ["c1"])
        var edit = ContactDraft(contact: saved)
        edit.name = ""
        ContactBook.save(edit, id: "c1", in: &contacts, now: "2026-11-23T10:00:00.000Z")
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(ContactBook.displayName(contacts[0]), "@durov")
        XCTAssertEqual(contacts[0].addedAt, "2026-11-22T10:00:00.000Z")
        XCTAssertEqual(ContactBook.initials("Robin Lee"), "RL")
        XCTAssertEqual(ContactBook.initials("@durov"), "DU")
        XCTAssertEqual(ContactBook.delete("c1", in: &contacts)?.id, "c1")
        XCTAssertTrue(contacts.isEmpty)
    }

    func testSVGPathsParseArcsAndCompactFlags() {
        let pin = SVGPath.parse("M16 43C16 43 3 27.6 3 16a13 13 0 0 1 26 0c0 11.6-13 27-13 27z")
        XCTAssertEqual(pin.first, .move(SVGPoint(16, 43)))
        XCTAssertEqual(pin.last, .close)
        XCTAssertGreaterThan(pin.count, 4)
        let compact = SVGPath.parse("M0 0a9.87 9.87 0 01-5.031-1.378l1 1z")
        XCTAssertEqual(compact.first, .move(SVGPoint(0, 0)))
        if case .cubic(_, _, let end)? = compact.dropFirst().first {
            XCTAssertEqual(end.x, -5.031, accuracy: 0.0001)
            XCTAssertEqual(end.y, -1.378, accuracy: 0.0001)
        } else {
            XCTFail("arc did not become a cubic")
        }
    }
}
