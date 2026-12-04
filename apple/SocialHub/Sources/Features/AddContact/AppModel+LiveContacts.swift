// Live mode contacts: the encrypted core journal is the only store (data-inventory F4, owner
// decision 28 Nov 2026). Nothing about a contact is written to the app's JSON files or to disk
// unencrypted; photos are held in memory and stored inside the journal by the core.
//
// Web counterparts: frontend/src/lib/backend/real.ts (contacts), contact-map.ts
import Foundation
import SocialHubKit

extension AppModel {
    /// Loads the contact book from the core (start, sign-in) and its photos into memory.
    func loadLiveContacts() async {
        guard let live = guest.live, live.status?.signedIn == true else { return }
        guard let contacts = try? await live.loadContacts() else { return }
        guard guest.live === live, live.status?.signedIn == true else { return }
        state.contacts = contacts
        for photo in contacts.flatMap({ [$0.photoId, $0.backgroundId].compactMap { $0 } }) {
            guard LiveContactMap.isCorePhoto(photo), !ContactPhotoStore.shared.has(photo) else { continue }
            if let data = try? await live.contactPhoto(photo) { ContactPhotoStore.shared.put(id: photo, data: data) }
        }
    }

    /// Writes a contact saved on screen into the core, then swaps in the core's id and photo id.
    func syncLiveContact(_ saved: SavedContact, draft: ContactDraft, existing: SavedContact?) {
        guard let live = guest.live else { return }
        let newPhoto = draft.photoId.flatMap { LiveContactMap.isCorePhoto($0) ? nil : ContactPhotoStore.shared.data($0) }
        let removePhoto = existing?.photoId != nil && draft.photoId == nil
        let coreId = existing.flatMap { LiveContactMap.isCorePhoto($0.photoId) || $0.addedAt != nil ? $0.id : nil }
        Task {
            do {
                try await live.ensureGuestIdentity(.contact)
                let stored = try await live.saveContact(draft, id: coreId, existing: existing, photo: newPhoto, removePhoto: removePhoto)
                if let photo = stored.photoId, let bytes = newPhoto { ContactPhotoStore.shared.put(id: photo, data: bytes) }
                if let local = draft.photoId, !LiveContactMap.isCorePhoto(local), stored.photoId != nil {
                    ContactPhotoStore.shared.delete(local)
                }
                if let index = state.contacts.firstIndex(where: { $0.id == saved.id }) {
                    state.contacts[index] = stored
                }
            } catch {
                notify(CoreErrors.message(error, fallback: "Couldn’t save this contact on this device."))
            }
        }
    }
}
