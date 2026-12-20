// Model actions of the add-contact flow and saved contacts: save, delete, edit, connection
// requests, and leaving the full-screen flow.
//
// Web counterparts: frontend/src/lib/demo.ts (saveContact, deleteContact),
// frontend/src/lib/pages/AddContactPage.tsx (save, cancelForm, sendConnection),
// frontend/src/lib/components/AppShell.tsx (contact panel: edit/delete)
import SwiftUI
import SocialHubKit

extension AppModel {
    func savedContact(_ id: String) -> SavedContact? {
        state.contacts.first { $0.id == id }
    }

    /// Creates (id nil) or updates a contact on this device.
    @discardableResult
    /// Saves through the data boundary (`backend.contacts`, web `ContactsBackend.save`).
    func saveContact(_ draft: ContactDraft, id: String?) -> SavedContact {
        // A map place that clearly is a SocialHub space keeps that link (docs/specs/met-default.md).
        var draft = draft
        draft.meetingPlace = draft.meetingPlace.map(linkedMeetingPlace)
        if let id, let old = state.contacts.first(where: { $0.id == id })?.photoId, old != draft.photoId {
            ContactPhotoStore.shared.delete(old)
        }
        do {
            let existing = id.flatMap { savedContact($0) }
            let saved = try backend.contacts.save(draft, id: id)
            // Live mode: the encrypted core journal is the store (F4); the screen updates at once.
            if guest.live != nil { syncLiveContact(saved, draft: draft, existing: existing) }
            return saved
        } catch {
            // Fixtures cannot fail; keep the screen usable and say so if a future backend does.
            notify(L10n.AddContact.saveFailedDevice)
            var contacts = state.contacts
            return ContactBook.save(draft, id: id, in: &contacts)
        }
    }

    /// Imports into the local fixture book or the live encrypted device journal without syncing.
    func saveImportedContact(_ draft: ContactDraft, existing: SavedContact?, photo: Data?) async throws -> SavedContact {
        if let live = guest.live {
            if live.phase == .signedOut { try await live.ensureGuestIdentity(.contact) }
            let account = live.status?.accountId
            let saved = try await live.importLocalContact(draft, existing: existing, photo: photo)
            guard guest.live === live, live.status?.accountId == account else { return saved }
            if let id = saved.photoId, let photo { ContactPhotoStore.shared.put(id: id, data: photo) }
            if let index = state.contacts.firstIndex(where: { $0.id == saved.id }) {
                state.contacts[index] = saved
            } else {
                state.contacts.insert(saved, at: 0)
            }
            recordLiveContactForSpotlight(saved, account: account)
            return saved
        }
        var local = draft
        if let photo { local.photoId = ContactPhotoStore.shared.put(photo) }
        return try backend.contacts.save(local, id: existing?.id)
    }

    /// Removes through the data boundary (web `ContactsBackend.remove`).
    func deleteContact(_ id: String) {
        guard let removed = try? backend.contacts.remove(id) else { return }
        if let photo = removed.photoId { ContactPhotoStore.shared.delete(photo) }
        liveContactsRevision += 1
        spotlightImportedContacts.removeValue(forKey: id)
        _ = updateSpotlightIndex()
        if let live = guest.live {
            let account = live.status?.accountId
            Task {
                guard (try? await live.deleteContact(id)) != nil, guest.live === live,
                      live.status?.accountId == account else { return }
                liveContactsRevision += 1
                spotlightImportedContacts.removeValue(forKey: id)
                _ = updateSpotlightIndex()
            }
        }
    }

    /// A contact another saved contact already holds one of these accounts for (web `duplicate`).
    func duplicateContact(for draft: ContactDraft, editing: String?) -> SavedContact? {
        state.contacts.first { contact in
            contact.id != editing && (contact.accounts ?? []).contains { saved in
                draft.accounts.contains { ContactLinks.sameAccount(saved, $0) }
            }
        }
    }

    func requestConnection(with personId: String) {
        state.meetingRequests[personId] = L10n.AddContact.openedFromQrOrSearch
    }

    /// People nearby + saved people: everyone the username search looks through.
    var searchablePeople: [Person] { allPeople }

    /// "Edit contact": the add-contact screen opens on that contact's form.
    func editContact(_ id: String, reduced: Bool) {
        AddContactLaunch.shared.editId = id
        prepareSwitch(to: .addContact)
        DispatchQueue.main.async {
            animate(reduced, Motion.page(reduced:)) { self.select(.addContact) }
        }
    }

    /// "Close": back to People (an edit returns to the saved contact).
    func closeAddContact(reduced: Bool, showing contactId: String? = nil) {
        prepareSwitch(to: .people)
        DispatchQueue.main.async {
            animate(reduced, Motion.section(reduced:)) {
                self.select(.people)
                if let contactId { self.show(.contact(contactId)) }
            }
        }
    }

    /// After saving: People with the saved contact's profile, crossfading in (web motion hint
    /// "crossfade").
    func showSavedContact(_ id: String) {
        prepareSwitch(to: .people)
        DispatchQueue.main.async {
            withAnimation(Motion.fade) {
                self.select(.people)
                self.show(.contact(id))
            }
        }
    }

    /// A SocialHub person found by scan or search: their profile in People.
    func openPersonFromAddContact(_ id: String, reduced: Bool) {
        prepareSwitch(to: .people)
        DispatchQueue.main.async {
            animate(reduced, Motion.section(reduced:)) {
                self.select(.people)
                self.show(.person(id))
            }
        }
    }
}
