// Live mode contacts: the encrypted core journal is the only store (data-inventory F4, owner
// decision 28 Nov 2026). Nothing about a contact is written to the app's JSON files or to disk
// unencrypted. Live photos have a device-encrypted rendering cache for fast startup.
//
// Web counterparts: frontend/src/lib/backend/real.ts (contacts), contact-map.ts
import Foundation
import SocialHubKit

extension AppModel {
    /// Loads the contact book from the core (start, sign-in) and its photos into memory.
    func loadLiveContacts() async {
        guard let live = guest.live, live.status?.signedIn == true, let identity = live.status?.accountId else { return }
        liveContactsRevision += 1
        let revision = liveContactsRevision
        guard let contacts = try? await live.loadContacts(), liveContactsRevision == revision,
              guest.live === live, live.status?.signedIn == true, live.status?.accountId == identity else { return }
        spotlightContactsAccount = identity
        spotlightImportedContacts = Dictionary(contacts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        state.contacts = contacts
        _ = updateSpotlightIndex()
        let portraits = contacts.compactMap(\.photoId)
        let backgrounds = contacts.compactMap(\.backgroundId)
        let photos = portraits + backgrounds
        let missing = photos.filter { LiveContactMap.isCorePhoto($0) && !ContactPhotoStore.shared.has($0) }
        let cached = await LiveContactPhotoCache.shared.restore(missing)
        guard guest.live === live, live.status?.signedIn == true, live.status?.accountId == identity else { return }
        for (photo, data) in cached { ContactPhotoStore.shared.put(id: photo, data: data) }
        for photo in portraits where cached[photo] != nil {
            _ = await ContactPhotoThumbnails.shared.thumbnail(photo, pixels: ContactPhotoThumbnails.listPixels)
        }
        guard guest.live === live, live.status?.signedIn == true, live.status?.accountId == identity else { return }
        if !cached.isEmpty { contactPhotoRevision += 1 }
        _ = updateSpotlightIndex()
        await warmContactPhotos(portraits, portraits: true, live: live)
        _ = updateSpotlightIndex()
        await warmContactPhotos(backgrounds, portraits: false, live: live)
        if live.status?.signedIn == true, live.status?.accountId == identity, state.contacts == contacts {
            await LiveContactPhotoCache.shared.keep(Set(photos))
        }
    }

    /// Index a committed write from the core without waiting for a full book reload.
    func recordLiveContactForSpotlight(_ contact: SavedContact, account: String?) {
        guard let account, guest.live?.isSignedIn == true, guest.live?.status?.accountId == account else { return }
        liveContactsRevision += 1
        if spotlightContactsAccount != account {
            spotlightImportedContacts = [:]
            spotlightContactsAccount = account
        }
        spotlightImportedContacts[contact.id] = contact
        _ = updateSpotlightIndex()
    }

    private func warmContactPhotos(_ ids: [String], portraits: Bool, live: LiveSession) async {
        let identity = live.status?.accountId
        var filled = false
        for photo in ids {
            guard !Task.isCancelled, guest.live === live, live.status?.signedIn == true, live.status?.accountId == identity else { return }
            if LiveContactMap.isCorePhoto(photo), !ContactPhotoStore.shared.has(photo) {
                guard loadingContactPhotos.insert(photo).inserted else { continue }
                let data = try? await live.contactPhoto(photo)
                loadingContactPhotos.remove(photo)
                guard guest.live === live, live.status?.signedIn == true, live.status?.accountId == identity else { return }
                if let data {
                    ContactPhotoStore.shared.put(id: photo, data: data)
                    await LiveContactPhotoCache.shared.save(data, id: photo)
                    filled = true
                }
            }
            if portraits, ContactPhotoStore.shared.has(photo) {
                _ = await ContactPhotoThumbnails.shared.thumbnail(photo, pixels: ContactPhotoThumbnails.listPixels)
            }
        }
        if filled { contactPhotoRevision += 1 }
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
                let account = live.status?.accountId
                let stored = try await live.saveContact(draft, id: coreId, existing: existing, photo: newPhoto, removePhoto: removePhoto)
                guard guest.live === live, live.status?.accountId == account else { return }
                if let photo = stored.photoId, let bytes = newPhoto { ContactPhotoStore.shared.put(id: photo, data: bytes) }
                if let local = draft.photoId, !LiveContactMap.isCorePhoto(local), stored.photoId != nil {
                    ContactPhotoStore.shared.delete(local)
                }
                if let index = state.contacts.firstIndex(where: { $0.id == saved.id }) {
                    state.contacts[index] = stored
                }
                recordLiveContactForSpotlight(stored, account: account)
            } catch {
                notify(CoreErrors.message(error, fallback: L10n.AddContact.saveFailedDevice))
            }
        }
    }
}
