// The square People card (180pt on a phone, 14pt corners). Two styles from the demo menu:
// - "Full portrait · reveal background" (default): the portrait fills the card; while the
//   card is pressed it shrinks to the bottom-left avatar (49%, rounded except the
//   bottom-left corner, white 50% ring) and reveals the cover photo behind it.
// - "Background with portrait": the cover photo in black and white (colour while pressed)
//   with the round bottom-left avatar.
// The name sits at the bottom left in white (12pt bold; 16.8pt on cards ≥ 240pt).
// Saved contacts without a photo get the web's initials placeholder.
//
// Web counterparts: frontend/src/lib/components/ProfileCard.tsx, ProfileCard.css,
// frontend/src/lib/contact-cards.ts (placeholder avatar/cover)
import SwiftUI
import SocialHubKit

struct ProfileCardButton: View {
    let person: Person
    let portraitReveal: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { Color.clear }
            .buttonStyle(ProfileCardStyle(person: person, portraitReveal: portraitReveal))
            .accessibilityLabel("View \(person.name)'s profile")
            .accessibilityIdentifier("person-\(person.id)")
    }
}

/// Drives the reveal from the press state (web `:active`, `:hover` and `:focus-visible`).
struct ProfileCardStyle: ButtonStyle {
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let portraitReveal: Bool

    func makeBody(configuration: Configuration) -> some View {
        ProfileCardFace(person: person, portraitReveal: portraitReveal, revealed: configuration.isPressed)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : Motion.press, value: configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ProfileCardFace: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let portraitReveal: Bool
    let revealed: Bool

    /// cubic-bezier(0.2, 0.8, 0.2, 1) 240 ms (web transform transition).
    private static let reveal = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)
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
            .animation(reduced ? nil : Self.reveal, value: revealed)
    }

    private func face(side: CGFloat) -> some View {
        let large = side >= 240
        return ZStack(alignment: .bottomLeading) {
            CardCover(person: person)
                .frame(width: side, height: side)
                .clipped()
            if !portraitReveal {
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
            Text(person.name)
                .font(.lexend(large ? 16.8 : 12, .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                .padding(large ? 14 : 10)
                .frame(maxWidth: .infinity, alignment: .bottomLeading)
                .accessibilityHidden(true)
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

/// Cover photo, or the contact placeholder (grey with a lighter circle top right).
struct CardCover: View {
    let person: Person
    var body: some View {
        if person.id.hasPrefix(PeopleDirectory.contactPrefix), person.cover.isEmpty {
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
            WebPhoto(path: person.cover)
        }
    }
}

/// Profile photo, or the contact's initials placeholder.
struct CardAvatar: View {
    let person: Person
    var body: some View {
        if person.id.hasPrefix(PeopleDirectory.contactPrefix), person.avatar.isEmpty {
            ContactInitials(name: person.name)
        } else {
            WebPhoto(path: person.avatar)
        }
    }
}

/// Initials on the warm grey placeholder (web `placeholderAvatar`: 58/160 semibold).
struct ContactInitials: View {
    let name: String
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.hex(0xeee6d9)
                Text(PeopleDirectory.initials(name))
                    .font(.lexendFixed(max(8, proxy.size.width * 58 / 160), .semibold))
                    .foregroundStyle(Color.hex(0x6b5d50))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .accessibilityHidden(true)
    }
}
