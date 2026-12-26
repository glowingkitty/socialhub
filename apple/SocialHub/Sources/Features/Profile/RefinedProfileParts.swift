// The person's page in the refined design: the three buttons under the name, "How do you know …" and the
// card with the place where you met.
//
// Web counterparts: frontend/src/lib/components/ActionRow.tsx, RelationSheet.tsx, MetCard.tsx,
// PlaceKindPicture.tsx, ReachIcon.tsx
import SwiftUI
import SocialHubKit

extension Theme {
    /// The colour of a person's page; beside the list it stands out from the page's own.
    func profileGround(beside: Bool) -> Color {
        beside && RefinedDesign.isOn ? page.mix(with: surface, by: 0.45) : page
    }
}

/// The main button between two round ones. Unlike `RefinedActionRow` the sides can be any button.
struct ProfileActionRow<Leading: View, Main: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let main: () -> Main
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 12) {
                main()
                HStack(spacing: 12) { leading(); trailing() }
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 12) { leading(); main(); trailing() }
                .frame(maxWidth: .infinity)
        }
    }
}

/// Close friends: the filled heart. People you've met: the bar's filled people.
struct ProfileReachIcon: View {
    let relation: ProfileRelation
    let size: CGFloat

    var body: some View {
        if relation == .closeFriend { RefinedIcon(.heart, size: size, filled: true) } else { IconView(.people, size: size) }
    }
}

struct ProfileRelationButton: View {
    @Environment(\.theme) private var theme
    let relation: ProfileRelation
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ProfileReachIcon(relation: relation, size: 28)
                .foregroundStyle(theme.accent)
                .frame(width: RefinedTokens.actionButton, height: RefinedTokens.actionButton)
                .background(Circle().fill(theme.accentSoft))
                .contentShape(Circle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.People.knowButton(status: relation.name))
        .accessibilityIdentifier("profile-relation")
    }
}

