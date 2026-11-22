// Someone else's profile as the `.person(id)` detail page (phones: under the top bar with the
// "‹ People" breadcrumb pill; large screens: in the context pane).
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx, ProfilePage.css,
// frontend/src/lib/components/ProfileHeader.tsx
import SwiftUI
import SocialHubKit

struct PersonProfileScreen: View {
    let personId: String
    var body: some View { ProfilePage(personId: personId) }
}
