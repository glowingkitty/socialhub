// Spaces: the mini map of community spaces at the top, then the spaces grouped by city
// ("Spaces nearby · Berlin") or A–Z. The map/list button expands the map to full screen;
// the + button opens "Add space"; the filter button searches, sorts and keeps saved spaces.
//
// Web counterparts: frontend/src/lib/pages/SpacesPage.tsx, SpacesPage.css,
// frontend/src/lib/components/SectionOverview.tsx, CommunityMap.tsx, GatheringCard.tsx,
// FilterPanel.tsx, InterestFilter.tsx, frontend/src/lib/list-groups.ts, frontend/src/lib/components/AppShell.tsx (add dialog)
import SwiftUI
import SocialHubKit

struct SpacesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    /// Going/Saved only and the selected interests live in the model (the filter button counts them).
    private var savedOnly: Bool { model.onlyMine.contains(.spaces) }
    private var sort: ListSort { model.listSort(for: .spaces) }
    /// Always empty in today's design, which has no control for it.
    private var narrowing: SpaceNarrowing { model.narrowing.spaces }

    /// Everything the list is computed from.
    private struct Inputs: Equatable {
        let spaces: [SpaceItem]
        let search: String
        let savedOnly: Bool
        let interests: [String]
        let sort: ListSort
        let here: String
        let mine: Set<String>
        let locationFilter: MapLocationFilter?
        let narrowing: SpaceNarrowing
        /// Changes every minute while "Open now" is on.
        let minute: Int
    }

    private struct Derived {
        let groups: [ListGroup<SpaceItem>]
        let places: [MapPlace]
        let interestOptions: [String]
        /// How many spaces the filters leave.
        let count: Int
    }

    @State private var locationFilter: MapLocationFilter?
    @State private var cache = GatheringCache<Inputs, Derived>()

    private var derived: Derived {
        let inputs = Inputs(spaces: model.catalogSpaces, search: model.searches[.spaces] ?? "", savedOnly: savedOnly,
                            interests: model.sectionInterests[.spaces] ?? [], sort: sort, here: model.here,
                            mine: model.myInterestKeys, locationFilter: locationFilter, narrowing: narrowing,
                            minute: narrowing.open ? Int(Date().timeIntervalSince1970 / 60) : 0)
        return cache.value(for: inputs) {
            let spaces = Gatherings.filterSpaces(inputs.spaces, search: inputs.search, savedOnly: savedOnly,
                                                 interests: inputs.interests, hostName: { model.person($0)?.name })
                // Demo filler is never saved by you: only under All spaces (web SpacesPage).
                .filter { !savedOnly || !model.isFiller(space: $0) }
                .filter { inputs.narrowing.count == 0 || model.passes($0, inputs.narrowing) }
            // Demo filler after every real group (web SpacesPage `fillerGroups`).
            let listSpaces = inputs.locationFilter.map { filter in spaces.filter { filter.ids.contains($0.id) } } ?? spaces
            // Refined: the list opens with the saved spaces, whatever city they are in.
            let unfiltered = inputs.sort != .name && !inputs.savedOnly && inputs.interests.isEmpty
                && inputs.narrowing.count == 0 && inputs.locationFilter == nil && inputs.search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let pinned = RefinedDesign.isOn && unfiltered ? listSpaces.filter { $0.saved && !model.isFiller(space: $0) } : []
            let pinnedIds = Set(pinned.map(\.id))
            var groups = DemoFiller.trailing(listSpaces.filter { !pinnedIds.contains($0.id) }, isFiller: { model.isFiller(space: $0) }) { list, _ in
                // By distance by default, with saved spaces pinned on top of their city.
                Gatherings.spaceGroups(inputs.sort == .name ? list
                                           : Joined.savedFirst(list, from: model.hereCenter) { model.point(of: $0) },
                                       sort: inputs.sort, grouper: model.grouper, here: inputs.here,
                                       pointOf: { model.point(of: $0) })
            }
            if !pinned.isEmpty {
                let nearest = Joined.savedFirst(pinned, from: model.hereCenter) { model.point(of: $0) }
                groups.insert(ListGroup(key: "saved", heading: ListHeading(title: L10n.Spaces.saved), items: nearest), at: 0)
            }
            return Derived(groups: groups, places: model.mapPlaces(spaces),
                           interestOptions: Interests.options(inputs.spaces.map(\.interests), mine: inputs.mine), count: listSpaces.count)
        }
    }

    private func closeFilters() { model.overlay = .none }

    /// The refined filter sheet; nil keeps today's panel.
    private func filters(_ list: Derived) -> (() -> AnyView)? {
        guard RefinedDesign.isOn else { return nil }
        @Bindable var model = model
        let state = model.gatheringFilters(.spaces, options: list.interestOptions, close: closeFilters)
        let sheet = SpaceFilterSheet(state: state, count: list.count, narrowing: $model.narrowing.spaces)
        return { AnyView(sheet) }
    }

    var body: some View {
        let list = derived
        ZStack {
            GatheringOverview(section: .spaces, kind: .space, places: list.places,
                              groups: makeGatheringGroups(list.groups, card: { model.gatheringCard($0) }),
                              emptyText: GatheringEmpty.text(.space, search: model.searches[.spaces] ?? "",
                                                             filter: savedOnly ? .saved : narrowing.count > 0 ? .interested : .all,
                                                             interests: model.sectionInterests[.spaces] ?? []),
                              filterLabels: (all: L10n.Spaces.allSpaces, mine: L10n.Spaces.filterSaved),
                              onlyMine: model.onlyMineBinding(for: .spaces), sort: model.listSortBinding(for: .spaces),
                              interestOptions: list.interestOptions,
                              interests: model.interestsBinding(for: .spaces), filters: filters(list), locationFilter: $locationFilter)
                .offlineBanner(model.offlineFeedNotice)

        }
        .onAppear { takePendingAdd(); model.refreshSpaces() }
        .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
    }

    private func takePendingAdd() {
        guard model.pendingAdd == .spaces else { return }
        model.pendingAdd = nil
        animate(reduced, Motion.small(reduced:)) { model.itemSheet = .space(nil) }
    }
}
