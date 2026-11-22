// People: grid of people grouped by city and relationship ("Close friends nearby · Berlin").
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx, PeoplePage.css,
// frontend/src/lib/components/ProfileCard.tsx, PeopleGroup.tsx, SectionList.tsx
import SwiftUI
import SocialHubKit

struct PeopleScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    var body: some View {
        let people = model.allPeople.filter { $0.connected && ($0.currentCity ?? nil) != nil }
        let groups = model.grouper.groupByPlace(.people, items: CircleOrder.ordered(people, seed: model.circleSeed),
                                                placeOf: { Placed(city: $0.currentCity ?? nil) }, here: model.here,
                                                tierOf: { $0.isCloseFriend ? .close : .met })
        SectionScroll(identifier: "people-list") {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(groups) { group in
                    if let heading = group.heading { GroupHeadingView(heading: heading).padding(.top, 8) }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(group.items) { person in
                            Button {
                                animate(reduced, Motion.page(reduced:)) { model.push(.person(person.id)) }
                            } label: {
                                WebPhoto(path: person.avatar)
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay(alignment: .bottomLeading) {
                                        Text(person.name).font(.lexend(12, .bold)).foregroundStyle(.white)
                                            .shadow(color: .black.opacity(0.5), radius: 3)
                                            .padding(10)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(person.name)
                            .accessibilityIdentifier("person-\(person.id)")
                        }
                    }
                }
            }
        }
    }
}
