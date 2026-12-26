// The event/space card of the Events and Spaces lists: photo on the left (36 %) with a
// "Going"/"Saved" chip, title, date/time (or distance/rating) and familiar faces.
// 130pt tall on phones (194pt in the wide list), 23pt corners, card shadow.
//
// Web counterparts: frontend/src/lib/components/GatheringCard.tsx, GatheringCard.css
import SwiftUI
import SocialHubKit

/// What a card shows, built from an event or a space by the screens.
struct GatheringCardModel: Identifiable, Hashable {
    let id: String
    let kind: GatheringKind
    let title: String
    let image: String
    let line1: String
    let line2: String
    /// "Going" / "Saved" chip on the photo.
    let status: String?
    /// The first three familiar faces.
    let faces: [Person]
    let label: String
    var searchDetails: [String] = []
    /// Real and composed events keep their cover in the post media store.
    var cover: PostAttachment? = nil
    var ai = false
    var mapImage: URL? = nil
    var approximateLocation = false
    var live = false
    /// "Ticket required" badge on the photo; a cancelled session is struck through.
    var ticket = false
    var cancelled = false
}

extension AppModel {
    func gatheringCard(_ event: EventItem) -> GatheringCardModel {
        // Your connections going (real events) or the sample's familiar faces.
        let familiar = EventMarks.going(event, marks: peerEventMarks)
        let photo = DemoMediaMode.catalogPhotosOff ? nil : event.photos?.first
        let shown = names(familiar)
        // Over: a past event you went to says "Went" (web GatheringCard `over`).
        let over = Joined.isOver(event)
        return GatheringCardModel(id: event.id, kind: .event, title: event.title, image: event.image.isEmpty ? photo?.url(api: publicAPI)?.absoluteString ?? "" : event.image, line1: event.date, line2: event.time,
                                  status: event.cancelled == true ? ConferenceText.cancelled
                                      : event.going ? (over ? L10n.Events.statusWent : L10n.Events.statusGoing)
                                      : event.interested && !over ? L10n.Events.statusInterested : nil,
                                  faces: familiar.prefix(3).compactMap { person($0) },
                                  label: ConferenceCopy.resultLabel(event) ?? (event.listingSource == nil ? Gatherings.cardLabel(kind: .event, names: shown, going: event.going, over: over) : event.listingSource?.name ?? ""), // i18n-ignore: the source name
                                  searchDetails: [event.venue, event.address, event.description, event.host, event.hostId.flatMap { person($0)?.name }, event.listingSource?.name].compactMap { $0 },
                                  cover: event.cover != nil ? itemAttachments(event.id).first : nil,
                                  ai: event.ai == true,
                                  mapImage: CatalogMapImages.url(api: publicAPI, event: event),
                                  approximateLocation: event.body?.place?.visibility == .attendees, live: event.live == true,
                                  ticket: ConferenceCopy.isTicketed(event), cancelled: event.cancelled == true)
    }

    func gatheringCard(_ space: SpaceItem) -> GatheringCardModel {
        let photo = DemoMediaMode.catalogPhotosOff ? nil : space.photos?.first
        return GatheringCardModel(id: space.id, kind: .space, title: space.title,
                           image: space.image.isEmpty ? photo?.url(api: publicAPI)?.absoluteString ?? "" : space.image, line1: space.distance, line2: space.rating,
                           status: space.saved ? L10n.Spaces.saved : nil,
                           faces: space.visitors.prefix(3).compactMap { person($0) },
                           label: space.listingSource == nil ? Gatherings.cardLabel(kind: .space, names: names(space.visitors), going: false) : L10n.Places.spaceListing,
                           searchDetails: [space.city, space.address, space.description, space.host, space.hostId.flatMap { person($0)?.name }, space.listingSource?.name].compactMap { $0 },
                           mapImage: CatalogMapImages.url(api: publicAPI, space: space), live: space.live == true)
    }
}

