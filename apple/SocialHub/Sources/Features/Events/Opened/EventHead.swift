// The head of an opened event: picture, name, whom you know there, date and time, the place, and the three
// buttons.
//
// Web counterparts: frontend/src/lib/components/EventOpen.tsx (`opened-head`), JoinButton.tsx (`row`)
import SwiftUI
import SocialHubKit

struct EventHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.screenLayout) private var screen
    let event: EventItem
    let people: EventPeople
    let pictures: GatheringPictures
    let square: Bool
    let query: String
    let layout: OpenedFrame
    let colours: OpenedColours
    let look: (PictureLook?) -> Void
    let showPeople: () -> Void

    private var sample: Bool { model.isFiller(event: event) }

    var body: some View {
        VStack(spacing: 20) {
            cover
            VStack(spacing: 12) {
                Text(SearchHighlight.text(event.title, query: query, theme: theme))
                    .font(.lexend(28, .semibold, relativeTo: .title))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("event-title")
                if GuestPreviewLabel.enabled, model.fixtures.events.contains(where: { $0.id == event.id }) { GuestPreviewLabel() }
                friends
            }
            .frame(maxWidth: 640)
            facts
            if event.imported != nil, model.isMarked(event.id),
               let banner = ConferenceChanges.banner(event, timeZone: model.sessionZone(event)) {
                ConferenceBanner(text: banner)
            }
            EventWhere(event: event, query: query, colours: colours)
            EventButtons(event: event, sample: sample, soft: colours.soft)
            if sample { DummyHint(DemoFiller.Hint.event) }
            if event.listingSource == nil { ItemBadges(audience: event.audience, status: event.status) }
            if event.status != nil, let reason = event.moderationReason {
                Text(reason).font(RefinedText.value).foregroundStyle(colours.soft).multilineTextAlignment(.center)
            }
            if !model.calendarEntry.isEmpty {
                Text(model.calendarEntry).font(.lexend(1)).opacity(0.01).accessibilityIdentifier("event-calendar-entry")
            }
        }
        .padding(.top, layout.top + 14)
        .padding(.bottom, 14)
        .padding(.horizontal, RefinedTokens.gutter)
        .frame(width: layout.width)
    }

    // MARK: Picture

    private var cover: some View {
        let regular: Double = layout.wide ? 220 : 180
        let height = LandscapeLayout.coverHeight(regular: regular, screenHeight: Double(screen.height), short: screen.shortLandscape)
        let side = min(height, layout.wide ? 220 : 200)
        return GatheringPicture(pictures: pictures, thumbnail: false, creditCorner: .bottomTrailing, onLook: look)
            .frame(maxWidth: square ? CGFloat(side) : 440)
            .frame(height: square ? CGFloat(side) : CGFloat(height))
            .overlay(alignment: .topTrailing) {
                if event.ai == true && pictures.own { AiLabel().padding(8) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .shadow(color: theme.refined?.shade ?? theme.shadow, radius: 25, x: 0, y: 18)
    }

    // MARK: Friends

    @ViewBuilder private var friends: some View {
        let shown = people.familiar.isEmpty ? people.interested : people.familiar
        let text = OpenedFacts.friends(going: model.names(people.familiar), interested: model.names(people.interested))
        if !text.isEmpty {
            Button(action: showPeople) {
                HStack(spacing: 10) {
                    HStack(spacing: -6) {
                        ForEach(Array(shown.prefix(3)), id: \.self) { id in face(id) }
                    }
                    Text(text).font(RefinedText.choiceOn).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(theme.inverse)
                .padding(EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 18))
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 27, style: .continuous))
            }
            .buttonStyle(.pressableFlat)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Events.friendsShow(text: text))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, showPeople)
            .accessibilityIdentifier("event-attending")
        }
    }

    private func face(_ id: String) -> some View {
        let person = model.person(id)
        return Avatar(path: person?.avatar, size: 42, id: id, name: person?.name)
            .overlay(Circle().strokeBorder(theme.accent, lineWidth: 2).padding(-2))
    }

    // MARK: Date and time

    private var facts: some View {
        FlowLayout(spacing: 8, alignCenter: true) {
            if event.cancelled == true {
                OpenedFact(text: L10n.Events.cancelled, glass: colours.glass).accessibilityIdentifier("badge-cancelled")
            }
            if !event.date.isEmpty { date }
            if !event.time.isEmpty { OpenedFact(icon: .clock, text: OpenedFacts.time(event), glass: colours.glass) }
            if ConferenceCopy.isTicketed(event) {
                OpenedFact(icon: .ticket, text: ConferenceText.ticketRequired, glass: colours.glass).accessibilityIdentifier("badge-ticket")
            }
            if event.imported?.selfOrganised == true {
                OpenedFact(text: ConferenceText.selfOrganised, glass: colours.glass).accessibilityIdentifier("badge-self-organised")
            }
        }
    }

    private var date: some View {
        let text = OpenedFacts.date(event)
        let added = model.isInCalendar(event)
        return Button { model.addToCalendar(event) } label: {
            OpenedFact(icon: added ? .calendarCheck : .calendar, text: text, glass: colours.glass)
        }
        .buttonStyle(.pressableFlat)
        .disabled(sample)
        .refinedTooltip(L10n.Events.addToCalendar)
        .accessibilityLabel(L10n.Events.dateToCalendar(date: text))
        .accessibilityAddTraits(added ? .isSelected : [])
        .accessibilityIdentifier("event-calendar")
    }
}

