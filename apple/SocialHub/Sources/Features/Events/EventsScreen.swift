// Events: the mini map of event places at the top ("A Table for Everyone" pins, count
// bubbles), the in-app notices (invited, changed, cancelled), then the events grouped by city
// ("Events nearby · Berlin"), by week (Upcoming) or A–Z. The map/list button expands the map to
// full screen; the + button opens the event composer; the filter button searches, sorts and
// keeps all events, the ones you're going to or the ones you're interested in. Signed-in
// accounts see the live core's events (refreshed when the screen appears).
//
// Web counterparts: frontend/src/lib/pages/EventsPage.tsx, EventsPage.css,
// frontend/src/lib/components/SectionOverview.tsx, CommunityMap.tsx, GatheringCard.tsx,
// FilterPanel.tsx, InterestFilter.tsx, ItemNotices.tsx, frontend/src/lib/list-groups.ts, frontend/src/lib/components/AppShell.tsx
import SwiftUI
import SocialHubKit

struct EventsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    /// Going only and the selected interests live in the model (the filter button counts them).
    private var goingOnly: Bool { model.onlyMine.contains(.events) }
    @State private var interestedOnly = false
    @State private var sort: ListSort = .nearby

    private var items: [EventItem] {
        Gatherings.filterEvents(model.catalogEvents, search: model.searches[.events] ?? "", goingOnly: goingOnly,
                         interests: model.sectionInterests[.events] ?? [], hostName: { model.person($0)?.name })
            .filter { !interestedOnly || $0.rsvp?.mine == .interested }
            // Demo filler has no answers of yours: only under All events (web EventsPage).
            .filter { !(goingOnly || interestedOnly) || !model.isFiller(event: $0) }
    }

    var body: some View {
        let events = items
        // Demo filler after every real group (web EventsPage `fillerGroups`).
        let groups = DemoFiller.trailing(events, isFiller: { model.isFiller(event: $0) }) { list, _ in
            Gatherings.eventGroups(list, sort: sort, grouper: model.grouper, here: model.here,
                                   pointOf: { model.point(of: $0) })
        }
        GatheringOverview(section: .events, kind: .event, places: model.mapPlaces(events),
                          groups: makeGatheringGroups(groups, card: { model.gatheringCard($0) }),
                          emptyText: GatheringEmpty.text(.event, search: model.searches[.events] ?? "",
                                                         filter: goingOnly ? .going : interestedOnly ? .interested : .all,
                                                         interests: model.sectionInterests[.events] ?? []),
                          filterLabels: (all: "All events", mine: "Going"),
                          onlyMine: model.onlyMineBinding(for: .events), sort: $sort,
                          interestOptions: Interests.options(model.catalogEvents.map(\.interests), mine: model.myInterestKeys),
                          interests: model.interestsBinding(for: .events), interested: $interestedOnly,
                          banner: model.itemNotices.isEmpty ? nil : AnyView(ItemNoticesView()))
            .onAppear {
                takePendingAdd()
                model.refreshEvents()
                model.loadItemNotices()
            }
            .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
            .task {
                // New invitations and changes also arrive while the page stays open (web: 30 s).
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    model.loadItemNotices()
                }
            }
    }

    private func takePendingAdd() {
        guard model.pendingAdd == .events else { return }
        model.pendingAdd = nil
        animate(reduced, Motion.small(reduced:)) { model.itemSheet = .event(nil) }
    }
}

/// In-app banners: you were invited, an event you answered changed or was cancelled.
struct ItemNoticesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 8) {
            ForEach(model.itemNotices.prefix(3)) { notice in
                let event = model.event(notice.postId)
                let title = event?.title ?? notice.title ?? "An event"
                let text = ItemCopy.notice(notice.kind, title: title)
                HStack(spacing: 10) {
                    Text(text).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let event, notice.kind != .cancelled {
                        ItemButton(title: "View", identifier: "notice-view-\(notice.id)") {
                            model.dismissNotices([notice.id])
                            model.openEvent(event.id)
                        }
                    }
                    Button { model.dismissNotices([notice.id]) } label: {
                        Text("×").font(.lexend(18)).foregroundStyle(theme.ink).frame(width: 36, height: 36)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Dismiss: \(text)")
                    .accessibilityIdentifier("notice-dismiss-\(notice.id)")
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(notice.kind == .cancelled ? theme.surfaceSoft : theme.accentSoft))
                .accessibilityElement(children: .contain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Event updates")
        .accessibilityIdentifier("item-notices")
    }
}
