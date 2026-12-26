// "You met here in June 2025, Neighbourhood Garden" at the start of a chat: a small map of the place,
// and the round button that shows the way.
//
// Web counterparts: frontend/src/lib/components/ChatStart.tsx (refined), MetCard.tsx, MetCard.css
import SocialHubKit
import SwiftUI

struct RefinedChatMet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let meeting: MeetingPlace
    /// The place can be changed on their profile.
    let openProfile: () -> Void

    private var city: String { meeting.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    private var place: String {
        let name = meeting.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? city : name
    }
    private var point: GeoPoint? {
        guard let latitude = meeting.latitude, let longitude = meeting.longitude else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }
    private var when: String {
        guard let when = MeetingDate.when(meeting.date) else { return L10n.People.metHere }
        return when.relative ? L10n.People.metHereWhen(when: when.text) : L10n.People.metHereIn(when: when.text)
    }

    var body: some View {
        if !place.isEmpty {
            VStack(spacing: 4) {
                HStack(spacing: 10) {
                    card
                    if let point { navigate(point) }
                }
                // The place is an event or space on SocialHub: its page (docs/specs/met-default.md).
                if let target = model.metTarget(meeting) {
                    TextLink(title: L10n.Places.metOpen(place: place), size: 13) { model.openMetTarget(target) }
                        .accessibilityIdentifier("chat-start-open-met")
                }
            }
        }
    }

    private func navigate(_ point: GeoPoint) -> some View {
        let destination = MapDestination(name: place, address: city, latitude: point.latitude, longitude: point.longitude)
        return OpenedNavigateButton(place: destination, size: 44, identifier: "chat-start-map")
    }

    private var card: some View {
        Button(action: openProfile) {
            HStack(spacing: 12) {
                picture
                VStack(alignment: .leading, spacing: 0) {
                    Text(when).font(RefinedText.small).foregroundStyle(theme.muted)
                    Text(place).font(.lexend(15, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RefinedIcon(.pencil, size: 18).foregroundStyle(theme.accent)
            }
            .padding(6)
            .padding(.trailing, 10)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityHint(L10n.People.metHereChange)
        .accessibilityIdentifier("chat-start-met")
    }

    private var picture: some View {
        ZStack {
            theme.refined?.map ?? theme.surfaceStrong
            if let point {
                // Drawn at twice the size, so that the pin and the streets stay small.
                MapPreviewView(point: point, small: true, span: 600)
                    .frame(width: 104)
                    .scaleEffect(0.5)
                    .allowsHitTesting(false)
            } else {
                RefinedIcon(.mapPin, size: 22).foregroundStyle(theme.accent)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityHidden(true)
    }
}
