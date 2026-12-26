// The filter sheets of Events and Spaces in the refined design: when or type, tags, distance and the
// switches; all tags and the sort order are pages of the same sheet. The Events tab of a profile shows the
// same sheet with a search field and the sort order as a row of choices.
//
// Web counterpart: frontend/src/lib/components/GatheringFilterSheet.tsx
import SwiftUI
import SocialHubKit

struct GatheringNarrowing: Equatable {
    var events = EventNarrowing()
    var spaces = SpaceNarrowing()
}

/// What both sheets work on: a section's own filters, or those of one profile.
@MainActor
struct GatheringFilterState {
    let label: String
    var searchLabel = ""
    /// The sections' own search stands here too until there is a search page: a phone has no other one.
    let search: Binding<String>
    /// On a profile the sort order is a row of choices below the search.
    var profile = false
    var sort: Binding<ListSort>? = nil
    var sorts: [SortOption] = []
    let mine: Binding<Bool>
    let interests: Binding<[String]>
    let options: [String]
    let reset: () -> Void
    let close: () -> Void
}

extension AppModel {
    func gatheringFilters(_ section: AppSection, options: [String], close: @escaping () -> Void) -> GatheringFilterState {
        GatheringFilterState(label: section == .events ? L10n.Shell.filterEvents : L10n.Shell.filterSpaces,
                             searchLabel: section == .events ? L10n.Shell.searchEvents : L10n.Shell.searchSpaces,
                             search: searchBinding(for: section),
                             sort: listSortBinding(for: section), sorts: Sorts.options(for: section == .events ? .events : .spaces),
                             mine: onlyMineBinding(for: section), interests: interestsBinding(for: section), options: options,
                             reset: {
                                 self.searches[section] = nil
                                 self.setListSort(.nearby, for: section)
                                 self.resetSectionFilters(section)
                             }, close: close)
    }
}

struct EventFilterSheet: View {
    let state: GatheringFilterState
    let count: Int
    @Binding var narrowing: EventNarrowing
    @State private var page: GatheringFilterPage?

    var body: some View {
        GatheringFilterFrame(state: state, showLabel: L10n.Events.showEvents(count: count), page: $page) {
            RefinedFilterRow(icon: .calendarDays, title: L10n.Events.when) {
                RefinedChoicePills(label: L10n.Events.when, choices: whens, selections: when)
            }
            GatheringTagsRow(state: state) { page = .tags }
            GatheringDistanceRow(distance: $narrowing.distance)
            RefinedFormGroup {
                RefinedFormSwitch(icon: .users, title: L10n.Events.filterFriendsGoing, identifier: "filter-friends",
                                  isOn: narrowing.friends) { narrowing.friends = $0 }
                RefinedFormSwitch(icon: .userCheck, title: L10n.Events.filterImGoing, line: true, identifier: "filter-mine",
                                  isOn: state.mine.wrappedValue, change: setGoing)
                RefinedFormSwitch(icon: .star, title: L10n.Events.filterImInterested, line: true, identifier: "filter-interested",
                                  isOn: narrowing.interested, change: setInterested)
                GatheringSortRow(state: state) { page = .sort }
            }
        }
    }

    private var whens: [RefinedChoice<EventWhen>] {
        EventWhen.allCases.map { RefinedChoice(value: $0, title: $0.title, icon: $0.icon, identifier: "filter-when-\($0.rawValue)") }
    }

    /// Pressing the chosen one again shows every day.
    private var when: Binding<Set<EventWhen>> {
        Binding(get: { Set([narrowing.when].compactMap { $0 }) },
                set: { chosen in
                    let before = narrowing.when
                    narrowing.when = chosen.first { $0 != before }
                })
    }

    /// Going or interested: one of the two at a time.
    private func setGoing(_ on: Bool) {
        state.mine.wrappedValue = on
        if on { narrowing.interested = false }
    }

    private func setInterested(_ on: Bool) {
        narrowing.interested = on
        if on { state.mine.wrappedValue = false }
    }
}

struct SpaceFilterSheet: View {
    let state: GatheringFilterState
    let count: Int
    @Binding var narrowing: SpaceNarrowing
    @State private var page: GatheringFilterPage?

    var body: some View {
        GatheringFilterFrame(state: state, showLabel: L10n.Spaces.showSpaces(count: count), page: $page) {
            RefinedFilterRow(icon: .layoutGrid, title: L10n.Spaces.type) {
                RefinedChoicePills(label: L10n.Spaces.type, choices: types, selections: $narrowing.types)
            }
            GatheringTagsRow(state: state) { page = .tags }
            GatheringDistanceRow(distance: $narrowing.distance)
            RefinedFormGroup {
                RefinedFormSwitch(icon: .doorOpen, title: L10n.Spaces.openNow, identifier: "filter-open",
                                  isOn: narrowing.open) { narrowing.open = $0 }
                RefinedFormSwitch(icon: .bookmark, title: L10n.Spaces.saved, line: true, identifier: "filter-mine",
                                  isOn: state.mine.wrappedValue) { state.mine.wrappedValue = $0 }
                RefinedFormSwitch(icon: .users, title: L10n.Spaces.filterFriendsBeen, line: true, identifier: "filter-friends",
                                  isOn: narrowing.friends) { narrowing.friends = $0 }
                GatheringSortRow(state: state) { page = .sort }
            }
        }
    }

