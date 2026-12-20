// Events (frames 09 and 10) and Spaces, the same way: a map header, cards with the picture,
// title, date or address and the people going; the detail with the map, Join or Save and the
// description. Order and filters are iOS `Gatherings`.
import SocialHubKit
import SwiftUI

struct EventsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let groups = model.eventSections
        let events = groups.flatMap(\.items)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                MapHeader(points: events.map { ($0.title, Gatherings.eventPoint($0, fixtures: model.fixtures)) },
                          label: L10n.Watch.mapWithEvents)
                if events.isEmpty {
                    if model.eventsLoading {
                        LoadingRow(text: L10n.Watch.loadingEvents).accessibilityIdentifier("watch-events-loading")
                    } else {
                        Text(L10n.Watch.noEvents).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                    }
                }
                ForEach(groups) { group in
                    if let heading = group.heading {
                        WatchGroupHeading(heading: heading).accessibilityIdentifier("watch-events-heading-\(group.key)")
                    }
                    ForEach(group.items) { event in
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
        }
        .scrollTicks()
        .task { await model.refreshPublicEvents() }
    }
}

/// A spinner with a line of text: the list is loading, not empty.
struct LoadingRow: View {
    let text: String
    var body: some View {
        VStack(spacing: 6) {
            ProgressView().tint(WatchColor.accent)
            Text(text).font(WatchFont.meta).foregroundStyle(WatchColor.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16)
        .accessibilityElement(children: .combine)
    }
}

/// A section of a detail page: an icon and a heading (design rule: every section has one).
struct WatchSectionHeader: View {
    let symbol: String
    let title: String
    var body: some View {
        Label(title, systemImage: symbol)
            .font(WatchFont.lexend(14, .bold)).foregroundStyle(WatchColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SpacesScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let groups = model.spaceSections
        let spaces = groups.flatMap(\.items)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                MapHeader(points: spaces.map { ($0.title, Gatherings.point($0, fixtures: model.fixtures)) },
                          label: L10n.Watch.mapWithSpaces)
                if spaces.isEmpty {
                    if model.spacesLoading {
                        LoadingRow(text: L10n.Watch.loadingSpaces).accessibilityIdentifier("watch-spaces-loading")
                    } else {
                        Text(L10n.Watch.noSpaces).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                    }
                }
                ForEach(groups) { group in
                    if let heading = group.heading { WatchGroupHeading(heading: heading) }
                    ForEach(group.items) { space in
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

/// A round share button at the top of a detail page: the QR code and plain link of the item.
struct ShareTopButton: View {
    @Environment(WatchModel.self) private var model
    let item: String
    var body: some View {
        Button { model.path.append(.shareItem(item)) } label: {
            Label(L10n.Common.share, systemImage: "square.and.arrow.up")
                .font(WatchFont.lexend(14, .bold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().fill(WatchColor.surfaceStrong))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(WatchColor.ink)
        .accessibilityIdentifier("watch-share-\(item.split(separator: ":").first ?? "item")")
    }
}

struct EventDetailScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String

    var body: some View {
        if let event = model.event(id) {
            let dummy = model.isFiller(event: event)
            let mine = event.rsvp?.mine ?? (event.going ? .going : event.interested ? .interested : nil)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    // iPhone order: cover, title, "date · time · venue", who is going, Going / Interested,
                    // check-in, share, then the description, the listing credit and the space card.
                    GatheringPicture(image: model.eventImage(event), mapImage: CatalogMapImages.url(api: model.publicAPI, event: event),
                                     approximate: event.body?.place?.visibility == .attendees,
                                     title: event.venue.isEmpty ? event.title : event.venue, height: 130)
                        .watchCard(radius: 16)
                    Text(event.title).font(WatchFont.lexend(17, .bold)).strikethrough(event.cancelled == true)
                        .accessibilityAddTraits(.isHeader)
                    Text([event.date, event.time.replacingOccurrences(of: "–", with: " – "), event.venue].filter { !$0.isEmpty }
                        .joined(separator: " · ")) // i18n-ignore: event data
                        .font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted)
                    if event.cancelled == true || ConferenceCopy.isTicketed(event) {
                        Text([event.cancelled == true ? ConferenceText.cancelled : "", ConferenceCopy.isTicketed(event) ? ConferenceText.ticketRequired : ""]
                            .filter { !$0.isEmpty }.joined(separator: " · ")) // i18n-ignore: no words (translated parts)
                            .font(WatchFont.small).foregroundStyle(WatchColor.muted)
                            .accessibilityIdentifier("watch-conference-badges")
                    }
                    if !event.attendees.isEmpty { StackedAvatars(people: event.attendees.map { model.person($0) }, size: 22) }
                    Text(Gatherings.detailLabel(kind: .event, names: model.names(event.attendees), going: event.going))
                        .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                    if dummy {
                        Text(DemoFiller.Hint.event).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                    } else if event.listingSource == nil && (event.live != true || model.signedIn) {
                        PrimaryButton(title: mine == .going ? L10n.Watch.going : L10n.Watch.joinEvent, filled: mine != .going, identifier: "watch-join") {
                            model.setRsvp(event.id, mine == .going ? nil : .going)
                        }
                        PrimaryButton(title: L10n.Events.rsvpInterested, filled: false, identifier: "watch-interested") {
                            model.setRsvp(event.id, mine == .interested ? nil : .interested)
                        }
                        .opacity(mine == .interested ? 1 : 0.85)
                        .accessibilityAddTraits(mine == .interested ? .isSelected : [])
                    }
                    if !dummy, (event.going || event.interested), Checkins.windowOpen(Checkins.target(event, in: model.allEvents), now: Date()) {
                        PrimaryButton(title: model.checkedInEvent == event.id ? L10n.Checkins.youreHere : L10n.Checkins.imHere,
                                      filled: model.checkedInEvent != event.id, identifier: "watch-check-in") {
                            Task { await model.checkIn(event) }
                        }
                    }
                    if !dummy { ShareTopButton(item: "event:\(event.id)") }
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
                    // The space it happens at: the same card as in Spaces; it opens the space page.
                    if event.addressHidden != true, !event.spaceId.isEmpty, let space = model.space(event.spaceId) {
                        WatchSectionHeader(symbol: "mappin.and.ellipse", title: L10n.Events.atSpace)
                        NavigationLink(value: WatchRoute.space(space.id)) {
                            GatheringCard(image: space.image, mapImage: CatalogMapImages.url(api: model.publicAPI, space: space), title: space.title,
                                          lines: [space.distance.isEmpty ? space.address : space.distance], people: space.visitors,
                                          label: Gatherings.cardLabel(kind: .space, names: model.names(space.visitors), going: space.saved),
                                          listing: space.listingSource != nil)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch-event-space-card")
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
    @State private var events: [EventItem]?
    @State private var communities: [SpaceCommunity]?

    var body: some View {
        if let space = model.space(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    GatheringPicture(image: space.image, mapImage: CatalogMapImages.url(api: model.publicAPI, space: space), title: space.title, height: 130)
                        .watchCard(radius: 16)
                    Text(space.title).font(WatchFont.lexend(17, .bold)).accessibilityAddTraits(.isHeader)
                    Text([space.category, space.city ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")) // i18n-ignore: space data
                        .font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted)
                    if !space.visitors.isEmpty { StackedAvatars(people: space.visitors.map { model.person($0) }, size: 22) }
                    Text(Gatherings.detailLabel(kind: .space, names: model.names(space.visitors), going: space.saved))
                        .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                    PrimaryButton(title: space.saved ? L10n.Watch.saved : L10n.Watch.saveSpace, filled: !space.saved, identifier: "watch-save-space") {
                        model.toggleSaved(space.id)
                    }
                    ShareTopButton(item: "space:\(space.id)")

                    WatchSectionHeader(symbol: "info.circle", title: L10n.Spaces.tabAbout)
                    Text(space.description).font(WatchFont.lexend(14, .medium))
                    if !space.hours.isEmpty { Label(space.hours, systemImage: "clock").font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                    if !space.address.isEmpty { Label(space.address, systemImage: "mappin").font(WatchFont.meta) }
                    if let source = space.listingSource {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Watch.listingFrom(source: source.name)).font(WatchFont.small)
                            let credit = ListingAttribution.text(source)
                            if !credit.isEmpty { Text(credit).font(WatchFont.lexend(10, .medium)) }
                        }
                        .foregroundStyle(WatchColor.muted)
                        .accessibilityIdentifier("watch-listing-source")
                    }

                    WatchSectionHeader(symbol: "person.3.fill", title: L10n.Groups.communityTab)
                    if let communities {
                        if communities.isEmpty { Text(L10n.Groups.communityLinksEmpty).font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                        ForEach(communities) { community in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(community.title).font(WatchFont.lexend(14, .bold))
                                    if community.official { Text(L10n.Groups.communityOfficial).font(WatchFont.small).foregroundStyle(WatchColor.muted) }
                                }
                                if !community.description.isEmpty { Text(community.description).font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8).watchCard()
                        }
                    } else {
                        LoadingRow(text: L10n.Watch.loadingSpaces)
                    }

                    WatchSectionHeader(symbol: "calendar", title: L10n.Common.events)
                    if let events {
                        if events.isEmpty { Text(L10n.Spaces.noLinkedEvents).font(WatchFont.meta).foregroundStyle(WatchColor.muted) }
                        ForEach(events) { event in
                            NavigationLink(value: WatchRoute.event(event.id)) {
                                GatheringCard(image: model.eventImage(event) ?? "", mapImage: CatalogMapImages.url(api: model.publicAPI, event: event),
                                              approximate: event.body?.place?.visibility == .attendees, title: event.title,
                                              lines: [event.date, event.time.replacingOccurrences(of: "–", with: " – ")],
                                              people: event.attendees,
                                              label: Gatherings.cardLabel(kind: .event, names: model.names(event.attendees), going: event.going))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("watch-space-event-\(event.id)")
                        }
                    } else {
                        LoadingRow(text: L10n.Watch.loadingEvents)
                    }
                }
                .foregroundStyle(WatchColor.ink)
            }
            .task(id: space.id) {
                events = await model.events(at: space.id)
                communities = await model.communities(of: space.id) ?? []
            }
            .backHeader(L10n.Common.spaces)
        } else {
            Text(L10n.Watch.spaceUnavailable)
                .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted)
                .accessibilityIdentifier("watch-gathering-unavailable").backHeader(L10n.Common.spaces)
        }
    }
}

