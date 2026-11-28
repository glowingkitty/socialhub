// Event detail: photo, title, "Christopher and 2 others are going", the Join/Leave toggle,
// date and time, description, "Where we’re meeting" (venue opens the space), a still map
// (tap opens Maps) and "People you know who are going". Phone: full screen under the top
// bar; large screens: inside the context pane.
//
// Web counterparts: frontend/src/lib/pages/EventsPage.tsx (selected / panel-only), EventsPage.css, frontend/src/lib/components/InterestChips.tsx,
// frontend/src/lib/components/CommunityMap.tsx (single place), frontend/src/lib/demo.ts (toggleGoing)
import SwiftUI
import SocialHubKit

struct EventDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let eventId: String

    private var query: String {
        if case .person(let id)? = model.currentRoutes.dropLast().last {
            return model.profileViews[id]?.eventsSearch ?? ""
        }
        return model.searches[.events] ?? ""
    }

    var body: some View {
        GatheringDetailPage(identifier: "event-detail") {
            if let event = model.event(eventId) {
                content(event)
            } else {
                GatheringMissing(text: "This event is no longer in the demo.")
            }
        }
    }

    private func content(_ event: EventItem) -> some View {
        VStack(spacing: 0) {
            GatheringHero(image: event.image, title: event.title, placeholderKey: "event/\(event.id)")
            if GuestPreviewLabel.enabled, model.fixtures.events.contains(where: { $0.id == event.id }) {
                GuestPreviewLabel()
            }
            Text(SearchHighlight.text(event.title, query: query, theme: theme))
                .font(.lexend(24, .bold))
                .lineSpacing(0)
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 11.2)
                .padding(.vertical, 16)
                .accessibilityAddTraits(.isHeader)
            FamiliarRow(personIds: event.attendees,
                        text: Gatherings.detailLabel(kind: .event, names: model.names(event.attendees), going: event.going))
                .padding(.top, 4.8)
                .padding(.bottom, 27.2)
            joinButton(event)
                .padding(.bottom, 25.6)
            Text("\(event.date) \(event.time)")
                .font(.lexend(20, .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
                .padding(.bottom, 24)
            information(event)
        }
    }

    private func joinButton(_ event: EventItem) -> some View {
        Button {
            model.toggleGoing(event.id)
        } label: {
            Text(event.going ? "Going · Leave event" : "Join event")
                .font(.lexend(16, .bold))
                .foregroundStyle(event.going ? theme.inverse : theme.accent)
                .frame(maxWidth: 250, minHeight: 60)
                .background(Capsule().fill(event.going ? theme.accent : theme.accentSoft))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(event.going ? "Going · Leave event" : "Join event")
        .accessibilityAddTraits(event.going ? .isSelected : [])
        .accessibilityIdentifier("event-going")
    }

    private func information(_ event: EventItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(SearchHighlight.text(event.description, query: query, theme: theme))
                .font(.lexend(16))
                .lineSpacing(4.8)
                .padding(.vertical, 2.4) // half of the web's 24.8pt line height above and below
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Its curated interest tags; yours are highlighted (compared on this device).
            InterestChipsView(items: (event.interests ?? []).map { VisibleInterest(key: $0, isPrivate: false) },
                              mine: model.myInterestKeys)
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hosts = [event.host, event.hostId.flatMap { model.person($0)?.name }].compactMap { $0 }
                ForEach(Array(Set(hosts)).sorted().filter { SearchText.matches(query, $0) }, id: \.self) { host in
                    Text(SearchHighlight.text(host, query: query, theme: theme))
                        .font(.lexend(16)).foregroundStyle(theme.ink)
                }
            }
            GatheringInfoBox {
                GatheringInfoLine(text: "Where we’re meeting", paragraph: false)
                Button {
                    model.openVenue(event.spaceId, reduced: reduced)
                } label: {
                    // U+FE0E keeps the arrow a text glyph (iOS would draw the emoji).
                    Text(SearchHighlight.text("\(event.venue) \u{2197}\u{FE0E}", query: query, theme: theme))
                        .font(.lexend(16, .bold))
                        .underline(true)
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityHint("Opens the space")
                .accessibilityIdentifier("venue-link")
                GatheringInfoLine(text: event.address, query: query)
            }
            CommunityMap(kind: .event, places: model.mapPlaces([event]), selectedId: event.id, mode: .still)
                .frame(height: CommunityMap.miniHeight)
            FamiliarPeople(title: "People you know who are going", personIds: event.attendees,
                           empty: "No familiar faces have joined yet.")
        }
    }
}
