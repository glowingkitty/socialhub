// Saved-contact profile actions. Web counterparts: ProfilePage.tsx, PrivateMessengers.tsx and invite.ts.
import SwiftUI
import SocialHubKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

extension AppModel {
    /// Met ↔ Close friend for a saved contact (web `setRelation` with `contact`).
    func contactSetRelation(_ id: String, _ relation: ProfileRelation) {
        guard let index = state.contacts.firstIndex(where: { $0.id == id }) else { return }
        state.contacts[index].closeFriend = relation == .closeFriend
    }

    /// "Message": opens the contact's preferred messenger directly (web `messageTarget`).
    func contactMessage(_ id: String, reduced: Bool) {
        guard let contact = savedContact(id) else { return }
        if let scan = waitingScan(of: contact) {
            animate(reduced, Motion.page(reduced:)) { openScanChat(scan) }
            return
        }
        if let peer = contact.accounts?.first(where: { $0.kind == "socialhub-profile" || $0.kind == "socialhub-peer" })?.raw {
            if let person = state.people.first(where: { $0.id == peer && $0.connected }) {
                messagePerson(person, reduced: reduced)
            } else {
                notify(L10n.Profile.chatAfterAccept)
            }
            return
        }
        if let target = ContactInvite.messageTarget(contact) {
            ContactLinkOpener.open(target.href)
        } else {
            notify(L10n.People.noMessengerForContact)
        }
    }

    /// Message only opens the chat: nothing is copied, no invite text is added.
    func openContactMessenger(_ href: String, contact: SavedContact?) async {
        if !isContactInviteUITest { ContactLinkOpener.open(href) }
    }

    /// Contacts not on SocialHub that can be invited (the Invite button and the empty tab states).
    func canInviteContact(_ contact: SavedContact) -> Bool {
        ContactInvite.canCopyInvite(for: contact) && (!guest.isLive || invitesAvailable)
    }

    /// Invite: the first way to reach them in the owner's order, with the invite text (and the
    /// one-time link) filled in where that messenger's link takes text (WhatsApp, SMS, email);
    /// otherwise the text is copied and the person is told to paste it in the chat.
    func inviteContact(_ contact: SavedContact) async {
        do {
            let link = try await guest.live?.contactInviteLink(contact.id) ?? ContactInvite.demoLink
            let text = ContactInvite.copiedMessage(link: link)
            guard let target = ContactInvite.messageTarget(contact) else {
                notify(Pasteboard.copy(text) ? L10n.Invites.copied : L10n.Invites.copyFailed)
                return
            }
            let url = ContactInvite.inviteURL(for: target, text: text)
            if !url.prefilled { notify(Pasteboard.copy(text) ? L10n.Invites.copied : L10n.Invites.copyFailed) }
            if !isContactInviteUITest { ContactLinkOpener.open(url.href) }
        } catch {
            notify(CoreErrors.message(error, fallback: L10n.Invites.linkFailed))
        }
    }

    func revokeImportedContactInvite(_ id: String) async {
        guard let live = guest.live else { return }
        do {
            try await live.revokeContactInvites(forContact: id)
            notify(L10n.Invites.revoked)
        } catch {
            notify(CoreErrors.message(error, fallback: L10n.Invites.revokeFailed))
        }
    }

    private var isContactInviteUITest: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHUITest") && arguments.contains("-SHContactInviteMessenger")
    }
}

/// Opens links in the system app that owns them.
@MainActor
enum ContactLinkOpener {
    static func open(_ href: String) {
        guard let url = URL(string: href) else { return }
        #if os(iOS)
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        #elseif os(macOS)
        NSWorkspace.shared.open(url)
        #endif
    }

}