    private var types: [RefinedChoice<String>] {
        SpaceType.allCases.enumerated().map { index, type in
            RefinedChoice(value: type.rawValue, title: type.label, icon: type.icon, identifier: "filter-type-\(index)")
        }
    }
}

// MARK: What both share

private enum GatheringFilterPage { case tags, sort }

private struct GatheringFilterFrame<Content: View>: View {
    @Environment(AppModel.self) private var model
    let state: GatheringFilterState
    let showLabel: String
    @Binding var page: GatheringFilterPage?
    @ViewBuilder let content: () -> Content

    var body: some View {
        RefinedFilterSheet(label: state.label, showLabel: showLabel, page: opened, back: { page = nil },
                           reset: state.reset, close: state.close) {
            RefinedFilterSearch(label: state.searchLabel, text: state.search, identifier: state.profile ? "events-search" : "filter-search")
            if state.profile, let sort = state.sort {
                RefinedFilterRow(icon: .arrowUpDown, title: L10n.Shell.sort) {
                    RefinedChoicePills(label: L10n.Shell.sort, choices: sorts, selection: sort)
                }
            }
            content()
        }
    }

    private var opened: RefinedFilterPage? {
        switch page {
        case .tags:
            let list = RefinedInterestFilterPage(options: state.options, selected: state.interests, mine: model.myInterestKeys)
            return RefinedFilterPage(title: L10n.Interests.tags, content: AnyView(list))
        case .sort:
            let list = RefinedFilterOptions(label: L10n.Shell.sort, choices: sorts, isOn: { $0 == state.sort?.wrappedValue },
                                            choose: { state.sort?.wrappedValue = $0 })
            return RefinedFilterPage(title: L10n.Shell.sort, content: AnyView(list))
        case nil:
            return nil
        }
    }

    private var sorts: [RefinedChoice<ListSort>] {
        state.sorts.map { RefinedChoice(value: $0.id, title: $0.label, identifier: "sort-\($0.id.rawValue)") }
    }
}

private struct GatheringTagsRow: View {
    @Environment(AppModel.self) private var model
    let state: GatheringFilterState
    let open: () -> Void

    var body: some View {
        RefinedInterestFilterRow(options: state.options, selected: state.interests, mine: model.myInterestKeys, tags: true, open: open)
    }
}

private struct GatheringSortRow: View {
    let state: GatheringFilterState
    let open: () -> Void

    var body: some View {
        if !state.profile, let sort = state.sort?.wrappedValue {
            let name = state.sorts.first { $0.id == sort }?.label ?? ""
            RefinedFilterListRow(icon: .arrowUpDown, title: L10n.Shell.sort, value: name, line: true, identifier: "filter-sort", open: open)
        }
    }
}

struct GatheringDistanceRow: View {
    @Binding var distance: Int

    var body: some View {
        let stops = GatheringDistance.stops
        let index = stops.firstIndex(of: distance) ?? stops.count - 1
        RefinedFilterRow(icon: .route, title: L10n.People.filterDistance, value: Self.label(distance)) {
            RefinedFilterSlider(range: 0...(stops.count - 1),
                                handle: .init(label: L10n.People.filterDistance, identifier: "filter-distance", value: index) { distance = stops[$0] },
                                spoken: { Self.label(stops[$0]) })
        }
    }

    static func label(_ distance: Int) -> String {
        if distance == 0 { return L10n.People.filterAny }
        return Measurement(value: Double(distance), unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(L10n.locale))
    }
}

// MARK: What passes

extension AppModel {
    /// The events of a profile's Events tab that its filters leave.
    func profileEvents(_ items: [EventItem], passing views: ProfileViews) -> [EventItem] {
        let found = Gatherings.filterEvents(items, search: views.eventsSearch, goingOnly: views.eventsGoing, interests: views.eventsInterests,
                                            hostName: { self.person($0)?.name })
        return views.eventsNarrowing.count == 0 ? found : found.filter { passes($0, views.eventsNarrowing) }
    }

    /// The clock the lists go by: the samples have a day of their own.
    private var listNow: Date { guest.isLive ? Date() : ListGrouper.demoToday }

    /// Without anything chosen every event passes.
    func passes(_ event: EventItem, _ narrowing: EventNarrowing) -> Bool {
        if narrowing.interested && event.rsvp?.mine != .interested { return false }
        if narrowing.friends && EventMarks.going(event, marks: peerEventMarks).isEmpty { return false }
        if let when = narrowing.when {
            let start = ItemDates.date(event.startsAt) ?? ListGrouper.eventDate(event.date, time: event.time, now: listNow)
            if !when.matches(start: start, end: ItemDates.date(event.endsAt), now: listNow) { return false }
        }
        let place = event.live == true && event.latitude == nil ? nil : point(of: event)
        return GatheringDistance.matches(narrowing.distance, from: hereCenter, to: place)
    }

    func passes(_ space: SpaceItem, _ narrowing: SpaceNarrowing) -> Bool {
        if !SpaceType.matches(space.category, narrowing.types) { return false }
        if narrowing.friends && space.visitors.isEmpty { return false }
        if narrowing.open && !SpaceNarrowing.isOpen(space.hours, now: Date()) { return false }
        let place = space.live == true && space.latitude == nil ? nil : point(of: space)
        return GatheringDistance.matches(narrowing.distance, from: hereCenter, to: place)
    }
}
