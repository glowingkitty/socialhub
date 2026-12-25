// An opened event in the refined design: head with picture, name, time, place and three buttons, then the
// sections one can swipe through. Sheets (answer, removal request) belong to EventDetailScreen.
//
// Web counterpart: frontend/src/lib/components/EventOpen.tsx
import SwiftUI
import SocialHubKit

struct RefinedEventPage: View {
    @Environment(AppModel.self) private var model
    let event: EventItem
    let query: String
    @Binding var removal: CatalogRemovalPresentation?
    let openAnswer: () -> Void
    @State private var look: PictureLook?
    @State private var chosen: EventSection?

    var body: some View {
        let people = EventPeople(familiar: EventMarks.going(event, marks: model.peerEventMarks), interested: model.interestedMet(event))
        let pictures = model.gatheringPictures(event)
        let more = moreEvents
        let sessions = model.sessions(of: event.id)
        let photos = DemoMediaMode.catalogPhotosOff ? [] : event.photos ?? []
        let sections = OpenedFacts.sections(event, familiar: people.familiar, interested: people.interested,
                                            sessions: !sessions.isEmpty, photos: !photos.isEmpty, more: !more.isEmpty)
        let section = open(among: sections)
        OpenedPage(identifier: "event-detail", tint: look?.tint ?? pictures.type.colour) { frame, colours in
            VStack(spacing: 0) {
                EventHead(event: event, people: people, pictures: pictures, square: look?.square == true, query: query,
                          layout: frame, colours: colours, look: { look = $0 }, showPeople: { chosen = .people })
                ProfileSections(tabs: sections, selected: section, barWidth: frame.width, width: frame.width,
                                icon: { $0.icon }, title: { $0.title }, identifier: { "event-tab-" + $0.rawValue },
                                select: { chosen = $0 }) { shown, _ in
                    OpenedSection(layout: frame) {
                        content(shown, people: people, sessions: sessions, photos: photos, more: more, frame: frame, colours: colours)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ shown: EventSection, people: EventPeople, sessions: [EventItem], photos: [SpacePhoto], more: [EventItem],
                         frame: OpenedFrame, colours: OpenedColours) -> some View {
        switch shown {
        case .schedule:
            EventScheduleView(parent: event, sessions: sessions, conference: model.conference(of: event.id)) { model.push(.event($0)) }
        case .about:
            EventAbout(event: event, query: query, removal: $removal, openAnswer: openAnswer)
        case .people:
            EventPeopleSection(event: event, people: people)
        case .place:
            EventPlaceSection(event: event, query: query, colours: colours)
        case .pictures:
            PictureMosaic(photos: photos, title: event.venue.isEmpty ? event.title : event.venue)
            PictureCredits(photos: photos) { removal = .form($0) }
        case .more:
            OpenedCards(sources: more.map { GatheringSource.event($0) }, wide: frame.wide)
        }
    }

    /// A conference's schedule can arrive after the page: until something is chosen the first one shows.
    private func open(among sections: [EventSection]) -> EventSection {
        guard let chosen else { return sections.first ?? .about }
        return sections.contains(chosen) ? chosen : .about
    }

    private var moreEvents: [EventItem] {
        let now = model.guest.isLive ? Date() : ListGrouper.demoToday
        return OpenedFacts.more(event, in: model.catalogEvents.filter { !model.isFiller(event: $0) }, now: now)
    }
}

/// The people you know: who goes, and who is interested.
struct EventPeople {
    let familiar: [String]
    let interested: [String]
}

/// Cards of events or spaces inside a section, two beside each other where there is room.
struct OpenedCards: View {
    @Environment(AppModel.self) private var model
    let sources: [GatheringSource]
    let wide: Bool
    /// What a tap does instead of opening the page by its id.
    var open: ((GatheringSource) -> Void)? = nil

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: wide ? 2 : 1)
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(sources, id: \.self) { source in
                RefinedGatheringCard(source: source, pictureHeight: 140) { show(source) }
            }
        }
    }

    private func show(_ source: GatheringSource) {
        if let open { return open(source) }
        switch source {
        case .event(let event): model.push(.event(event.id))
        case .space(let space): model.push(.space(space.id))
        }
    }
}
