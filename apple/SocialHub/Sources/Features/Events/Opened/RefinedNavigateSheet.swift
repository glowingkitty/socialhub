// "2.1 km to Neighbourhood Garden": the place on a map and the two maps apps, the default one first.
//
// Web counterparts: frontend/src/lib/components/NavigateAction.tsx (refined), NavigateAction.css
import SocialHubKit
import SwiftUI

struct RefinedNavigateSheet: View {
    @Environment(\.openURL) private var openURL
    let place: MapDestination
    let distance: String?
    let close: () -> Void

    private var title: String {
        distance.map { L10n.Spaces.distanceTo(distance: $0, name: place.name) } ?? place.name
    }
    private var note: String? {
        place.address.isEmpty || place.address == place.name ? nil : place.address
    }
    private var map: AnyView? {
        guard let latitude = place.latitude, let longitude = place.longitude else { return nil }
        // A little larger than its frame: the preview's own round corners stay outside.
        return AnyView(MapPreviewView(point: GeoPoint(latitude: latitude, longitude: longitude)).scaleEffect(1.12))
    }

    var body: some View {
        RefinedSheet(title: title, note: note, picture: map, pictureHeight: 190, tint: RefinedSheetArt.map.tint,
                     identifier: "navigate-sheet", close: close) {
            HStack(spacing: 10) {
                ForEach(Array(MapsApp.ordered(default: MapsApp.stored()).enumerated()), id: \.element) { index, app in
                    tile(app, first: index == 0)
                }
            }
        }
    }

    private func tile(_ app: MapsApp, first: Bool) -> some View {
        let apple = app == .apple
        return RefinedNavigateTile(icon: apple ? .map : .mapPinned,
                                   title: apple ? L10n.Chats.placeAppleMaps : L10n.Chats.placeGoogleMaps,
                                   first: first, identifier: apple ? "navigate-apple" : "navigate-google") {
            close()
            if apple { Directions.openApple(place, openURL: openURL) } else { Directions.openGoogle(place, openURL: openURL) }
        }
    }
}

private struct RefinedNavigateTile: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let icon: LucideIcon
    let title: String
    let first: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                RefinedIcon(icon, size: 30).foregroundStyle(first ? theme.inverse : theme.accent)
                Text(title).font(.lexend(15, .semibold)).foregroundStyle(first ? theme.inverse : theme.ink)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 18).padding(.bottom, 15).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(first ? theme.accent : field ?? theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(identifier)
    }
}
