// Private messengers ("Only visible to you"): add, change and remove every field, priority
// order, validation, Message/Invite priority on the private fields, and private records
// linked to a profile never showing as their own contact.
//
// Web counterparts: frontend/tests/unit/private-and-mutual.spec.ts
import XCTest
@testable import SocialHubKit

final class PrivateMessengersTests: XCTestCase {
    func testSignalFieldAcceptsItsShareLink() throws {
        let url = "https://signal.me/#eu/opaque-example"
        let saved = try XCTUnwrap(PrivateMessengers.with(ContactDraft(), .signal, url).draft)
        XCTAssertEqual(saved.accounts.first?.href, url)
        XCTAssertNotNil(PrivateMessengers.with(ContactDraft(), .signal, "https://t.me/robin_example").error)
    }
    /// Every Signal form Marco can paste or type saves as Signal (web private-and-mutual.spec.ts).
    func testEverySignalFormSavesAsSignal() throws {
        let hash = "Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g"
        func signal(_ text: String) throws -> LinkedAccount {
            try XCTUnwrap(ok(PrivateMessengers.with(ContactDraft(), .signal, text)).accounts.last)
        }
        for text in ["https://signal.me/#eu/\(hash)", "signal.me/#eu/\(hash)", "sgnl://signal.me/#eu/\(hash)",
                     "My Signal: https://signal.me/#eu/\(hash)"] {
            let account = try signal(text)
            XCTAssertEqual(account.platform, .signal, text)
            XCTAssertEqual(account.kind, "username-link", text)
            XCTAssertEqual(account.href, "https://signal.me/#eu/\(hash)", text)
        }
        XCTAssertEqual(try signal("name.01").handle, "name.01")
        XCTAssertEqual(try signal("+49 151 2345678").phone, "+491512345678")
        // A real mistake gets its own sentence, never "try again".
        XCTAssertTrue(PrivateMessengers.with(ContactDraft(), .signal, "robin").error?.contains("name.42") == true)
    }

    /// What the app stores holds only the keys the core accepts (`contact_model::validate_account`):
    /// a local `id` made every live save fail with `invalid_account` ("Couldn’t save. Try again.").
    func testStoredAccountsHoldOnlyTheKeysTheCoreAccepts() throws {
        let allowed: Set<String> = ["platform", "kind", "raw", "href", "label", "handle", "phone", "note", "added_at", "via"]
        var next = ContactDraft()
        for (field, text) in [(PrivateMessengers.Field.signal, "https://signal.me/#eu/abc"), (.signal, "name.01"),
                              (.whatsapp, "+49 151 2345678"), (.telegram, "@robin_example"), (.instagram, "@robin.example"),
                              (.bluesky, "@robin.bsky.social"), (.mastodon, "@robin@mastodon.social"),
                              (.other, "https://example.org/robin")] {
            next = try ok(PrivateMessengers.with(next, field, text))
        }
        let shared = PrivateProfile.sharedObject([:], with: next)
        let accounts = try XCTUnwrap(shared["accounts"].array)
        XCTAssertEqual(accounts.count, 8)
        for account in accounts {
            let keys = Set(try XCTUnwrap(account.object).keys)
            XCTAssertTrue(keys.isSubset(of: allowed), "\(keys.subtracting(allowed))")
            // Only the core's platforms (`links::PLATFORMS`): Bluesky and Mastodon go as `link`.
            XCTAssertTrue(["instagram", "whatsapp", "signal", "telegram", "link", "text"].contains(account["platform"].string ?? ""),
                          "\(account["platform"].string ?? "")")
        }
        // Read back, they are Bluesky and Mastodon again.
        let fields = PrivateProfile.ownEntries(shared).map(\.field)
        XCTAssertTrue(fields.contains(.bluesky))
        XCTAssertTrue(fields.contains(.mastodon))
        XCTAssertEqual(OwnAbout.errorText(CoreError("422: invalid_account")),
                       "That way to reach you can’t be saved. Check the username, number or link.")
    }

    func draft() -> ContactDraft {
        var value = ContactDraft()
        value.name = "Lena"
        value.email = ""
        value.accounts = [PrivateMessengers.profileLinkAccount("lena")]
        return value
    }

    func ok(_ outcome: PrivateMessengers.Outcome, file: StaticString = #filePath, line: UInt = #line) throws -> ContactDraft {
        if let error = outcome.error { XCTFail(error, file: file, line: line) }
        return try XCTUnwrap(outcome.draft, file: file, line: line)
    }

