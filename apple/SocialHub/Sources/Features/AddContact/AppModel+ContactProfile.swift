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
            notify("No messenger or phone number saved for this contact.")
        }
    }

    /// "Invite": the same messenger priority (web `sendInvite(inviteTarget(…))`).
    func contactInvite(_ id: String) {
        guard let contact = savedContact(id) else { return }
        if let live = guest.live {
            guard live.isSignedIn else {
                guest.signupTab = "Sign up"
                guest.signupOpen = true
                return
            }
            Task {
                do { sendContactInvite(contact, link: try await live.contactInviteLink(id)) }
                catch { notify(CoreErrors.message(error, fallback: "Couldn’t create this invite link. Try again.")) }
            }
        } else {
            sendContactInvite(contact, link: ContactInvite.demoLink)
        }
    }

    private func sendContactInvite(_ contact: SavedContact, link: String) {
        let first = ProfileInfo.firstName(ContactBook.displayName(contact))
        let target = ContactInvite.target(contact, firstName: first, link: link)
        if target.prefilled, let href = target.href {
            ContactLinkOpener.open(href)
            return
        }
        if let href = target.href {
            // Copy first, then open the chat/profile link.
            Pasteboard.copy(target.copyText)
            notify(ContactInvite.copiedToast)
            ContactLinkOpener.open(href)
            return
        }
        if ContactLinkOpener.share(text: target.message, link: link) { return }
        Pasteboard.copy(target.copyText)
        notify(ContactInvite.copiedToast)
    }
}

/// Opens links in the system app that owns them, and the system share sheet.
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

    /// The share sheet with the invite text and link (web `navigator.share`); false where
    /// none can be shown, so the caller copies instead.
    static func share(text: String, link: String) -> Bool {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first
        guard var top = window?.rootViewController else { return false }
        while let presented = top.presentedViewController { top = presented }
        var items: [Any] = [text]
        if let url = URL(string: link) { items.append(url) }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
        return true
        #else
        return false
        #endif
    }
}
