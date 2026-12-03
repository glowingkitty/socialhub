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
