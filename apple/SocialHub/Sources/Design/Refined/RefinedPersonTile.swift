// A person as a square picture with name and one line on it, and the grid of such tiles. `compact` is the
// small tile without the line (rows of faces in a sheet).
//
// Web counterparts: frontend/src/lib/components/ProfileCard.tsx, ProfileCard.css, PersonGrid.tsx (refined)
import SwiftUI
import SocialHubKit

struct RefinedPersonTile<Picture: View>: View {
    let name: String
    var note: String? = nil
    var compact = false
    /// What VoiceOver says, e.g. `L10n.People.a11yViewProfile(name:)`.
    let label: String
    var value = ""
    var identifier = ""
    let action: () -> Void
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        Button(action: action) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        picture()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .overlay(alignment: .bottom) { caption(width: proxy.size.width) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: compact ? 16 : RefinedTokens.radius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHint(note ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier(identifier)
    }

    private func caption(width: CGFloat) -> some View {
        let size = Sizes(width: width, compact: compact)
        return VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.lexend(size.name, .semibold)).lineLimit(compact ? 1 : 2)
            if let note, !compact { Text(note).font(.lexend(size.note)).lineLimit(1).opacity(0.92) }
        }
        .minimumScaleFactor(0.7)
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: size.top, leading: size.side, bottom: size.bottom, trailing: size.side))
        .background { LinearGradient(colors: [.black.opacity(0), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom) }
    }

    /// A tile's text follows the tile (web container queries), and then the system's text size.
    private struct Sizes {
        let name, note, top, side, bottom: CGFloat

        init(width: CGFloat, compact: Bool) {
            if compact {
                name = min(17, max(12.8, width * 0.13)); note = 0; top = 16; side = 8; bottom = 7
            } else if width < 230 {
                name = 17; note = 13; top = 28; side = 14; bottom = 12
            } else {
                name = width < 340 ? 20 : 24; note = width < 340 ? 14 : 16; top = 48; side = 20; bottom = 18
            }
        }
    }
}

extension RefinedPersonTile where Picture == RefinedPersonPicture {
    /// A person of the app, with the same words and identifier as today's card.
    init(person: Person, note: String? = nil, compact: Bool = false, action: @escaping () -> Void) {
        self.init(name: person.name, note: note, compact: compact, label: L10n.People.a11yViewProfile(name: person.name),
                  value: PersonPhotoState.value(id: person.id, avatar: person.avatar),
                  identifier: "person-\(person.id)", action: action) { RefinedPersonPicture(person: person) }
    }
}

/// A person's picture filling its frame, sharp for the drawn size.
struct RefinedPersonPicture: View {
    @Environment(AppModel.self) private var model: AppModel?
    let person: Person

    var body: some View {
        if ProfileImageStore.isPath(person.avatar) {
            SizedProfileImageFill(live: model?.guest.live, person: person.id, shown: person.avatar, size: .medium, sharpness: 1)
        } else {
            PersonPhotoFill(person: person)
        }
    }
}

/// Two tiles in a row, three from 576 points.
struct RefinedTileGrid<Content: View>: View {
    @State private var width: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: width >= 576 ? 3 : 2), spacing: 12) { content() }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
