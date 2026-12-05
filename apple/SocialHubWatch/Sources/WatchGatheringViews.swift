// Events (frames 09 and 10) and Spaces, the same way: a map header, cards with the picture,
// title, date or address and the people going; the detail with the map, Join or Save and the
// description. Order and filters are iOS `Gatherings`.
import SocialHubKit
import SwiftUI

struct EventsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let events = model.events
        ScrollView {
            LazyVStack(spacing: 10) {
                MapHeader(points: events.map { ($0.title, Gatherings.eventPoint($0, fixtures: model.fixtures)) }, label: "Map with events")
                    .padding(.horizontal, -6)
                if events.isEmpty { Text("No events to show.").font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                ForEach(events) { event in
                    NavigationLink(value: WatchRoute.event(event.id)) {
                        GatheringCard(image: event.cover ?? event.image, title: event.title,
                                      lines: [event.date, event.time.replacingOccurrences(of: "–", with: " – ")],
                                      people: event.attendees,
                                      label: Gatherings.cardLabel(kind: .event, names: model.names(event.attendees), going: event.going),
                                      dummy: model.isFiller(event: event))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-event-\(event.id)")
                }
            }
        }
        .ignoresSafeArea(edges: .top)
    }
}

struct SpacesScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let spaces = model.spaceList
        ScrollView {
            LazyVStack(spacing: 10) {
                MapHeader(points: spaces.map { ($0.title, Gatherings.point($0, fixtures: model.fixtures)) }, label: "Map with spaces")
                    .padding(.horizontal, -6)
                if spaces.isEmpty { Text("No spaces to show.").font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                ForEach(spaces) { space in
                    NavigationLink(value: WatchRoute.space(space.id)) {
                        GatheringCard(image: space.image, title: space.title, lines: [space.distance.isEmpty ? space.address : space.distance],
                                      people: space.visitors,
                                      label: Gatherings.cardLabel(kind: .space, names: model.names(space.visitors), going: space.saved),
                                      dummy: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-space-\(space.id)")
                }
            }
        }
        .ignoresSafeArea(edges: .top)
    }
}

struct GatheringCard: View {
    @Environment(WatchModel.self) private var model
    let image: String
    let title: String
    let lines: [String]
    let people: [String]
    let label: String
    var dummy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WatchPhoto(path: image.isEmpty ? nil : image, name: title, initials: false)
                .frame(height: 112)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if dummy { Text("Dummy").font(WatchFont.lexend(9, .bold)).padding(4).background(Capsule().fill(.black.opacity(0.55))).padding(6) }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(WatchFont.lexend(16, .bold)).lineLimit(3)
                ForEach(lines.filter { !$0.isEmpty }, id: \.self) {
                    Text($0).font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted)
                }
                if !people.isEmpty { StackedAvatars(people: people.map { model.person($0) }, size: 20) }
                if !label.isEmpty { Text(label).font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted) }
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .foregroundStyle(WatchColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 18)
        .accessibilityElement(children: .combine)
    }
}

struct EventDetailScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String

    var body: some View {
        if let event = model.state.events.first(where: { $0.id == id }) {
            let dummy = model.isFiller(event: event)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    MapHeader(points: [(event.venue, Gatherings.eventPoint(event, fixtures: model.fixtures))], label: "Map with event location")
                        .padding(.horizontal, -6)
                    WatchPhoto(path: event.cover ?? event.image, name: event.title, initials: false)
                        .frame(height: 130).frame(maxWidth: .infinity).clipped().watchCard(radius: 16)
                    Text(event.title).font(WatchFont.lexend(17, .bold))
                    if !event.attendees.isEmpty { StackedAvatars(people: event.attendees.map { model.person($0) }, size: 22) }
                    Text(Gatherings.detailLabel(kind: .event, names: model.names(event.attendees), going: event.going))
                        .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                    if dummy {
                        Text(DemoFiller.Hint.event).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                    } else {
                        PrimaryButton(title: event.going ? "You’re going" : "Join event", filled: !event.going, identifier: "watch-join") {
                            model.toggleGoing(event.id)
                        }
                    }
                    Text("\(event.date)\n\(event.time.replacingOccurrences(of: "–", with: " – "))")
                        .font(WatchFont.lexend(15, .medium)).foregroundStyle(WatchColor.muted)
                    if !event.venue.isEmpty { Label(event.venue, systemImage: "mappin").font(WatchFont.meta) }
                    Text(event.description).font(WatchFont.lexend(14, .medium))
                    if let source = event.listingSource { Text("Listing: \(source.name)").font(WatchFont.small).foregroundStyle(WatchColor.muted) }
                }
                .foregroundStyle(WatchColor.ink)
            }
            .ignoresSafeArea(edges: .top)
            .backHeader("Events")
        } else {
            Text("This event is no longer here.").backHeader("Events")
        }
    }
}

struct SpaceDetailScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String

    var body: some View {
        if let space = model.allSpaces.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    MapHeader(points: [(space.title, Gatherings.point(space, fixtures: model.fixtures))], label: "Map with space location")
                        .padding(.horizontal, -6)
                    WatchPhoto(path: space.image, name: space.title, initials: false)
                        .frame(height: 130).frame(maxWidth: .infinity).clipped().watchCard(radius: 16)
                    Text(space.title).font(WatchFont.lexend(17, .bold))
                    if !space.visitors.isEmpty { StackedAvatars(people: space.visitors.map { model.person($0) }, size: 22) }
                    Text(Gatherings.detailLabel(kind: .space, names: model.names(space.visitors), going: space.saved))
                        .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                    PrimaryButton(title: space.saved ? "Saved" : "Save space", filled: !space.saved, identifier: "watch-save-space") {
                        model.toggleSaved(space.id)
                    }
                    if !space.hours.isEmpty { Label(space.hours, systemImage: "clock").font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                    if !space.address.isEmpty { Label(space.address, systemImage: "mappin").font(WatchFont.meta) }
                    Text(space.description).font(WatchFont.lexend(14, .medium))
                    if let source = space.listingSource { Text("Listing: \(source.name)").font(WatchFont.small).foregroundStyle(WatchColor.muted) }
                }
                .foregroundStyle(WatchColor.ink)
            }
            .ignoresSafeArea(edges: .top)
            .backHeader("Spaces")
        } else {
            Text("This space is no longer here.").backHeader("Spaces")
        }
    }
}

/// + on Events or Spaces: a new event or space (kept on this watch, like the iOS guest demo).
struct GatheringComposer: View {
    @Environment(WatchModel.self) private var model
    let kind: WatchTab
    @State private var title = ""
    @State private var place = ""
    @State private var time = "18:00–20:00"

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                TextField(kind == .events ? "Event title" : "Space name", text: $title)
                TextField("Where?", text: $place)
                if kind == .events { TextField("Time", text: $time) }
                PrimaryButton(title: "Create", identifier: "watch-create-gathering") {
                    if kind == .events { model.addEvent(title: title, place: place, time: time) }
                    else { model.addSpace(title: title, place: place) }
                    model.path.removeAll()
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .backHeader(kind.title)
    }
}
