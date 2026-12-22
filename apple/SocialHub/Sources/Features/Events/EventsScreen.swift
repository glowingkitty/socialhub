// Events: the mini map of event places at the top ("A Table for Everyone" pins, count
// bubbles), the in-app notices (invited, changed, cancelled), then the events grouped by city
// ("Events nearby · Berlin"), by week (Upcoming) or A–Z. The map/list button expands the map to
// full screen; the + button opens the event composer; the filter button searches, sorts and
// keeps all events, the ones you're going to or the ones you're interested in. Signed-in
// accounts see the live core's events (refreshed when the screen appears). "Show all" under My
// upcoming events opens My events with the Upcoming / Past switch (past ones from this device's
// history, AppModel+EventHistory.swift).
//
// Web counterparts: frontend/src/lib/pages/EventsPage.tsx, EventsPage.css,
// frontend/src/lib/components/SectionOverview.tsx, CommunityMap.tsx, GatheringCard.tsx,
// FilterPanel.tsx, InterestFilter.tsx, ItemNotices.tsx, frontend/src/lib/list-groups.ts, frontend/src/lib/components/AppShell.tsx,
// frontend/src/lib/components/CardList.tsx, SectionHeader.tsx, SegmentedSwitch.tsx, frontend/src/lib/event-history.ts
import SwiftUI
import SocialHubKit

struct EventsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    /// Going only and the selected interests live in the model (the filter button counts them).
    private var goingOnly: Bool { model.onlyMine.contains(.events) }
    @State private var interestedOnly = false
    /// My events (from "Show all") and which half it shows.
    @State private var mine = false
    @State private var time: EventTimeScope = .upcoming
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
        /// Starred sessions (shown under "My upcoming events") and the server's search results.
        let sessions: [EventItem]
        let found: [EventItem]
    }

    private struct Derived {
        let groups: [ListGroup<EventItem>]
        /// Joined upcoming events in total (the section shows the next three until "Show all").
        let upcoming: Int
        let places: [MapPlace]
        let interestOptions: [String]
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
                            sessions: starred, found: searching ? model.searchedSessions : [])
        return cache.value(for: inputs) {
            let events = Gatherings.filterEvents(inputs.events, search: inputs.search, goingOnly: goingOnly,
                                                 interests: inputs.interests, hostName: { model.person($0)?.name })
                .filter { !interestedOnly || $0.rsvp?.mine == .interested }
                // Demo filler has no answers of yours: only under All events (web EventsPage).
                .filter { !(goingOnly || interestedOnly) || !model.isFiller(event: $0) }
            // Demo filler after every real group (web EventsPage `fillerGroups`).
            // "My upcoming events" tops the unfiltered tab, whatever city they are in.
            let unfiltered = inputs.locationFilter == nil && inputs.search.isEmpty && !inputs.goingOnly
                && !inputs.interestedOnly && inputs.interests.isEmpty
            let upcoming = unfiltered ? Joined.upcoming((events + inputs.sessions).filter { !model.isFiller(event: $0) }) : []
            let shown = Array(upcoming.prefix(Joined.upcomingShown))
            let mine = Set(shown.map(\.id))
            let nearby = events.filter { !mine.contains($0.id) }
            var groups = inputs.locationFilter?.eventGroups(events) ?? DemoFiller.trailing(nearby, isFiller: { model.isFiller(event: $0) }) { list, _ in
                // Nearby keeps this order inside each city: joined first, then by date.
                Gatherings.eventGroups(inputs.sort == .nearby ? Joined.joinedFirst(list) : list, sort: inputs.sort,
                                       grouper: model.grouper, here: inputs.here, pointOf: { model.point(of: $0) })
            }
            if !shown.isEmpty {
                groups.insert(ListGroup(key: "mine", heading: ListHeading(title: L10n.Events.myUpcoming), items: shown), at: 0)
            }
            // Sessions the server's search found (never on the map or in the plain lists).
            let listed = Set(groups.flatMap { $0.items.map(\.id) })
            let sessions = inputs.found.filter { !listed.contains($0.id) }
            if !sessions.isEmpty {
                groups.append(ListGroup(key: "sessions", heading: ListHeading(title: ConferenceText.sessions), items: sessions))
            }
            return Derived(groups: groups, upcoming: upcoming.count, places: model.mapPlaces(events),
                           interestOptions: Interests.options(inputs.events.map(\.interests), mine: inputs.mine))
        }
    }

    var body: some View {
        if mine {
            MyEventsView(time: $time) {
                animate(reduced, Motion.section(reduced:)) { mine = false }
            }
            .onAppear { model.refreshEvents() }
        } else {
            overview
        }
    }

    private var overview: some View {
        let list = derived
        return GatheringOverview(section: .events, kind: .event, places: list.places,
                          groups: makeGatheringGroups(list.groups, card: { model.gatheringCard($0) }).map { group in
                              guard group.id == "mine" else { return group }
                              var group = group
                              // "Show all (N)" opens My events (upcoming and past).
                              group.more = (L10n.Events.showAll(count: list.upcoming), {
                                  time = .upcoming
                                  animate(reduced, Motion.section(reduced:)) { mine = true }
                              })
                              return group
                          },
                          emptyText: GatheringEmpty.text(.event, search: model.searches[.events] ?? "",
                                                         filter: goingOnly ? .going : interestedOnly ? .interested : .all,
                                                         interests: model.sectionInterests[.events] ?? []),
                          filterLabels: (all: L10n.Events.allEvents, mine: L10n.Events.filterGoing),
                          onlyMine: model.onlyMineBinding(for: .events), sort: model.listSortBinding(for: .events),
                          interestOptions: list.interestOptions,
                          interests: model.interestsBinding(for: .events), interested: $interestedOnly,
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

/// My events ("Show all" under My upcoming events): back, heading, Upcoming / Past and the
/// cards, as many side by side as the width allows (web EventsPage `mineView`).
struct MyEventsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.reducedMotion) private var reduced
    @Binding var time: EventTimeScope
    let close: () -> Void

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Breadcrumb(title: L10n.Common.events, identifier: "my-events-back", action: close)
            SectionHeader(glyph: ActionGlyph.events, title: L10n.Events.myEvents)
                .padding(.top, 8)
            EventTimeSwitch(value: $time)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let events = model.myEvents(past: time == .past)
        let groups = events.isEmpty ? [] : [ListGroup(key: "my-events-\(time.rawValue)", items: events)]
        let results = GatheringResults(kind: .event, places: [], groups: makeGatheringGroups(groups, card: { model.gatheringCard($0) }),
                                       emptyText: time == .past ? L10n.Events.emptyPastOwn : L10n.Events.emptyUpcomingOwn,
                                       center: nil, large: metrics.wide, availableWidth: metrics.contentWidth,
                                       horizontalInset: metrics.split ? CollectionLayout.splitGutter : CollectionLayout.gutter,
                                       banner: AnyView(header),
                                       onSelect: { id in animate(reduced, Motion.page(reduced:)) { model.openEvent(id) } },
                                       onExpand: {})
        ScrollView {
            results.list(topInset: metrics.topInset, showMap: false)
                .padding(.bottom, metrics.bottomInset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("my-events")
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
                let text = ItemCopy.notice(notice.kind, title: title)
                HStack(spacing: 10) {
                    Text(text).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let event, notice.kind != .cancelled {
                        ItemButton(title: L10n.Events.noticeView, identifier: "notice-view-\(notice.id)") {
                            model.dismissNotices([notice.id])
                            model.openEvent(event.id)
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
