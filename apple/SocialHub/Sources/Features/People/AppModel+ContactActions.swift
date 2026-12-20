// Contact actions from outside the app (iPhone, iPad and Mac): Spotlight's Message and Call,
// Siri and Shortcuts (ContactIntents.swift), the `socialhub://contact/<id>[/message]` deep link and
// the system's message suggestions (ContactDonations.swift). Calls go through `startCall`, so
// iPhone and iPad use the same CallKit flow as a call started in the chat.
//
// Web counterpart: none (system integrations are native-only).
import Foundation
import SocialHubKit

extension AppModel {
    func performContactAction(_ action: ContactShortcuts.Action) {
        Task { @MainActor in
            if guest.isLive, let live = guest.live {
                await live.start()
                guard live.isSignedIn else { return }
            }
            let id = action.personId
            if person(id) == nil, let saved = state.contacts.first(where: { $0.id == id }) {
                await performImportedContactAction(action, saved)
                return
            }
            guard !isBlocked(id), person(id) != nil else { return }
            switch action {
            case .open(let id):
                openContactProfile(id)
            case .message(let id):
                startChat(with: id)
            case .call(let id, let video):
                // App lock first: a call never starts behind the lock screen.
                if appLock.settings.enabled { startChat(with: id) } else { callContact(id, video: video) }
            }
        }
    }

    /// Revalidate the account and kind when executing a cached system action.
    func performIndexedContactAction(_ identifier: String, call: Bool) async throws {
        guard spotlightEnabled, !appLock.settings.enabled, ProtectedData.available, let live = guest.live else {
            throw CancellationError()
        }
        await live.start()
        guard guest.live === live, let account = live.status?.accountId, live.isSignedIn,
              let unscoped = SpotlightEntry.unscopedIdentifier(identifier, account: account),
              let route = SpotlightEntry.route(for: unscoped), route.kind.isContact else { throw CancellationError() }
        if spotlightSnapshot.entries[unscoped] == nil {
            if route.kind == .imported { await loadLiveContacts() }
            else { try? await live.refreshConnections() }
        }
        guard !Task.isCancelled, ContactActions.shared.model === self, spotlightEnabled,
              !appLock.settings.enabled, ProtectedData.available, guest.live === live, live.isSignedIn, live.status?.accountId == account,
              let entry = spotlightSnapshot.entries[unscoped] else { throw CancellationError() }
        if call {
            guard entry.canCallInSocialHub else { throw CancellationError() }
            callContact(entry.id, video: false)
        } else if !openSpotlightContact(entry) {
            throw CancellationError()
        }
    }

    @discardableResult
    func openSpotlightContact(_ entry: SpotlightEntry) -> Bool {
        if entry.kind == .contact {
            if let chat = directChat(with: entry.id) { openChat(chat.id) }
            else { startChat(with: entry.id) }
            return true
        }
        guard entry.kind == .imported,
              let contact = spotlightImportedContacts.first(where: { $0.id == entry.id }) else { return false }
        if let target = ContactReach.messageTarget(for: contact, order: messengerOrder(for: contact)) {
            ContactLinkOpener.open(target.href)
        } else {
            if section != .people { prepareSwitch(to: .people); select(.people) }
            show(.contact(contact.id))
        }
        return true
    }

    /// The contact's own order of messengers (the editable order stored in the contact's encrypted
    /// data by the profile). nil keeps the order the profile icons show. Single hook for that field.
    func messengerOrder(for contact: SavedContact) -> [String]? { contact.messengerOrder }

    /// A saved or imported contact (not on SocialHub). Message opens the leftmost messenger chat,
    /// exactly like tapping that icon on their profile (including the SocialHub invite copy that
    /// icon does); without a messenger, or for Open and Call, their saved profile opens.
    private func performImportedContactAction(_ action: ContactShortcuts.Action, _ contact: SavedContact) async {
        guard !appLock.settings.enabled else { return }
        if case .message = action,
           let target = ContactReach.messageTarget(for: contact, order: messengerOrder(for: contact)) {
            await openContactMessenger(target.href, contact: contact)
            return
        }
        if section != .people { prepareSwitch(to: .people); select(.people) }
        show(.contact(contact.id))
    }

    func openContactProfile(_ personId: String) {
        if section != .people { prepareSwitch(to: .people); select(.people) }
        show(.person(personId == guestMe.id ? "me" : personId))
    }

    /// The one-to-one chat with a contact (created when missing), opened, and a call started in it.
    func callContact(_ personId: String, video: Bool) {
        let media: CallMediaKind = video ? .video : .audio
        if let chat = directChat(with: personId) {
            openCallChat(chat.id)
            startCall(chat.id, media: media)
            return
        }
        if guest.isLive {
            guard let live = guest.live, personId.hasPrefix(LiveMirror.personPrefix) else { return }
            let account = live.status?.accountId
            Task { @MainActor in
                do {
                    let id = try await live.createChat(with: personId)
                    guard guest.live === live, live.status?.accountId == account, live.isSignedIn,
                          !appLock.settings.enabled, !isBlocked(personId) else { return }
                    mirrorLive()
                    openChat(id)
                    startCall(id, media: media)
                } catch {
                    notify(CoreErrors.message(error))
                }
            }
            return
        }
        guard let person = person(personId) else { return }
        let id = state.startChat(with: person)
        openChat(id)
        startCall(id, media: media)
    }

    func directChat(with personId: String) -> Conversation? {
        state.conversations.first { !GroupChats.isGroup($0) && $0.personIds == [personId] }
    }

    /// The system's suggestion to message someone (Spotlight, Siri, the share sheet's people row)
    /// opens that chat.
    func openSuggestedChat(_ chatId: String) {
        guard state.conversations.contains(where: { $0.id == chatId }) else { return }
        openChat(chatId)
    }

    /// Tells the system you messaged or called a contact, so it can suggest SocialHub for them
    /// (iPhone and iPad). Only connections in one-to-one chats, only while "Show SocialHub in
    /// Spotlight" is on and app lock is off; never the message text.
    func donateContactInteraction(chatId: String, call: CallMediaKind? = nil) {
        #if os(iOS)
        guard spotlightEnabled, !appLock.settings.enabled, !AppLockController.testing,
              guest.isLive, guest.live?.isSignedIn == true, let account = guest.live?.status?.accountId,
              let chat = state.conversations.first(where: { $0.id == chatId }), !GroupChats.isGroup(chat),
              let personId = chat.personIds.first, !isBlocked(personId),
              let person = person(personId), person.connected,
              let entry = SpotlightEntry.contact(id: person.id, name: person.name, privateName: person.privateName,
                                                 handle: person.handle,
                                                 thumbnail: ProfileImageStore.isPath(person.avatar) ? person.avatar : nil)
        else { return }
        ContactDonations.donate(entry, account: account, chatId: chatId, call: call)
        #endif
    }

    /// Groups and community channels you send in: the share sheet's people row can suggest them
    /// (same conditions as contacts; ContactDonations.donateGroup).
    func donateGroupInteraction(chatId: String) {
        #if os(iOS)
        guard spotlightEnabled, !appLock.settings.enabled, !AppLockController.testing,
              guest.isLive, guest.live?.isSignedIn == true,
              let chat = state.conversations.first(where: { $0.id == chatId }),
              GroupChats.isGroup(chat) || chat.community != nil else { return }
        ContactDonations.donateGroup(chatId: chatId, name: chat.title)
        #endif
    }
}
