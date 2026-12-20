// Settings → Appearance → "Default maps app": Google Maps (default) or Apple Maps, with their
// icons. Navigate lists the choice first; the event Live Activity's Navigate opens it directly.
// Stored in the sealed private settings (SocialHubKit `MapsApp`).
// Web counterpart: frontend/src/lib/components/MapsAppSetting.tsx, frontend/src/lib/maps-app.ts.
import SwiftUI
import SocialHubKit

struct MapsAppSettingView: View {
    @Environment(\.theme) private var theme
    @State private var selection: MapsApp = MapsApp.stored()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChoiceRow(title: L10n.Settings.mapsApp,
                      options: [(MapsApp.google, L10n.Chats.placeGoogleMaps), (MapsApp.apple, L10n.Chats.placeAppleMaps)],
                      selection: $selection, identifier: "maps-app",
                      icons: [.google: "map-googlemaps", .apple: "map-apple"])
            Text(L10n.Settings.mapsAppHint).font(.lexend(12)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: selection) { _, value in MapsApp.store(value) }
    }
}
