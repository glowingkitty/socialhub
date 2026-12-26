// The refined design's card of an event or a space: the shared item card with its date or stars, its place
// and one button (join or save).
//
// Web counterparts: frontend/src/lib/components/GatheringCard.tsx (the REFINED branch), JoinButton.tsx,
// frontend/src/lib/space-save.ts
import SwiftUI
import SocialHubKit

/// What a card was built from.
enum GatheringSource: Hashable {
    case event(EventItem)
    case space(SpaceItem)
}

struct RefinedGatheringCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.searchHighlight) private var query
    let source: GatheringSource
    var pictureHeight: CGFloat = 168
    let open: () -> Void
    @State private var answer = EventAnswer()

    var body: some View {
        switch source {
        case .event(let event): eventCard(event)
        case .space(let space): spaceCard(space)
        }
    }

    private func eventCard(_ event: EventItem) -> some View {
        let familiar = EventMarks.going(event, marks: model.peerEventMarks)
        let facts = GatheringFacts.event(event, names: model.names(familiar))
        let pictures = model.gatheringPictures(event)
        let sample = model.isFiller(event: event)
        return RefinedItemCard(
            title: event.title, meta: facts.meta, metaStruck: facts.cancelled, tile: tile(facts.tile),
            badges: badges(event, pictures: pictures, sample: sample),
            faces: event.listingSource == nil ? faces(familiar) : [], people: facts.people,
            details: found([event.venue, event.address, event.description, event.host, hostName(event.hostId), event.listingSource?.name]),
            action: sample ? nil : joinAction(event), pictureHeight: pictureHeight,
            openLabel: spoken(event.title, facts: facts, sample: sample), identifier: "event-\(event.id)", open: open
        ) { GatheringPicture(pictures: pictures) }
    }

    private func spaceCard(_ space: SpaceItem) -> some View {
        let facts = GatheringFacts.space(space, names: model.names(space.visitors))
        let pictures = model.gatheringPictures(space)
        let sample = model.isFiller(space: space)
        return RefinedItemCard(
            title: space.title, meta: facts.meta, tile: tile(facts.tile),
            badges: sample ? [L10n.People.dummyLabel] : [],
            faces: space.listingSource == nil ? faces(space.visitors) : [], people: facts.people,
            details: found([space.city, space.address, space.description, space.host, hostName(space.hostId), space.listingSource?.name]),
            action: sample ? nil : saveAction(space), pictureHeight: pictureHeight,
            openLabel: spoken(space.title, facts: facts, sample: sample), identifier: "space-\(space.id)", open: open
        ) { GatheringPicture(pictures: pictures) }
    }

    // MARK: The button

    /// None on your own event, on one that is over, and on a session of a conference you haven't marked.
    private func joinAction(_ event: EventItem) -> RefinedAction? {
        if event.own == true || ItemDates.isOver(event.endsAt) || !model.canStar(event) || answer.declined(event) { return nil }
        let pending = answer.pending(event)
        let going = answer.going(event)
        let label = pending ? ItemCopy.pending : going ? L10n.Events.statusGoing : L10n.Events.join
        // "Going" leaves: the short word doesn't say so.
        let name = going ? ItemCopy.leave : label
        return RefinedAction(icon: pending ? .clock : going ? .check : .calendarPlus, label: label, chosen: going || pending,
                             identifier: "event-card-join-\(event.id)", name: "\(name), \(event.title)") { // i18n-ignore: translated parts
            answer.join(event, in: model)
        }
    }

    private func saveAction(_ space: SpaceItem) -> RefinedAction {
        let label = space.saved ? L10n.Spaces.saved : L10n.Spaces.save
        return RefinedAction(icon: .bookmark, label: label, chosen: space.saved,
                             identifier: "space-card-save-\(space.id)", name: "\(label), \(space.title)") { // i18n-ignore: translated parts
            model.toggleSaved(space.id)
        }
    }

    // MARK: Parts

    private func tile(_ tile: GatheringFacts.Tile) -> RefinedCardTile {
        switch tile {
        case .date(let month, let day, _): return .date(small: month, large: day)
        case .stars(let rating, _): return .stars(rating)
        case .noDate: return .icon(.calendar)
        case .place: return .icon(.mapPin)
        }
    }

    private func badges(_ event: EventItem, pictures: GatheringPictures, sample: Bool) -> [String] {
        var badges: [String] = []
        if sample { badges.append(L10n.People.dummyLabel) }
        if ConferenceCopy.isTicketed(event) { badges.append(ConferenceText.ticketRequired) }
        if event.ai == true && pictures.own { badges.append(PostAI.label) }
        return badges
    }

    private func faces(_ ids: [String]) -> [RefinedFace] {
        ids.prefix(3).compactMap { model.person($0) }.map { RefinedFace(id: $0.id, name: $0.name, avatar: $0.avatar) }
    }

    private func hostName(_ id: String?) -> String? { id.flatMap { model.person($0)?.name } }

    /// The fields a search matched, each once.
    private func found(_ fields: [String?]) -> [String] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        var lines: [String] = []
        for case let field? in fields where !field.isEmpty && !lines.contains(field) {
            if SearchText.matches(query, field) { lines.append(field) }
        }
        return lines
    }

    private func spoken(_ title: String, facts: GatheringFacts, sample: Bool) -> String {
        let view = sample ? L10n.Events.viewDummy(title: title) : L10n.Events.viewTitle(title: title)
        return "\(view), \(facts.spoken)" // i18n-ignore: translated parts
    }
}