struct GatheringCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    let card: GatheringCardModel
    /// Wide list (≥ 900pt without a context pane).
    var large = false
    @Environment(\.reducedMotion) private var reduced
    @State private var hovered = false

    private var height: CGFloat { large ? 194 : 130 }
    private var pictureKey: String { "\(card.kind.rawValue)/\(card.id)" } // i18n-ignore: no words (ids, values or translated parts)
    private var faceSize: CGFloat { large ? 30 : 20 }
    /// The event this card shows, when it carries a Join button (not your own, not over).
    private var joinable: EventItem? {
        guard card.kind == .event, let event = model.event(card.id), !model.isFiller(event: event),
              event.own != true, !ItemDates.isOver(event.endsAt), model.canStar(event) else { return nil }
        return event
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                // The chip goes on the clipped frame: on the filled photo it would sit at the
                // image's own (larger) bottom edge, outside the card.
                Group {
                    if let cover = card.cover {
                        LocalPostImage(attachment: cover, thumbnail: true)
                    } else if card.live, let url = URL(string: card.image), url.scheme != nil {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image): image.resizable().scaledToFill()
                            case .failure: fallbackPicture
                            default: DemoPicture(key: pictureKey)
                            }
                        }
                    } else if !card.image.isEmpty {
                        WebPhoto(path: card.image, placeholderKey: pictureKey)
                    } else {
                        fallbackPicture
                    }
                }
                    .frame(width: proxy.size.width * 0.36, height: height)
                    .clipped()
                    .overlay(alignment: .bottomTrailing) { statusChip }
                    .overlay(alignment: .topTrailing) { if card.ai && card.cover != nil { AiLabel(compact: true).padding(6) } }
                    .overlay(alignment: .topLeading) { if card.ticket { ticketBadge } }
                    .overlay(alignment: .topLeading) {
                        if GuestPreviewLabel.enabled,
                           model.fixtures.events.contains(where: { $0.id == card.id }) ||
                           model.fixtures.spaces.contains(where: { $0.id == card.id }) {
                            GuestPreviewLabel(overlay: true).padding(8)
                        }
                    }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(height: height)
        .background(hovered ? theme.accentSoft : theme.surface)
        .animation(reduced ? nil : CollectionLayout.hover, value: hovered)
        .onHover { hovered = $0 }
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
    }

    @ViewBuilder
    private var fallbackPicture: some View {
        if let url = card.mapImage {
            CatalogMapImage(url: url, label: card.approximateLocation ? L10n.Places.mapOfArea : L10n.Places.mapOfLocation,
                            background: theme.surfaceSoft) {
                DemoPicture(key: pictureKey)
            }
        } else {
            DemoPicture(key: pictureKey)
        }
    }

    private var ticketBadge: some View {
        Text(ConferenceText.ticketRequired)
            .font(.lexendFixed(large ? 11.2 : 9.6, .bold))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 6.4).padding(.vertical, 2.4)
            .background(Capsule().fill(theme.accentSoft))
            .padding(8)
            .accessibilityIdentifier("ticket-badge-\(card.id)")
    }

    @ViewBuilder
    private var statusChip: some View {
        if let status = card.status {
            Text(status)
                .font(.lexendFixed(large ? 11.2 : 9.6, .bold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 6.4).padding(.vertical, 2.4)
                .background(Capsule().fill(theme.accent))
                .padding(8)
        }
    }

    private var content: some View {
        // 2pt gaps between the three blocks only (web flex gap): a stack spacing would also
        // count the spacer, and 11 + 43 + 2 + 40 + 2 + 20 + 11 must fit the 130pt phone card or
        // the title is cut to one line.
        VStack(alignment: .leading, spacing: 0) {
            Text(SearchHighlight.text(card.title, query: query, theme: theme))
                .font(.lexend(16.8, .bold))
                .strikethrough(card.cancelled)
                .lineSpacing(1)
                .lineLimit(2)
                .foregroundStyle(theme.ink)
                .layoutPriority(1)
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let detail = card.searchDetails.first(where: { SearchText.matches(query, $0) }) {
                Text(SearchHighlight.text(detail, query: query, theme: theme))
                    .font(.lexend(12)).lineLimit(1)
            }
            Text(verbatim: "\(card.line1)\n\(card.line2)") // i18n-ignore: card fields
                .font(.lexend(16))
                .lineLimit(2)
                .foregroundStyle(theme.ink)
                .padding(.top, 2)
            Spacer(minLength: 2)
            bottomRow
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, large ? 16 : 11)
        .padding(.horizontal, large ? 24 : 16)
    }

    /// Faces and the space name take the width that is left (the name truncates with an
    /// ellipsis); the star and Join/Leave buttons keep their own size with a fixed gap, so the
    /// label can never run under them on any card variant or phone size.
    private var bottomRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            familiar
                .frame(maxWidth: .infinity, alignment: .leading)
            if let joinable {
                JoinButton(event: joinable, compact: true)
                    .fixedSize()
                    .layoutPriority(2)
                    .frame(height: large ? 30 : 20, alignment: .bottom)
                    .offset(y: 2)
            }
        }
    }

    private var familiar: some View {
        HStack(spacing: large ? 8 : 6) {
            if !card.faces.isEmpty {
                HStack(spacing: -faceSize / 2) {
                    ForEach(card.faces.indices, id: \.self) { index in
                        PersonPhoto(person: card.faces[index], size: faceSize)
                            .overlay(Circle().strokeBorder(theme.page, lineWidth: 1))
                    }
                }
            }
            Text(card.label)
                .font(.lexend(large ? 14 : 12))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityIdentifier("card-label-\(card.id)")
        }
        .frame(minHeight: large ? 30 : 20, alignment: .leading)
    }
}
