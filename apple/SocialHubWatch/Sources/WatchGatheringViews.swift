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
                MapHeader(points: events.map { ($0.title, Gatherings.eventPoint($0, fixtures: model.fixtures)) },
                          label: L10n.Watch.mapWithEvents)
                if events.isEmpty { Text(L10n.Watch.noEvents).font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                ForEach(events) { event in
                    NavigationLink(value: WatchRoute.event(event.id)) {
                        GatheringCard(image: model.eventImage(event) ?? "", mapImage: CatalogMapImages.url(api: model.publicAPI, event: event),
                                      approximate: event.body?.place?.visibility == .attendees, title: event.title,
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
        .scrollTicks()
        .task { await model.refreshPublicEvents() }
    }
}

struct SpacesScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let spaces = model.spaceList
        ScrollView {
            LazyVStack(spacing: 10) {
                MapHeader(points: spaces.map { ($0.title, Gatherings.point($0, fixtures: model.fixtures)) },
                          label: L10n.Watch.mapWithSpaces)
                if spaces.isEmpty { Text(L10n.Watch.noSpaces).font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                ForEach(spaces) { space in
                    NavigationLink(value: WatchRoute.space(space.id)) {
                        GatheringCard(image: space.image, mapImage: CatalogMapImages.url(api: model.publicAPI, space: space), title: space.title, lines: [space.distance.isEmpty ? space.address : space.distance],
                                      people: space.visitors,
                                      label: Gatherings.cardLabel(kind: .space, names: model.names(space.visitors), going: space.saved),
                                      dummy: false, listing: space.listingSource != nil)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-space-\(space.id)")
                }
            }
        }
        .scrollTicks()
        .task { await model.refreshSpaces() }
    }
}

struct GatheringCard: View {
    @Environment(WatchModel.self) private var model
    let image: String
    var mapImage: URL?
    var approximate = false
    let title: String
    let lines: [String]
    let people: [String]
    let label: String
    var dummy = false
    /// A community listing (iOS card label "Community listing").
    var listing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GatheringPicture(image: image, mapImage: mapImage, approximate: approximate, title: title, height: 112)
                .overlay(alignment: .topTrailing) {
                    if dummy { Text(L10n.Watch.dummy).font(WatchFont.lexend(9, .bold)).padding(4).background(Capsule().fill(.black.opacity(0.55))).padding(6) }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(WatchFont.lexend(16, .bold)).lineLimit(3)
                ForEach(lines.filter { !$0.isEmpty }, id: \.self) {
                    Text($0).font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted)
                }
                if !people.isEmpty { StackedAvatars(people: people.map { model.person($0) }, size: 20) }
                if !label.isEmpty { Text(label).font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted) }
                if listing { Text(L10n.Watch.communityListing).font(WatchFont.small).foregroundStyle(WatchColor.muted) }
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .foregroundStyle(WatchColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 18)
        .accessibilityElement(children: .combine)
    }
}

/// The uploaded picture or the same server-rendered image as the other Apple apps.
struct GatheringPicture: View {
    @Environment(WatchModel.self) private var model
    let image: String?
    let mapImage: URL?
    var approximate = false
    let title: String
    let height: CGFloat

