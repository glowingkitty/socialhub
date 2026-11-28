// Events: the mini map of event places at the top ("A Table for Everyone" pins, count
// bubbles), then the events grouped by city ("Events nearby · Berlin"), by week (Upcoming)
// or A–Z. The map/list button expands the map to full screen; the + button opens
// "Add event"; the filter button searches, sorts and keeps only events you are going to.
//
// Web counterparts: frontend/src/lib/pages/EventsPage.tsx, EventsPage.css,
// frontend/src/lib/components/SectionOverview.tsx, CommunityMap.tsx, GatheringCard.tsx,
// FilterPanel.tsx, InterestFilter.tsx, frontend/src/lib/list-groups.ts, frontend/src/lib/components/AppShell.tsx (add dialog)
import SwiftUI
import SocialHubKit

struct EventsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    /// Going/Saved only and the selected interests live in the model (the filter button counts them).
    private var goingOnly: Bool { model.onlyMine.contains(.events) }
    @State private var sort: ListSort = .nearby
    @State private var adding = false

    private var items: [EventItem] {
        Gatherings.filterEvents(model.state.events, search: model.searches[.events] ?? "", goingOnly: goingOnly,
                         interests: model.sectionInterests[.events] ?? [], hostName: { model.person($0)?.name })
    }

    var body: some View {
        let events = items
        let groups = Gatherings.eventGroups(events, sort: sort, grouper: model.grouper, here: model.here,
                                            pointOf: { model.point(of: $0) })
        ZStack {
            GatheringOverview(section: .events, kind: .event, places: model.mapPlaces(events),
                              groups: makeGatheringGroups(groups, card: { model.gatheringCard($0) }),
                              emptyText: goingOnly ? "You haven’t joined any matching events yet." : "No events match your search.",
                              filterLabels: (all: "All events", mine: "Going"),
                              onlyMine: model.onlyMineBinding(for: .events), sort: $sort,
                              interestOptions: Interests.options(model.state.events.map(\.interests), mine: model.myInterestKeys),
                              interests: model.interestsBinding(for: .events))
            if adding {
                AddGatheringModal(kind: .event, close: closeAdd)
                    .transition(.opacity)
                    .zIndex(5)
            }
        }
        .onAppear(perform: takePendingAdd)
        .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
    }

    private func takePendingAdd() {
        guard model.pendingAdd == .events else { return }
        model.pendingAdd = nil
        animate(reduced, Motion.small(reduced:)) { adding = true }
    }

    private func closeAdd() {
        animate(reduced, Motion.small(reduced:)) { adding = false }
    }
}
