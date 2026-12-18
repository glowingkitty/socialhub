// Device-only source for SignalImportView.swift. Web counterpart: SignalImport.tsx source workflow.
import Contacts
import SocialHubKit
import Foundation

enum DeviceContactImport {
    static func read() async throws -> ContactImportResult {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest"), arguments.contains("-SHDeviceContactsFixture") {
            let contacts = [
                ImportedContact(id: "fixture-juniper", name: "Juniper Vale", phones: ["+12025550101"],
                                emails: ["juniper@example.test"], photo: nil),
                ImportedContact(id: "fixture-iona", name: "Iona Fable", phones: ["+12025550103"],
                                emails: [], photo: nil),
            ]
            return ContactImportResult(contacts: contacts, counts: .init(contacts: contacts.count))
        }
        #endif
        let store = CNContactStore()
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .notDetermined {
            _ = try? await store.requestAccess(for: .contacts)
        }
        let current = CNContactStore.authorizationStatus(for: .contacts)
        var allowed = current == .authorized
        #if os(iOS)
        if #available(iOS 18.0, *), current == .limited { allowed = true }
        #endif
        guard allowed else {
            throw ContactImportError(text: "Allow Contacts access for SocialHub in Settings, then try again.")
        }
        let keys: [CNKeyDescriptor] = [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactThumbnailImageDataKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .userDefault
        var contacts: [ImportedContact] = []
        try store.enumerateContacts(with: request) { contact, stop in
            if Task.isCancelled { stop.pointee = true; return }
            let phones = contact.phoneNumbers.map { $0.value.stringValue }.filter { !$0.isEmpty }
            let emails = contact.emailAddresses.map { $0.value as String }.filter { !$0.isEmpty }
            let fullName = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
            let name = [fullName, contact.organizationName, phones.first ?? "", emails.first ?? ""]
                .first { !$0.isEmpty }
            guard let name else { return }
            contacts.append(ImportedContact(id: contact.identifier, name: name, phones: phones,
                                            emails: emails, photo: contact.thumbnailImageData,
                                            birthday: birthday(of: contact)))
        }
        try Task.checkCancellation()
        return ContactImportResult(contacts: contacts, counts: .init(contacts: contacts.count))
    }

    /// Day and month from the contact card (the year only when the card has a real one; Contacts
    /// leaves it out for "no year"). Read locally, never uploaded on its own.
    static func birthday(of contact: CNContact) -> BirthdayDay? {
        guard let parts = contact.birthday, let m = parts.month, let d = parts.day else { return nil }
        let year = parts.year.flatMap { $0 >= 1900 ? $0 : nil }
        let day = BirthdayDay(m: m, d: d, y: year)
        if Birthdays.valid(day) { return day }
        return Birthdays.valid(BirthdayDay(m: m, d: d)) ? BirthdayDay(m: m, d: d) : nil
    }
}