/// "How do you know Lena?": one tap chooses and closes.
struct ProfileRelationSheet: View {
    @Environment(\.theme) private var theme
    let portrait: AnyView
    let name: String
    let relation: ProfileRelation
    /// Quiet actions below: remove, report, share, catch-up reminders.
    let actions: [RefinedAction]
    let choose: (ProfileRelation) -> Void
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: L10n.People.knowTitle(name: name), portrait: portrait,
                     identifier: "relation-sheet", close: close) {
            VStack(spacing: 18) {
                HStack(spacing: 12) {
                    choice(.closeFriend)
                    choice(.met)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 26) { quiet }
                    VStack(spacing: 0) { quiet }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func choice(_ value: ProfileRelation) -> some View {
        let on = relation == value
        return Button {
            choose(value)
            close()
        } label: {
            VStack(spacing: 8) {
                ProfileReachIcon(relation: value, size: 40).foregroundStyle(on ? theme.inverse : theme.accent)
                Text(value.name).font(.lexend(17, .semibold)).foregroundStyle(on ? theme.inverse : theme.ink)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 20).padding(.bottom, 18).padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .background(on ? theme.accent : theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("relation-\(value.rawValue)")
    }

    private var quiet: some View {
        ForEach(actions, id: \.identifier) { item in
            Button {
                close()
                // The sheet slides away before the next question opens.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(RefinedSheetPhase.duration + 0.1))
                    item.action()
                }
            } label: {
                HStack(spacing: 7) {
                    RefinedIcon(item.icon, size: 18)
                    Text(item.label).font(.lexend(15, .medium))
                }
                .foregroundStyle(theme.ink.opacity(0.8))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier(item.identifier)
        }
    }
}

/// "You met here in June 2025, Neighbourhood Garden", under the name.
struct RefinedMetCard: View {
    @Environment(\.theme) private var theme
    let place: MeetingPlace
    let edit: () -> Void

    private var when: String {
        guard let when = MeetingDate.when(place.date) else { return L10n.People.metHere }
        return when.relative ? L10n.People.metHereWhen(when: when.text) : L10n.People.metHereIn(when: when.text)
    }

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 12) {
                MetPicture(place: place, disc: 30)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text(when).font(RefinedText.small).foregroundStyle(theme.muted)
                    Text(place.name).font(.lexend(15, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                }
                RefinedIcon(.pencil, size: 18).foregroundStyle(theme.accent).padding(.leading, 4)
            }
            .padding(6)
            .padding(.trailing, 10)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .combine)
        .accessibilityHint(L10n.People.metHereChange)
        .accessibilityIdentifier("profile-met-at")
    }
}

/// About me of someone else: interests, then their words, where they're from, gender and languages.
struct RefinedAbout: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let person: Person
    let met: Bool
    let details: PeopleFilterProfile
    let text: String

    /// The home city with its country first; the city from the filters only when no home city is known.
    private var from: String? {
        let home = OwnAbout.city(person, connected: met)
        return OwnAbout.fromLine(city: home.isEmpty ? details.city ?? "" : home, country: home.isEmpty ? nil : person.country)
    }
    private var gender: String? {
        guard let gender = details.gender, gender.kind != .preferNotToSay else { return nil }
        return gender.description ?? gender.kind.label
    }
    private var languages: String? { details.languages.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") } }

    var body: some View {
        let interests = Interests.visible(person, own: false, met: met)
        let words = text.isEmpty ? person.tagline : text
        VStack(alignment: .leading, spacing: 26) {
            if !interests.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    RefinedSectionHeader(icon: .sparkles, title: L10n.Interests.title)
                    InterestChipsView(items: interests, mine: model.myInterestKeys, own: false)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                RefinedSectionHeader(icon: .text, title: L10n.Shell.description)
                // The line under the name in today's look.
                if !text.isEmpty, !person.tagline.isEmpty, person.tagline != text { paragraph(person.tagline) }
                if words.isEmpty {
                    quiet(OwnAbout.empty(firstName: ProfileInfo.firstName(person.name), own: false)).accessibilityIdentifier("profile-about-empty")
                } else {
                    paragraph(words).accessibilityIdentifier("profile-about-text")
                }
                if let from { quiet(from).accessibilityIdentifier("profile-about-city") }
                if let gender { quiet(gender) }
                if let languages { quiet(languages) }
                if !met { quiet(L10n.Profile.contactDetailsAfterAccept) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func paragraph(_ value: String) -> some View {
        Text(value).font(RefinedText.body).lineSpacing(5).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
    }

    private func quiet(_ value: String) -> some View {
        Text(value).font(.lexend(15)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// Where you met, as a picture: the event's or space's own, else a coloured piece of map.
struct MetPicture: View {
    @Environment(AppModel.self) private var model
    let place: MeetingPlace
    var disc: CGFloat = 32
    var onLook: ((PictureLook?) -> Void)? = nil

    var body: some View {
        if let pictures = model.metPictures(place) {
            GatheringPicture(pictures: pictures, thumbnail: disc < 60, onLook: onLook).accessibilityHidden(true)
        } else {
            PlaceKindPicture(kind: place.category, disc: disc, seed: place.name)
        }
    }
}

/// A place without a photo: a coloured piece of map with an icon for its kind. Fills its frame.
struct PlaceKindPicture: View {
    let kind: String?
    var disc: CGFloat = 72
    /// Moves the streets, so that places beside each other don't look alike.
    var seed = ""

    var body: some View {
        let look = PlacePictures.look(kind)
        ZStack {
            Color.hex(look.ground)
            Canvas { context, size in
                let scale = max(size.width / 640, size.height / 320)
                let shift = PlacePictures.shift(seed)
                context.translateBy(x: (size.width - 640 * scale) / 2, y: (size.height - 320 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: shift, y: (shift / 3).rounded(.down))
                var blocks = Path()
                for block in [CGRect(x: -90, y: -60, width: 210, height: 130), CGRect(x: 170, y: -60, width: 130, height: 120),
                              CGRect(x: 420, y: -90, width: 340, height: 140), CGRect(x: -90, y: 130, width: 180, height: 120),
                              CGRect(x: 470, y: 210, width: 290, height: 210), CGRect(x: 150, y: 260, width: 150, height: 160)] {
                    blocks.addRect(block)
                }
                context.fill(blocks, with: .color(.hex(look.block).opacity(0.55)))
                let road = GraphicsContext.Shading.color(.hex(look.road))
                var wide = Path()
                wide.move(to: CGPoint(x: -100, y: 300))
                wide.addCurve(to: CGPoint(x: 320, y: 190), control1: CGPoint(x: 60, y: 210), control2: CGPoint(x: 190, y: 260))
                wide.addCurve(to: CGPoint(x: 760, y: 90), control1: CGPoint(x: 450, y: 120), control2: CGPoint(x: 560, y: 60))
                context.stroke(wide, with: road, lineWidth: 34)
                var streets = Path()
                streets.move(to: CGPoint(x: 130, y: -60)); streets.addLine(to: CGPoint(x: 130, y: 420))
                streets.move(to: CGPoint(x: 410, y: -60))
                streets.addCurve(to: CGPoint(x: 400, y: 420), control1: CGPoint(x: 380, y: 90), control2: CGPoint(x: 440, y: 200))
                streets.move(to: CGPoint(x: -100, y: 98)); streets.addLine(to: CGPoint(x: 760, y: 98))
                context.stroke(streets, with: road, lineWidth: 16)
                var lanes = Path()
                lanes.move(to: CGPoint(x: -100, y: 190)); lanes.addLine(to: CGPoint(x: 130, y: 190))
                lanes.move(to: CGPoint(x: 560, y: -60)); lanes.addLine(to: CGPoint(x: 560, y: 420))
                lanes.move(to: CGPoint(x: 300, y: -60)); lanes.addLine(to: CGPoint(x: 300, y: 98))
                context.stroke(lanes, with: road, lineWidth: 8)
            }
            Circle().fill(Color.hex(0xfff3e4))
                .frame(width: disc, height: disc)
                .shadow(color: .black.opacity(0.35), radius: disc / 8, y: max(2, disc / 12))
                .overlay { RefinedIcon(look.icon, size: (disc / 2).rounded(), lineWidth: 2.1).foregroundStyle(Color.hex(look.block)) }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}
