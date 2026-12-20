import SwiftUI
import SocialHubKit

// Share a public profile: the shared share sheet (Features/Common/ShareSheet.swift) with the
// short link to the PUBLIC profile, its QR code, Copy, the system share sheet and the recent
// chats. Never a key, private data or the in-person "we've met" QR token.
//
// Web counterparts: frontend/src/lib/components/ProfileShareSheet.tsx, ShareSheet.tsx,
// frontend/src/lib/profile-share.ts.
struct ProfileShareSheet: View {
    @Environment(AppModel.self) private var model
    let person: Person
    let close: () -> Void

    private var origin: String { model.guest.isLive ? ShareLinks.liveOrigin : ShareLinks.demoOrigin }
    private var longLink: String { PublicProfileShare.url(person.id, origin: origin) }
    private var first: String { ProfileInfo.firstName(person.name) }

    var body: some View {
        let chats = model.recentShareChats(audience: .everyone, authorId: nil, own: false)
            .filter { !($0.personIds.count == 1 && $0.personIds.first == person.id) }
        ShareSheet(heading: PublicProfileShare.title(first), kind: .profile, id: PublicProfileShare.shortLinkId(person.id),
                   fallbackLink: longLink, linkLabel: L10n.Profile.profileLinkLabel,
                   recipientLink: URL(string: longLink) ?? SharedPostLink.url(for: person.id), chats: chats,
                   note: PublicProfileShare.note(first), identifier: "profile-share", close: close)
    }
}