    var body: some View {
        Group {
            if WatchPhoto.canShow(image, model: model), let image {
                WatchPhoto(path: image, name: title, initials: false)
            } else if let mapImage {
                CatalogMapImage(url: mapImage, label: approximate ? L10n.Watch.mapSurroundings : L10n.Watch.mapLocation,
                                background: WatchColor.surfaceStrong) {
                    WatchPhoto(path: nil, name: title, initials: false)
                }
            } else {
                WatchPhoto(path: image, name: title, initials: false)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

struct EventDetailScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String

    var body: some View {
        if let event = model.allEvents.first(where: { $0.id == id }) {
            let dummy = model.isFiller(event: event)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    GatheringPicture(image: model.eventImage(event), mapImage: CatalogMapImages.url(api: model.publicAPI, event: event),
                                     approximate: event.body?.place?.visibility == .attendees,
                                     title: event.venue.isEmpty ? event.title : event.venue, height: 130)
                        .watchCard(radius: 16)
                    Text(event.title).font(WatchFont.lexend(17, .bold))
                    if !event.attendees.isEmpty { StackedAvatars(people: event.attendees.map { model.person($0) }, size: 22) }
                    Text(Gatherings.detailLabel(kind: .event, names: model.names(event.attendees), going: event.going))
                        .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                    if dummy {
                        Text(DemoFiller.Hint.event).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                    } else if event.listingSource == nil && (event.live != true || model.signedIn) {
                        PrimaryButton(title: event.going ? L10n.Watch.going : L10n.Watch.joinEvent, filled: !event.going, identifier: "watch-join") {
                            model.toggleGoing(event.id)
                        }
                    }
                    Text(verbatim: "\(event.date)\n\(event.time.replacingOccurrences(of: "–", with: " – "))") // i18n-ignore: event data
                        .font(WatchFont.lexend(15, .medium)).foregroundStyle(WatchColor.muted)
                    if !event.venue.isEmpty { Label(event.venue, systemImage: "mappin").font(WatchFont.meta) }
                    Text(event.description).font(WatchFont.lexend(14, .medium))
                    if let source = event.listingSource {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Watch.listingFrom(source: source.name)).font(WatchFont.small)
                            let credit = ListingAttribution.text(source)
                            if !credit.isEmpty { Text(credit).font(WatchFont.lexend(10, .medium)) }
                        }
                        .foregroundStyle(WatchColor.muted)
                        .accessibilityIdentifier("watch-listing-source")
                    }
                }
                .foregroundStyle(WatchColor.ink)
            }
            .backHeader(L10n.Common.events)
        } else {
            Text(L10n.Watch.eventUnavailable)
                .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                .accessibilityIdentifier("watch-gathering-unavailable").backHeader(L10n.Common.events)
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
                    GatheringPicture(image: space.image, mapImage: CatalogMapImages.url(api: model.publicAPI, space: space), title: space.title, height: 130)
                        .watchCard(radius: 16)
                    Text(space.title).font(WatchFont.lexend(17, .bold))
                    if !space.visitors.isEmpty { StackedAvatars(people: space.visitors.map { model.person($0) }, size: 22) }
                    Text(Gatherings.detailLabel(kind: .space, names: model.names(space.visitors), going: space.saved))
                        .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                    PrimaryButton(title: space.saved ? L10n.Watch.saved : L10n.Watch.saveSpace, filled: !space.saved, identifier: "watch-save-space") {
                        model.toggleSaved(space.id)
                    }
                    if !space.hours.isEmpty { Label(space.hours, systemImage: "clock").font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                    if !space.address.isEmpty { Label(space.address, systemImage: "mappin").font(WatchFont.meta) }
                    Text(space.description).font(WatchFont.lexend(14, .medium))
                    if let source = space.listingSource {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Watch.listingFrom(source: source.name)).font(WatchFont.small)
                            let credit = ListingAttribution.text(source)
                            if !credit.isEmpty { Text(credit).font(WatchFont.lexend(10, .medium)) }
                        }
                        .foregroundStyle(WatchColor.muted)
                        .accessibilityIdentifier("watch-listing-source")
                    }
                }
                .foregroundStyle(WatchColor.ink)
            }
            .backHeader(L10n.Common.spaces)
        } else {
            Text(L10n.Watch.spaceUnavailable)
                .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                .accessibilityIdentifier("watch-gathering-unavailable").backHeader(L10n.Common.spaces)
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
                TextField(kind == .events ? L10n.Watch.eventTitle : L10n.Watch.spaceName, text: $title)
                TextField(L10n.Watch.wherePlaceholder, text: $place)
                if kind == .events { TextField(L10n.Watch.timePlaceholder, text: $time) }
                PrimaryButton(title: L10n.Watch.create, identifier: "watch-create-gathering") {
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
