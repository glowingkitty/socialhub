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
    /// Always empty in today's design, which has no control for it.
    private var narrowing: EventNarrowing { model.narrowing.events }
    @State private var allUpcoming = false
    private var sort: ListSort { model.listSort(for: .events) }

    /// Everything the list is computed from.
    private struct Inputs: Equatable {
        let events: [EventItem]
        let search: String
        let goingOnly: Bool
        let interestedOnly: Bool
        let interests: [String]
        let sort: ListSort
        let here: String
        let mine: Set<String>
        let locationFilter: MapLocationFilter?
        let allUpcoming: Bool
        /// Starred sessions (shown under "My upcoming events") and the server's search results.
        let sessions: [EventItem]
        let found: [EventItem]
        let narrowing: EventNarrowing
        /// Who goes, for "Friends are going".
        let familiar: [String: [String]]
    }

    private struct Derived {
        let groups: [ListGroup<EventItem>]
        /// Joined upcoming events in total (the section shows the next three until "Show all").
        let upcoming: Int
        let places: [MapPlace]
        let interestOptions: [String]
        /// How many events the filters leave.
        let count: Int
    }

    @State private var locationFilter: MapLocationFilter?
    @State private var cache = GatheringCache<Inputs, Derived>()

    private var derived: Derived {
        let events = model.catalogEvents
        let parents = Set(events.filter { $0.parentEventId == nil }.map(\.id))
        let topLevel = events.filter { item in item.parentEventId.map { !parents.contains($0) } ?? true }
        let starred = events.filter { $0.parentEventId != nil && ($0.going || $0.interested) }
        let searching = ConferenceViews.searchPath(model.searches[.events] ?? "") != nil
        let inputs = Inputs(events: topLevel, search: model.searches[.events] ?? "", goingOnly: goingOnly,
                            interestedOnly: interestedOnly, interests: model.sectionInterests[.events] ?? [], sort: sort,
                            here: model.here, mine: model.myInterestKeys, locationFilter: locationFilter,
                            allUpcoming: allUpcoming, sessions: starred,
                            found: searching && narrowing.count == 0 ? model.searchedSessions : [], narrowing: narrowing,
                            familiar: narrowing.friends ? familiar(topLevel) : [:])
        return cache.value(for: inputs) {
            let events = Gatherings.filterEvents(inputs.events, search: inputs.search, goingOnly: goingOnly,
                                                 interests: inputs.interests, hostName: { model.person($0)?.name })
                .filter { !interestedOnly || $0.rsvp?.mine == .interested }
                .filter { inputs.narrowing.count == 0 || model.passes($0, inputs.narrowing) }
                // Demo filler has no answers of yours: only under All events (web EventsPage).
                .filter { !(goingOnly || interestedOnly || inputs.narrowing.interested) || !model.isFiller(event: $0) }
            // Demo filler after every real group (web EventsPage `fillerGroups`).
            // "My upcoming events" tops the unfiltered tab, whatever city they are in.
            let unfiltered = inputs.locationFilter == nil && inputs.search.isEmpty && !inputs.goingOnly
                && !inputs.interestedOnly && inputs.interests.isEmpty && inputs.narrowing.count == 0
            let upcoming = unfiltered ? Joined.upcoming((events + inputs.sessions).filter { !model.isFiller(event: $0) }) : []
            let shown = inputs.allUpcoming ? upcoming : Array(upcoming.prefix(Joined.upcomingShown))
            let mine = Set(shown.map(\.id))
            let nearby = events.filter { !mine.contains($0.id) }
            var groups = inputs.locationFilter?.eventGroups(events) ?? DemoFiller.trailing(nearby, isFiller: { model.isFiller(event: $0) }) { list, _ in
                // Nearby keeps this order inside each city: joined first, then by date.
                Gatherings.eventGroups(inputs.sort == .nearby ? Joined.joinedFirst(list) : list, sort: inputs.sort,
                                       grouper: model.grouper, here: inputs.here, pointOf: { model.point(of: $0) })
            }
            if RefinedDesign.isOn {
                groups = Joined.refinedGroups(shown) + groups
            } else if !shown.isEmpty {
                groups.insert(ListGroup(key: "mine", heading: ListHeading(title: L10n.Events.myUpcoming), items: shown), at: 0)
            }
            // Sessions the server's search found (never on the map or in the plain lists).
            let listed = Set(groups.flatMap { $0.items.map(\.id) })
            let sessions = inputs.found.filter { !listed.contains($0.id) }
            if !sessions.isEmpty {
                groups.append(ListGroup(key: "sessions", heading: ListHeading(title: ConferenceText.sessions), items: sessions))
            }
            return Derived(groups: groups, upcoming: upcoming.count, places: model.mapPlaces(events),
                           interestOptions: Interests.options(inputs.events.map(\.interests), mine: inputs.mine),
                           count: inputs.locationFilter.map { filter in events.filter { filter.ids.contains($0.id) }.count } ?? events.count)
        }
    }

    private func familiar(_ events: [EventItem]) -> [String: [String]] {
        Dictionary(events.map { ($0.id, EventMarks.going($0, marks: model.peerEventMarks)) }, uniquingKeysWith: { first, _ in first })
    }

    private func closeFilters() { model.overlay = .none }

    /// The refined filter sheet; nil keeps today's panel.
    private func filters(_ list: Derived) -> (() -> AnyView)? {
        guard RefinedDesign.isOn else { return nil }
        @Bindable var model = model
        let state = model.gatheringFilters(.events, options: list.interestOptions, close: closeFilters)
        let sheet = EventFilterSheet(state: state, count: list.count, narrowing: $model.narrowing.events)
        return { AnyView(sheet) }
    }

    var body: some View {
        let list = derived
        // "Show all" stands under the last group of your own events.
        let lastMine = list.groups.last { ["mine", "interested"].contains($0.key) }?.key
        GatheringOverview(section: .events, kind: .event, places: list.places,
                          groups: makeGatheringGroups(list.groups, card: { model.gatheringCard($0) }).map { group in
                              guard group.id == lastMine, list.upcoming > Joined.upcomingShown else { return group }
                              var group = group
                              group.more = (allUpcoming ? L10n.Events.showFewer : L10n.Events.showAll(count: list.upcoming),
                                            { allUpcoming.toggle() })
                              return group
                          },
                          emptyText: GatheringEmpty.text(.event, search: model.searches[.events] ?? "",
                                                         filter: goingOnly ? .going : interestedOnly || narrowing.count > 0 ? .interested : .all,
                                                         interests: model.sectionInterests[.events] ?? []),
                          filterLabels: (all: L10n.Events.allEvents, mine: L10n.Events.filterGoing),
                          onlyMine: model.onlyMineBinding(for: .events), sort: model.listSortBinding(for: .events),
                          interestOptions: list.interestOptions,
                          interests: model.interestsBinding(for: .events), interested: $interestedOnly, filters: filters(list),
                          banner: model.itemNotices.isEmpty || locationFilter != nil ? nil : AnyView(ItemNoticesView()),
                          locationFilter: $locationFilter)
            .offlineBanner(model.offlineFeedNotice)
            .onAppear {
                takePendingAdd()
                model.refreshEvents()
                model.loadItemNotices()
            }
            .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
            // From two characters the events search also asks the server for sessions.
            .task(id: model.searches[.events] ?? "") { await model.searchSessions(model.searches[.events] ?? "") }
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
                let title = event?.title ?? notice.title ?? L10n.Events.noticeSomeEvent
                let text = ItemCopy.notice(notice.kind, title: title, count: notice.count)
                HStack(spacing: 10) {
                    Text(text).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let event, notice.kind != .cancelled {
                        ItemButton(title: L10n.Events.noticeView, identifier: "notice-view-\(notice.id)") {
                            model.dismissNotices([notice.id])
                            if notice.kind == .rush { model.openJoinRequests(event.id) } else { model.openEvent(event.id) }
                        }
                    }
                    Button { model.dismissNotices([notice.id]) } label: {
                        Text(verbatim: "×").font(.lexend(18)).foregroundStyle(theme.ink).frame(width: 36, height: 36)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Events.noticeDismiss(notice: text))
                    .accessibilityIdentifier("notice-dismiss-\(notice.id)")
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(notice.kind == .cancelled ? theme.surfaceSoft : theme.accentSoft))
                .accessibilityElement(children: .contain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Events.noticesLabel)
        .accessibilityIdentifier("item-notices")
    }
}
