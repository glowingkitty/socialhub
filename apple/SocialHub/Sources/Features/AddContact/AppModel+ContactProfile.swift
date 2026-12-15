// Saved-contact profile actions: Message (their preferred messenger: Signal → WhatsApp →
// Telegram → Instagram → other link → SMS), Invite to SocialHub (prefilled link, or copy +
// toast + open, or the share sheet) and Met ↔ Close friend. Links open in the system
// (UIApplication on iOS, NSWorkspace on macOS); the share sheet is OS-owned UI.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (message, invite, setRelation for
// `contact`), frontend/src/lib/invite.ts (messageTarget, inviteTarget, sendInvite,
// browserInviteEnvironment, INVITE_COPIED)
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
    func contactMessage(_ id: String) {
        guard let contact = savedContact(id) else { return }
        if let target = ContactInvite.messageTarget(contact) {
            ContactLinkOpener.open(target.href)
        } else {
            notify(L10n.People.noMessengerForContact)
        }
    }

    /// Open the channel chooser for this saved contact.
    func contactInvite(_ id: String) {
        guard savedContact(id) != nil else { return }
        if let live = guest.live, !live.isSignedIn {
            guest.signupTab = "Sign up" // i18n-ignore: tab id
            guest.signupOpen = true
            return
        }
        contactInviteID = id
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
