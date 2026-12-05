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
    @State private var sort: ListSort = .nearby
    @State private var adding = false

    private var items: [SpaceItem] {
        Gatherings.filterSpaces(model.catalogSpaces, search: model.searches[.spaces] ?? "", savedOnly: savedOnly,
                         interests: model.sectionInterests[.spaces] ?? [], hostName: { model.person($0)?.name })
            // Demo filler is never saved by you: only under All spaces (web SpacesPage).
            .filter { !savedOnly || !model.isFiller(space: $0) }
    }

    var body: some View {
        let spaces = items
        // Demo filler after every real group (web SpacesPage `fillerGroups`).
        let groups = DemoFiller.trailing(spaces, isFiller: { model.isFiller(space: $0) }) { list, _ in
            Gatherings.spaceGroups(list, sort: sort, grouper: model.grouper, here: model.here,
                                   pointOf: { model.point(of: $0) })
        }
        ZStack {
            GatheringOverview(section: .spaces, kind: .space, places: model.mapPlaces(spaces),
                              groups: makeGatheringGroups(groups, card: { model.gatheringCard($0) }),
                              emptyText: GatheringEmpty.text(.space, search: model.searches[.spaces] ?? "",
                                                             filter: savedOnly ? .saved : .all,
                                                             interests: model.sectionInterests[.spaces] ?? []),
                              filterLabels: (all: "All spaces", mine: "Saved"),
                              onlyMine: model.onlyMineBinding(for: .spaces), sort: $sort,
                              interestOptions: Interests.options(model.catalogSpaces.map(\.interests), mine: model.myInterestKeys),
                              interests: model.interestsBinding(for: .spaces))
            if adding {
                AddGatheringModal(kind: .space, close: closeAdd)
                    .transition(.opacity)
                    .zIndex(5)
            }
        }
        .onAppear { takePendingAdd(); model.refreshSpaces() }
        .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
    }

    private func takePendingAdd() {
        guard model.pendingAdd == .spaces else { return }
        model.pendingAdd = nil
        animate(reduced, Motion.small(reduced:)) { adding = true }
    }

    private func closeAdd() {
        animate(reduced, Motion.small(reduced:)) { adding = false }
    }
}
