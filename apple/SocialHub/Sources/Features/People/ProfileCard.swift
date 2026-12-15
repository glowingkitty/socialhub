// The square People card (180pt on a phone, 14pt corners). Two styles from the demo menu:
// - "Full portrait · reveal background" (default): the portrait fills the card; while the
//   card is pressed it shrinks to the bottom-left avatar (49%, rounded except the
//   bottom-left corner, white 50% ring) and reveals the cover photo behind it.
// - "Background with portrait": the cover photo in black and white (colour while pressed)
//   with the round bottom-left avatar.
// The name sits at the bottom left in white (larger bold first name on People cards).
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
    var firstNameOnly = false
    var compact = false
    let action: () -> Void

    var body: some View {
        // Web PeoplePage: `dummy={guestPreview && isDemoFiller(person)}` (filler is marked in AppModel.shown).
        let dummy = GuestPreviewLabel.enabled &&
            (DemoFiller.isDemoFiller(person) || model.fixtures.people.contains { $0.id == person.id })
        Button(action: action) { Color.clear }
            .buttonStyle(ProfileCardStyle(person: person, portraitReveal: portraitReveal, hovered: hovered, firstNameOnly: firstNameOnly, compact: compact))
            .overlay(alignment: .topLeading) {
                if dummy { GuestPreviewLabel(overlay: true).padding(8).allowsHitTesting(false) }
            }
            .onPinchOpen(enabled: !compact, action)
            .onHover { hovered = $0 }
            .accessibilityLabel(L10n.People.a11yViewProfile(name: person.name) + (person.avatarAi == true ? ProfileImageCopy.cardAiSuffix : "")
                                + (ProfileBackgrounds.shown(for: person)?.ai == true ? ProfileImageCopy.cardBackgroundAiSuffix : "")
                                + (dummy ? L10n.People.a11yDummySuffix : ""))
            .accessibilityValue(person.guest == true ? L10n.Profile.guestTag : PersonPhotoState.value(id: person.id, avatar: person.avatar))
            .accessibilityIdentifier("person-\(person.id)")
    }
}

/// Drives the reveal from the press state (web `:active`, `:hover` and `:focus-visible`).
struct ProfileCardStyle: ButtonStyle {
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let portraitReveal: Bool

    let hovered: Bool
    var firstNameOnly = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        ProfileCardFace(person: person, portraitReveal: portraitReveal, revealed: configuration.isPressed || hovered, firstNameOnly: firstNameOnly, compact: compact)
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
    /// Every People card (saved contacts, directory entries, dummies) shows the large profile
    /// picture by default; pointer hover (iPad, Mac) shrinks it into the corner to reveal the
    /// background from the shared resolver (`CardCover`). Touch keeps the large picture.
    private var showsLargePortrait: Bool { portraitReveal }
    let revealed: Bool
    var firstNameOnly = false
    var compact = false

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
            if !showsLargePortrait {
                CardCover(person: person)
                    .grayscale(ProfileBackgrounds.shown(for: person) == nil ? 0 : 1)
                    .frame(width: side, height: side)
                    .clipped()
                    .opacity(revealed ? 0 : 1)
            }
            shade(from: 0.25)
            portrait(side: side)
            if showsLargePortrait {
                shade(from: 0.35).opacity(revealed ? 0 : 1)
            }
            if ProfileBackgrounds.shown(for: person)?.ai == true {
                // A background labelled AI generated: icon only, centred at the card's top; where
                // the picture covers the background at rest, it shows with it (web `.background-ai`).
                AiLabel(compact: true)
                    .padding(.top, 8)
                    .frame(width: side, height: side, alignment: .top)
                    .opacity(showsLargePortrait && !revealed ? 0 : 1)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("profile-card-background-ai")
            }
            let inset: CGFloat = large ? 14 : 10
            // The picture's centre: the card's centre while the picture fills it, else the 49%
            // avatar's centre at the bottom left (web `--pic-centre`).
            let pictureCentre = side * (showsLargePortrait && !revealed ? 0.5 : 0.245)
            VStack(alignment: .leading, spacing: 3) {
                if person.avatarAi == true {
                    // A public profile picture labelled AI generated: icon only, centred under the
                    // picture, just above the name (web `.identity .portrait-ai`).
                    AiLabel(compact: true)
                        .padding(.leading, max(0, pictureCentre - 14 - inset))
                        .accessibilityIdentifier("profile-card-portrait-ai")
                }
                Text(SearchHighlight.text(firstNameOnly ? ProfileInfo.firstName(person.name) : person.name, query: query, theme: theme))
                    .font(.lexend(nameSize(side: side), .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                if person.guest == true {
                    Text(L10n.Profile.guestTag).font(.lexend(12)).foregroundStyle(.white)
                        .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                }
            }
            .padding(inset)
            .frame(maxWidth: .infinity, alignment: .bottomLeading)
            .accessibilityHidden(true)
        }
        .frame(width: side, height: side)
    }

    private func nameSize(side: CGFloat) -> CGFloat {
        if compact { return min(20, max(12.8, side * 0.13)) }
        if firstNameOnly { return min(32, max(18, side * 0.11)) }
        return side >= 240 ? 16.8 : 12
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
        let rounded = !showsLargePortrait || revealed
        let radius: CGFloat = rounded ? size / 2 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 0,
                                           bottomTrailingRadius: radius, topTrailingRadius: radius, style: .circular)
        let scale: CGFloat = showsLargePortrait && !revealed ? 1 / 0.49 : 1
        return CardAvatar(person: person)
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.stroke(Color.white.opacity(0.5), lineWidth: 2).opacity(rounded ? 1 : 0))
            .scaleEffect(scale, anchor: .bottomLeading)
    }
}

/// A stored background or generated cover. The portrait always has its own layer.
struct CardCover: View {
    let person: Person

    var body: some View {
        ProfileBackgroundSurface(display: ProfileBackgrounds.display(id: person.id, background: ProfileBackgrounds.shown(for: person)),
                                 isHeader: false, placeholderKey: "cover/\(person.id)") // i18n-ignore: cache key
    }
}

/// Profile photo: the contact's stored photo, the contact's initials, or the fixture photo.
/// Decoded at the full card size because the portrait style draws it scaled up ×2.04.
struct CardAvatar: View {
    @Environment(AppModel.self) private var model: AppModel?
    let person: Person
    var body: some View {
        if ProfileImageStore.isPath(person.avatar) {
            // A real account's picture fills most of the card: its medium size (≈1024 px, for
            // the iPad's and Mac's ≈420 pt tiles at 2×), decoded at the drawn size ×2.04
            // (docs/specs/profile-images.md "Sizes"; web ProfileCard useAvatarSrc).
            SizedProfileImageFill(live: model?.guest.live, person: person.id, shown: person.avatar, size: .medium,
                                  sharpness: 1 / 0.49)
        } else {
            PersonPhotoFill(person: person, sharpness: 1 / 0.49)
        }
    }
}
