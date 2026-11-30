// The square People card (180pt on a phone, 14pt corners). Two styles from the demo menu:
// - "Full portrait · reveal background" (default): the portrait fills the card; while the
//   card is pressed it shrinks to the bottom-left avatar (49%, rounded except the
//   bottom-left corner, white 50% ring) and reveals the cover photo behind it.
// - "Background with portrait": the cover photo in black and white (colour while pressed)
//   with the round bottom-left avatar.
// The name sits at the bottom left in white (12pt bold; 16.8pt on cards ≥ 240pt).
// Saved contacts show their stored photo (portrait and cover, like the web), else the web's
// initials placeholder. The card's accessibility value is "photo" or "initials".
// Behind the card: the background this viewer sees with its card crop (real accounts; demo
// people their cover, centred); real people without one show the surface colour.
//
// Web counterparts: frontend/src/lib/components/ProfileCard.tsx, ProfileCard.css,
// frontend/src/lib/profile-backgrounds.ts (backgroundOf, cropStyle),
// frontend/src/lib/contact-cards.ts (placeholder avatar/cover),
// frontend/src/lib/demo-filler.ts (dummy label)
import SwiftUI
import SocialHubKit

struct ProfileCardButton: View {
    @Environment(AppModel.self) private var model
    @State private var hovered = false
    let person: Person
    let portraitReveal: Bool
    let action: () -> Void

    var body: some View {
        // Web PeoplePage: `dummy={guestPreview && isDemoFiller(person)}` (filler is marked in AppModel.shown).
        let dummy = GuestPreviewLabel.enabled &&
            (DemoFiller.isDemoFiller(person) || model.fixtures.people.contains { $0.id == person.id })
        Button(action: action) { Color.clear }
            .buttonStyle(ProfileCardStyle(person: person, portraitReveal: portraitReveal, hovered: hovered))
            .overlay(alignment: .topLeading) {
                if dummy { GuestPreviewLabel(overlay: true).padding(8).allowsHitTesting(false) }
            }
            .onPinchOpen(action)
            .onHover { hovered = $0 }
            .accessibilityLabel("View \(person.name)'s profile" + (person.avatarAi == true ? ProfileImageCopy.cardAiSuffix : "")
                                + (dummy ? ", dummy profile" : ""))
            .accessibilityValue(PersonPhotoState.value(id: person.id, avatar: person.avatar))
            .accessibilityIdentifier("person-\(person.id)")
    }
}

/// Drives the reveal from the press state (web `:active`, `:hover` and `:focus-visible`).
struct ProfileCardStyle: ButtonStyle {
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let portraitReveal: Bool

    let hovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        ProfileCardFace(person: person, portraitReveal: portraitReveal, revealed: configuration.isPressed || hovered)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : Motion.press, value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ProfileCardFace: View {
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let portraitReveal: Bool
    let revealed: Bool

    private static let shadeColor = Color.hex(0x171717, alpha: 0xaa)

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    face(side: proxy.size.width)
                }
            }
            .background(theme.surfaceStrong)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            .animation(reduced ? nil : CollectionLayout.hover, value: revealed)
    }

    private func face(side: CGFloat) -> some View {
        let large = side >= 240
        return ZStack(alignment: .bottomLeading) {
            CardCover(person: person)
                .frame(width: side, height: side)
                .clipped()
            if !portraitReveal, CardCover.hasCover(person) {
                CardCover(person: person)
                    .grayscale(1)
                    .frame(width: side, height: side)
                    .clipped()
                    .opacity(revealed ? 0 : 1)
            }
            shade(from: 0.25)
            portrait(side: side)
            if portraitReveal {
                shade(from: 0.35).opacity(revealed ? 0 : 1)
            }
            Text(SearchHighlight.text(person.name, query: query, theme: theme))
                .font(.lexend(large ? 16.8 : 12, .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                .padding(large ? 14 : 10)
                .frame(maxWidth: .infinity, alignment: .bottomLeading)
                .accessibilityHidden(true)
            if person.avatarAi == true {
                // A public profile picture labelled AI generated: icon only. Where the picture fills
                // the card, top right; on the round avatar, at the circle's top-right edge.
                let edge = side * 0.49 * 0.854 - 14
                AiLabel(compact: true)
                    .padding(portraitReveal ? EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 8)
                             : EdgeInsets(top: 0, leading: edge, bottom: edge, trailing: 0))
                    .frame(width: side, height: side, alignment: portraitReveal ? .topTrailing : .bottomLeading)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: side, height: side)
    }

    private func shade(from start: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: .clear, location: start), .init(color: Self.shadeColor, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }

    /// The avatar: 49% at the bottom left. In the portrait style it rests scaled ×2.04 from
    /// the bottom-left corner (filling the card) and shrinks back while pressed.
    private func portrait(side: CGFloat) -> some View {
        let size = side * 0.49
        let rounded = !portraitReveal || revealed
        let radius: CGFloat = rounded ? size / 2 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 0,
                                           bottomTrailingRadius: radius, topTrailingRadius: radius, style: .circular)
        let scale: CGFloat = portraitReveal && !revealed ? 1 / 0.49 : 1
        return CardAvatar(person: person)
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(0.5), lineWidth: 2).opacity(rounded ? 1 : 0))
            .scaleEffect(scale, anchor: .bottomLeading)
    }
}

/// Cover photo: the contact's stored photo (web uses it as the cover too), or the contact
/// placeholder (grey with a lighter circle top right).
struct CardCover: View {
    let person: Person

    static func isContact(_ person: Person) -> Bool {
        ContactBook.photoId(fromPath: person.cover) != nil || person.id.hasPrefix(PeopleDirectory.contactPrefix)
    }

    /// Something to draw: a contact's photo or placeholder, or a background.
    static func hasCover(_ person: Person) -> Bool { isContact(person) || ProfileBackgrounds.shown(for: person) != nil }

    var body: some View {
        if Self.isContact(person) { contact } else if let background = ProfileBackgrounds.shown(for: person) {
            BackgroundFill(path: background.card, crop: background.crop.card, placeholderKey: "cover/\(person.id)")
        } else {
            // No background: the card's surface colour.
            Color.clear
        }
    }

    @ViewBuilder private var contact: some View {
        if let photoId = ContactBook.photoId(fromPath: person.cover) {
            ContactPhotoFill(photoId: photoId, name: person.name, showsInitials: false)
        } else if person.id.hasPrefix(PeopleDirectory.contactPrefix), person.cover.isEmpty {
            GeometryReader { proxy in
                let side = proxy.size.width
                ZStack(alignment: .topLeading) {
                    Color.hex(0xd9d4cc)
                    Circle().fill(Color.hex(0xebe6de))
                        .frame(width: side * 0.75, height: side * 0.75)
                        .offset(x: side * (250 - 120) / 320, y: side * (70 - 120) / 320)
                }
            }
            .clipped()
        } else {
            WebPhoto(path: person.cover, placeholderKey: "cover/\(person.id)")
        }
    }
}

/// Profile photo: the contact's stored photo, the contact's initials, or the fixture photo.
/// Decoded at the full card size because the portrait style draws it scaled up ×2.04.
struct CardAvatar: View {
    let person: Person
    var body: some View {
        PersonPhotoFill(person: person, sharpness: 1 / 0.49)
    }
}
