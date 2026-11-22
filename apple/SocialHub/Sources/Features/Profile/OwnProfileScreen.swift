// Your own profile: the `.profile` section (the shell hides the top bar and FABs). Same page
// as everyone else's profile, with "‹ People" at the top left and "Edit profile".
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (personId "me"), ProfilePage.css
import SwiftUI
import SocialHubKit

struct OwnProfileScreen: View {
    var body: some View { ProfilePage(personId: "me") }
}
