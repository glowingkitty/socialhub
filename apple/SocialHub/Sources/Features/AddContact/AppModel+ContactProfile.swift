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

    func openContactMessenger(_ href: String, contact: SavedContact?) async {
        if let contact, ContactInvite.canCopyInvite(for: contact), !guest.isLive || invitesAvailable {
            do {
                let link = try await guest.live?.contactInviteLink(contact.id) ?? ContactInvite.demoLink
                let copied = Pasteboard.copy(ContactInvite.copiedMessage(link: link))
                notify(copied ? L10n.Invites.copied : L10n.Invites.copyFailed)
            } catch {
                notify(CoreErrors.message(error, fallback: L10n.Invites.linkFailed))
            }
        }
        if !isContactInviteUITest { ContactLinkOpener.open(href) }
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
