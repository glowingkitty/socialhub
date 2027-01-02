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
    /// Under the name: what is still to do with someone just scanned.
    var note: String? = nil
    let action: () -> Void

    var body: some View {
        // Web PeoplePage: `dummy={guestPreview && isDemoFiller(person)}` (filler is marked in AppModel.shown).
        let dummy = GuestPreviewLabel.enabled &&
            (DemoFiller.isDemoFiller(person) || model.fixtures.people.contains { $0.id == person.id })
        Button(action: action) { Color.clear }
            .buttonStyle(ProfileCardStyle(person: person, portraitReveal: portraitReveal, hovered: hovered, firstNameOnly: firstNameOnly, compact: compact, note: note))
            .overlay(alignment: .topLeading) {
                if dummy { GuestPreviewLabel(overlay: true).padding(8).allowsHitTesting(false) }
            }
            .onPinchOpen(enabled: !compact, action)
            .onHover { hovered = $0 }
            .accessibilityLabel(L10n.People.a11yViewProfile(name: person.name) + (dummy ? L10n.People.a11yDummySuffix : ""))
            .accessibilityValue(note ?? (person.guest == true ? L10n.Profile.guestTag : PersonPhotoState.value(id: person.id, avatar: person.avatar)))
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
    var note: String? = nil

    func makeBody(configuration: Configuration) -> some View {
        ProfileCardFace(person: person, portraitReveal: portraitReveal, revealed: configuration.isPressed || hovered, firstNameOnly: firstNameOnly, compact: compact, note: note)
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
    var note: String? = nil

    private static let shadeColor = Color.hex(0x171717, alpha: 0xaa)
    private var radius: CGFloat { RefinedDesign.isOn ? (compact ? 16 : RefinedTokens.radius) : 14 }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    face(side: proxy.size.width)
                }
            }
            .background(theme.surfaceStrong)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: RefinedDesign.isOn ? .clear : theme.shadow, radius: 9, x: 0, y: 5)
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
            if !RefinedDesign.isOn { shade(from: 0.25) }
            portrait(side: side)
            if showsLargePortrait && !RefinedDesign.isOn {
                shade(from: 0.35).opacity(revealed ? 0 : 1)
            }
            if RefinedDesign.isOn { refinedCaption(side: side) } else { caption(large: large, side: side) }
        }
        .frame(width: side, height: side)
    }

    private func caption(large: Bool, side: CGFloat) -> some View {
        let inset: CGFloat = large ? 14 : 10
        return VStack(alignment: .leading, spacing: 3) {
            Text(SearchHighlight.text(firstNameOnly ? ProfileInfo.firstName(person.name) : person.name, query: query, theme: theme))
                .font(.lexend(nameSize(side: side), .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black, radius: 1.5, x: 0, y: 1)
            if let line = note ?? (person.guest == true ? L10n.Profile.guestTag : nil) {
                Text(line).font(.lexend(12)).foregroundStyle(.white)
                    .shadow(color: .black, radius: 1.5, x: 0, y: 1)
            }
        }
        .padding(inset)
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .accessibilityHidden(true)
    }

    /// Name on a dark fade; the sizes follow the card (web container queries).
    private func refinedCaption(side: CGFloat) -> some View {
        let step = side < 230 ? 0 : side < 340 ? 1 : 2
        let name: CGFloat = compact ? min(17, max(12.8, side * 0.13)) : [17, 20, 24][step]
        let edge = compact ? EdgeInsets(top: 16, leading: 8, bottom: 7, trailing: 8)
            : step == 0 ? EdgeInsets(top: 28, leading: 14, bottom: 12, trailing: 14) : EdgeInsets(top: 48, leading: 20, bottom: 18, trailing: 20)
        return VStack(alignment: .leading, spacing: 0) {
            Text(SearchHighlight.text(firstNameOnly ? ProfileInfo.firstName(person.name) : person.name, query: query, theme: theme))
                .font(.lexend(name, .semibold))
                .lineLimit(compact ? 1 : 2)
                .multilineTextAlignment(.leading)
            if let line = note ?? (person.guest == true ? L10n.Profile.guestTag : nil) {
                Text(line).font(.lexend([13, 14, 16][step])).lineLimit(1)
            }
        }
        .minimumScaleFactor(0.7)
        .foregroundStyle(.white)
        .padding(edge)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { LinearGradient(colors: [.black.opacity(0), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom) }
        .accessibilityHidden(true)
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