    func testAddChangeAndRemoveEveryFieldInPriorityOrderWithoutDuplicates() throws {
        var next = try ok(PrivateMessengers.with(draft(), .instagram, "@lena.draws"))
        next = try ok(PrivateMessengers.with(next, .telegram, "@lena_draws"))
        next = try ok(PrivateMessengers.with(next, .signal, "+49 151 5550101"))
        next = try ok(PrivateMessengers.with(next, .whatsapp, "+49 151 5550102"))
        next = try ok(PrivateMessengers.with(next, .phone, "+49 30 5550103"))
        next = try ok(PrivateMessengers.with(next, .email, "lena@example.org"))
        next = try ok(PrivateMessengers.with(next, .other, "https://example.org/lena"))
        next = try ok(PrivateMessengers.with(next, .signal, "+49 151 5550101"))
        let entries = PrivateMessengers.entries(next)
        XCTAssertEqual(entries.map(\.field), [.signal, .whatsapp, .telegram, .instagram, .other, .phone, .email])
        XCTAssertEqual(entries.first { $0.field == .signal }?.href, "https://signal.me/#p/+491515550101")
        XCTAssertFalse(entries.contains { $0.value == "SocialHub profile" })

        let signal = try XCTUnwrap(entries.first { $0.field == .signal })
        let changed = try ok(PrivateMessengers.with(next, .signal, "+49 151 5550199", replacing: signal.id))
        XCTAssertEqual(PrivateMessengers.entries(changed).filter { $0.field == .signal }.map(\.value), ["+491515550199"])
        let removed = PrivateMessengers.without(PrivateMessengers.without(changed, "email"), "phone")
        XCTAssertEqual(removed.email, "")
        XCTAssertEqual(removed.phone, "")
        XCTAssertTrue(PrivateMessengers.with(draft(), .email, "not-an-email").error?.contains("email") == true)
        XCTAssertTrue(PrivateMessengers.with(draft(), .whatsapp, "@nope").error?.contains("WhatsApp") == true)
        XCTAssertTrue(PrivateMessengers.with(draft(), .other, "plain words").error?.contains("https://") == true)
        XCTAssertEqual(PrivateMessengers.with(draft(), .phone, "  ").error, "Type a value first.")
    }

    func testMessageAndInviteUseThePrivateFieldsInTheMessengerPriority() throws {
        func contact(_ draft: ContactDraft) -> SavedContact {
            var contacts: [SavedContact] = []
            return ContactBook.save(draft, in: &contacts, newId: "r1", now: "2026-11-27T10:00:00.000Z")
        }
        var next = try ok(PrivateMessengers.with(draft(), .instagram, "@lena.draws"))
        next = try ok(PrivateMessengers.with(next, .whatsapp, "+49 151 5550102"))
        XCTAssertEqual(ContactInvite.messageTarget(contact(next))?.kind, .whatsapp)
        XCTAssertEqual(ContactInvite.messageTarget(contact(next))?.href, "https://wa.me/491515550102")
        XCTAssertEqual(ContactInvite.target(contact(next)).kind, .whatsapp)
        XCTAssertTrue(ContactInvite.target(contact(next)).prefilled)
        next = try ok(PrivateMessengers.with(next, .signal, "+49 151 5550101"))
        XCTAssertEqual(ContactInvite.messageTarget(contact(next))?.kind, .signal)
        XCTAssertEqual(ContactInvite.messageTarget(contact(next))?.href, "https://signal.me/#p/+491515550101")
        XCTAssertNil(ContactInvite.messageTarget(SavedContact(id: "x", name: "", accounts: [PrivateMessengers.profileLinkAccount("lena")])))
    }

    func testAPrivateRecordLinksToOneProfileAndNeverShowsAsItsOwnContact() {
        let record = SavedContact(id: "r1", name: "Lena", accounts: [PrivateMessengers.profileLinkAccount("lena")])
        let plain = SavedContact(id: "r2", name: "Robin")
        XCTAssertEqual(PrivateMessengers.record(for: "lena", in: [plain, record])?.id, "r1")
        XCTAssertNil(PrivateMessengers.record(for: "marco", in: [plain, record]))
        XCTAssertEqual(PrivateMessengers.ownContacts([plain, record]).map(\.id), ["r2"])
        let account = PrivateMessengers.profileLinkAccount("lena")
        XCTAssertEqual(account.platform, .text)
        XCTAssertEqual(account.kind, "socialhub-profile")
        XCTAssertEqual(account.raw, "lena")
    }

    func testEmailIsSavedAndKeptAndANewRecordLinksTheProfile() {
        var contacts: [SavedContact] = []
        var draft = PrivateMessengers.draft(record: nil, personId: "lena", name: "Lena Berg")
        XCTAssertEqual(draft.accounts.map(\.kind), ["socialhub-profile"])
        draft.email = "lena@example.org"
        let saved = ContactBook.save(draft, in: &contacts, newId: "r1")
        XCTAssertEqual(saved.email, "lena@example.org")
        var edit = ContactDraft(contact: saved)
        edit.email = nil
        XCTAssertEqual(ContactBook.save(edit, id: "r1", in: &contacts).email, "lena@example.org", "nil keeps the saved email")
        XCTAssertEqual(PrivateMessengers.draft(record: saved, personId: "lena", name: "").email, "lena@example.org")
    }

    func testPeopleListLeavesPrivateRecordsOut() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let record = SavedContact(id: "r1", name: "Lena", accounts: [PrivateMessengers.profileLinkAccount("lena")],
                                  addedAt: "2026-11-27T10:00:00Z", homeCities: ["Berlin"])
        let result = PeopleDirectory.build(available: fixtures.people, contacts: [record], me: fixtures.me, query: .init(),
                                           seed: "apple-reference", grouper: ListGrouper(knownCities: fixtures.knownCities))
        XCTAssertFalse(result.groups.flatMap(\.items).contains { $0.person.id == "contact:r1" })
    }
}
