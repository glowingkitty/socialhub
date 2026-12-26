// Where an opened event or space is: the strip of the linked space, the map card, and the round button
// that leads there.
//
// Web counterparts: frontend/src/lib/components/OpenedItem.tsx (`SpaceStrip`, `MapCard`), NavigateAction.tsx (`round`)
import SwiftUI
import SocialHubKit

/// The space of an event: picture, name, distance and a piece of map. A tap opens the space.
struct OpenedSpaceStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let space: SpaceItem
    let fill: Color
    let soft: Color
    var maxWidth: CGFloat = 420
    let open: () -> Void

    private var mapped: Bool { space.latitude != nil || space.live != true }

    var body: some View {
        let distance = SpaceFacts.distance(space.distance)
        Button(action: open) {
            HStack(spacing: 0) {
                GatheringPicture(pictures: model.gatheringPictures(space)).frame(width: 92)
                VStack(alignment: .leading, spacing: 4) {
                    Text(space.title).font(RefinedText.bodyStrong).foregroundStyle(theme.ink).lineLimit(2)
                    if let distance { Text(distance).font(RefinedText.value).foregroundStyle(soft) }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                if mapped {
                    CommunityMap(kind: .space, places: model.mapPlaces([space]), selectedId: space.id, mode: .still)
                        .frame(width: 104)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: maxWidth)
            .frame(height: 92)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Events.viewTitle(title: space.title))
        .accessibilityValue(distance ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityIdentifier("event-space-card")
    }
}

/// Map, address and the round navigate button.
struct OpenedMapCard: View {
    @Environment(\.theme) private var theme
    let kind: GatheringKind
    /// None: the place has no point on the map.
    let places: [MapPlace]
    var name = ""
    var address = ""
    var distance: String? = nil
    /// Why there is no exact address ("The address is shown after sign-up").
    var hidden: String? = nil
    var query = ""
    var mapHeight: CGFloat = 170
    let fill: Color
    /// Where the button leads; none on the small card under a title.
    var destination: MapDestination? = nil
    var navigateIdentifier = ""

    var body: some View {
        VStack(spacing: 0) {
            if let place = places.first {
                CommunityMap(kind: kind, places: places, selectedId: place.id, mode: .still).frame(height: mapHeight)
            }
            HStack(spacing: 12) {
                words
                if let destination {
                    OpenedNavigateButton(place: destination, distance: distance, size: 44, identifier: navigateIdentifier)
                }
            }
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 14))
        }
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            line(name.isEmpty ? address : name).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
            if !name.isEmpty && !address.isEmpty && name != address { line(address) }
            if let distance { Text(distance) }
            if let hidden { Text(hidden).accessibilityIdentifier("address-hidden") }
        }
        .font(RefinedText.value)
        .foregroundStyle(theme.muted)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ text: String) -> Text {
        Text(SearchHighlight.text(text, query: query, theme: theme))
    }
}

/// Navigate: 60 points with the distance under the arrow, or 44 on a map card.
struct OpenedNavigateButton: View {
    @Environment(\.theme) private var theme
    let place: MapDestination
    var distance: String? = nil
    var size: CGFloat = RefinedTokens.actionButton
    let identifier: String
    @State private var choosing = false

    private var large: Bool { size > 44 }
    private var label: String {
        distance.map { L10n.Spaces.navigateAway(distance: $0) } ?? L10n.Spaces.navigate
    }

    var body: some View {
        Button { choosing = true } label: {
            VStack(spacing: 1) {
                RefinedIcon(.navigation, size: large ? (distance == nil ? 26 : 22) : 20, filled: true)
                if large, let distance {
                    Text(distance).font(.lexend(11, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 4)
            .foregroundStyle(theme.accent)
            .frame(width: size, height: size)
            .background(theme.accentSoft, in: Circle())
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .navigateSheet(isPresented: $choosing, place: place, distance: distance)
    }
}
