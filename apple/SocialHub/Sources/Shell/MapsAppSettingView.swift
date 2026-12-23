// Settings → Appearance → "Default maps app": Google Maps (default) or Apple Maps, with their
// icons. Navigate lists the choice first; the event Live Activity's Navigate opens it directly.
// Stored in the sealed private settings (SocialHubKit `MapsApp`).
// Web counterpart: frontend/src/lib/components/MapsAppSetting.tsx, frontend/src/lib/maps-app.ts.
import SwiftUI
import SocialHubKit

struct MapsAppSettingView: View {
    @State private var selection: MapsApp = MapsApp.stored()

    var body: some View {
        // A row with the current app that opens both, with their icons (web MapsAppSetting.tsx).
        SettingsValueRow(icon: .map, label: L10n.Settings.mapsApp,
                         options: [SettingsChoice(MapsApp.google, .map, L10n.Chats.placeGoogleMaps, image: "map-googlemaps"),
                                   SettingsChoice(MapsApp.apple, .map, L10n.Chats.placeAppleMaps, image: "map-apple")],
                         selection: selection, identifier: "maps-app") { value in
            selection = value
            MapsApp.store(value)
        }
    }
}
