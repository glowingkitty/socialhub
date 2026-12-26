// The card of an event or project: picture, date or icon tile, title, one line, who takes part, and one
// button. The whole card opens it; the button works on its own.
//
// Web counterparts: frontend/src/lib/components/ItemCard.tsx, ItemCard.css
import SwiftUI
import SocialHubKit

struct RefinedFace: Identifiable {
    let id: String
    let name: String
    let avatar: String
}

/// The tile at the start of a card: a date ("Oct", "23"), a rating under a star ("4.7") or an icon.
enum RefinedCardTile {
    case date(small: String, large: String)
    case stars(String)
    case icon(LucideIcon)
}

struct RefinedItemCard<Picture: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    /// The list's search: what matched is marked in the title and the details.
    @Environment(\.searchHighlight) private var query
    let title: String
    var meta: String? = nil
    /// Struck through ("Cancelled").
    var metaStruck = false
    var tile: RefinedCardTile? = nil
    /// Over the picture's lower corner ("Online").
    var badges: [String] = []
    var faces: [RefinedFace] = []
    var people: String? = nil
    /// Who can see it, at the end of the last row. `openLabel` says it too.
    var audience: AudienceKind? = nil
    /// Lines a search found that the card doesn't show otherwise.
    var details: [String] = []
    var action: RefinedAction? = nil
    /// Lower pictures in the list column.
    var pictureHeight: CGFloat = 168
    /// What VoiceOver says for the card, including what it shows.
    let openLabel: String
    var identifier = ""
    let open: () -> Void
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: open) { card }
                .buttonStyle(.pressableFlat)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(openLabel)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
                .accessibilityIdentifier(identifier)
            if let action {
                Button(action: action.action) { pill(action) }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(action.name ?? action.label)
                    .accessibilityAddTraits(action.chosen ? .isSelected : [])
                    .accessibilityIdentifier(action.identifier)
                    .padding(12)
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Picture.self != EmptyView.self {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: pictureHeight)
                    .overlay { picture() }
                    .clipped()
                    .overlay(alignment: .bottomTrailing) { badgeRow }
            }
            VStack(alignment: .leading, spacing: 10) {
                head
                ForEach(details, id: \.self) { detail in
                    Text(SearchHighlight.text(detail, query: query, theme: theme))
                        .font(RefinedText.small).foregroundStyle(theme.ink)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                if action != nil || people != nil || !faces.isEmpty || audience != nil { foot }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: RefinedTokens.radius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var badgeRow: some View {
        HStack(spacing: 6) {
            ForEach(badges, id: \.self) { badge in
                Text(badge).font(RefinedText.smallStrong).foregroundStyle(theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(theme.surface, in: Capsule())
            }
        }
        .padding(12)
    }

    private var head: some View {
        HStack(spacing: 12) {
            if let tile { tileView(tile) }
            VStack(alignment: .leading, spacing: 3) {
                Text(SearchHighlight.text(title, query: query, theme: theme)).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                    .lineLimit(textSize.isAccessibilitySize ? 4 : 2)
                if let meta {
                    Text(meta).font(RefinedText.small).strikethrough(metaStruck).foregroundStyle(theme.muted)
                        .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tileView(_ tile: RefinedCardTile) -> some View {
        VStack(spacing: 0) {
            switch tile {
            case .date(let small, let large):
                Text(small).font(RefinedText.smallStrong)
                Text(large).font(.lexend(26, .semibold)).foregroundStyle(theme.ink)
            case .stars(let rating):
                RefinedIcon(.star, size: 17, filled: true)
                Text(rating).font(.lexend(26, .semibold)).foregroundStyle(theme.ink)
            case .icon(let icon):
                RefinedIcon(icon, size: 26)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(theme.accent)
        .padding(4)
        .frame(width: 60)
        .frame(minHeight: 64)
        .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: RefinedTokens.radiusTile, style: .continuous))
    }

    @ViewBuilder private var foot: some View {
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                participants
                HStack { Spacer(minLength: 0); actionRoom }
            }
        } else {
            HStack(spacing: 8) {
                participants
                Spacer(minLength: 0)
                actionRoom
            }
            .frame(minHeight: 40)
        }
    }

    private var participants: some View {
        HStack(spacing: 8) {
            if !faces.isEmpty {
                HStack(spacing: -6) {
                    ForEach(faces.prefix(3)) { face in
                        PersonPhotoFill(id: face.id, name: face.name, avatar: face.avatar)
                            .frame(width: 26, height: 26)
                            .clipShape(Circle())
                            .padding(2)
                            .background(Circle().fill(theme.surface))
                    }
                }
            }
            if let people {
                Text(people).font(RefinedText.small).foregroundStyle(theme.muted)
                    .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
            }
        }
    }

    /// The button lies over the card, so a tap on it never opens the card. This keeps its place free; without a
    /// button there is room for who can see it.
    @ViewBuilder private var actionRoom: some View {
        if let action {
            pill(action).hidden()
        } else if let audience {
            AudienceIconView(kind: audience, size: 18).foregroundStyle(theme.accent)
        }
    }

    private func pill(_ action: RefinedAction) -> some View {
        HStack(spacing: 7) {
            RefinedIcon(action.icon, size: 18)
            Text(action.label).font(.lexend(RefinedTokens.fontTag, .semibold, relativeTo: .subheadline)).lineLimit(1)
        }
        .foregroundStyle(action.chosen ? theme.accent : theme.inverse)
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .background(action.chosen ? theme.accentSoft : theme.accent, in: Capsule())
    }
}

extension RefinedItemCard where Picture == EmptyView {
    /// A card without a picture.
    init(title: String, meta: String? = nil, tile: RefinedCardTile? = nil, faces: [RefinedFace] = [], people: String? = nil,
         action: RefinedAction? = nil, openLabel: String, identifier: String = "", open: @escaping () -> Void) {
        self.init(title: title, meta: meta, tile: tile, badges: [], faces: faces, people: people, action: action,
                  openLabel: openLabel, identifier: identifier, open: open) { EmptyView() }
    }
}