/// Under the time: the linked space, "Online event", or a small map card.
struct EventWhere: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let event: EventItem
    let query: String
    let colours: OpenedColours

    var body: some View {
        if let space = model.linkedSpace(event) {
            OpenedSpaceStrip(space: space, fill: colours.glass, soft: colours.soft) { model.openVenue(space.id, reduced: reduced) }
        } else if event.body?.online != nil {
            OpenedFact(icon: .globe, text: L10n.Events.onlineEvent, glass: colours.glass).accessibilityIdentifier("event-online")
        } else if event.parentEventId == nil && placed {
            OpenedMapCard(kind: .event, places: model.mappedPlaces(event), name: model.placeName(event),
                          address: event.addressHidden == true ? "" : event.address,
                          hidden: event.addressHidden == true ? ItemCopy.hiddenAddress(event.rsvp) : nil,
                          query: query, mapHeight: 120, fill: colours.glass)
                .frame(maxWidth: 420)
        }
    }

    private var placed: Bool { event.live == true || event.addressHidden == true || !event.address.isEmpty }
}

extension AppModel {
    /// The space an event happens at, unless its address is hidden from this reader.
    func linkedSpace(_ event: EventItem) -> SpaceItem? {
        event.addressHidden == true || event.spaceId.isEmpty ? nil : space(event.spaceId)
    }

    /// Real events are on the map only with a point of their own.
    func mappedPlaces(_ event: EventItem) -> [MapPlace] {
        let made = event.body == nil && event.live != true
        return event.latitude != nil || made ? mapPlaces([event]) : []
    }

    func placeName(_ event: EventItem) -> String {
        if event.addressHidden == true { return ItemCopy.addressArea }
        return event.venue.isEmpty ? event.address : event.venue
    }
}

/// Star (or the pencil on your own event), join, share.
struct EventButtons: View {
    @Environment(AppModel.self) private var model
    let event: EventItem
    let sample: Bool
    let soft: Color
    @State private var answer = EventAnswer()

    private var over: Bool { ItemDates.isOver(event.endsAt) }
    private var locked: Bool { !model.canStar(event) }

    var body: some View {
        VStack(spacing: 8) {
            OpenedActions { leading } main: { main } trailing: {
                if !sample {
                    GatheringShareButton(kind: "event", id: event.id, audience: event.audience ?? .everyone,
                                         authorId: event.hostId, own: model.isOwn(event), inRow: true)
                }
            }
            if locked { line(model.starHint(forParent: event.parentEventId ?? ""), identifier: "conference-star-hint") }
            if answer.declined(event) { line(ItemCopy.declined, identifier: "event-declined") }
        }
    }

    @ViewBuilder private var leading: some View {
        let own = model.isOwn(event)
        if own && event.body != nil && !sample {
            RefinedRoundButton(icon: .pencil, label: L10n.Events.editEvent, tone: .soft, size: RefinedTokens.actionButton, iconSize: 26,
                               identifier: "event-edit") { model.itemSheet = .event(event) }
        } else if !model.joinsAsGuest && !own && !answer.pending(event) && !answer.declined(event) && !over {
            let interested = answer.interested(event)
            RefinedRoundButton(icon: .star, label: L10n.Events.rsvpInterested, tone: .soft, size: RefinedTokens.actionButton, iconSize: 28,
                               filled: interested, identifier: "event-interested") { answer.star(event, in: model) }
                .accessibilityAddTraits(interested ? .isSelected : [])
                .disabled(sample || locked)
        }
    }

    private var main: some View {
        let pending = answer.pending(event)
        let going = answer.going(event)
        return RefinedMainButton(title: title(pending: pending, going: going), icon: going ? .check : pending ? .clock : .calendarPlus,
                                 chosen: going || pending, name: name(pending: pending, going: going),
                                 identifier: "event-going") { answer.join(event, in: model) }
            .disabled(over || answer.declined(event) || sample || locked)
    }

    private func title(pending: Bool, going: Bool) -> String {
        if over { return L10n.Events.overShort }
        if pending { return L10n.Events.waitingShort }
        if going { return L10n.Events.statusGoing }
        return EventAnswer.asks(event) ? ItemCopy.ask : ItemCopy.join
    }

    /// Pressing it again leaves or withdraws: the short word doesn't say so.
    private func name(pending: Bool, going: Bool) -> String? {
        if over { return nil }
        if pending { return ItemCopy.pending }
        return going ? ItemCopy.leave : nil
    }

    private func line(_ text: String, identifier: String) -> some View {
        Text(text).font(RefinedText.small).foregroundStyle(soft)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }
}
