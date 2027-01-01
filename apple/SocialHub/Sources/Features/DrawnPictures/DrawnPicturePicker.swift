// The picture step without a photo, for Lockdown mode (docs/specs/drawn-pictures.md, screens
// approved by Marco on 1 Jan 2027): an animal or a thing, or a drawn person. The app offers an
// animal or a thing by itself; a person is only ever the one somebody tapped.
//
// Web counterparts: frontend/src/lib/components/DrawnPicturePicker.tsx, DrawnPictureTop.tsx,
// DrawnPicturePicker.css
import SwiftUI
import SocialHubKit

/// The two widths the boards have besides the phone.
enum DrawnLayout {
    case phone, tablet, laptop

    init(width: CGFloat) { self = width >= 1000 ? .laptop : width >= 600 ? .tablet : .phone }
    var band: CGFloat { switch self { case .phone: 150; case .tablet: 280; case .laptop: 126 } }
    var top: CGFloat { switch self { case .phone: 215; case .tablet: 355; case .laptop: 201 } }
    var column: CGFloat { self == .phone ? 390 : 440 }
    func round(_ editor: Bool) -> CGFloat { (self == .phone ? 142 : 162) - (editor ? 10 : 0) }
    /// From the top of the screen to the round picture.
    func roundTop(_ editor: Bool) -> CGFloat { (self == .phone ? 79 : self == .tablet ? 199 : 45) + (editor ? 5 : 0) }
}

/// The lower edge of the band: part of a wide ellipse (web `clip-path: ellipse(72% 100% at 50% 0)`).
private struct BandShape: Shape {
    /// The part under the status bar, above the curve.
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let height = rect.height - inset
        return Path(ellipseIn: CGRect(x: rect.midX - rect.width * 0.72, y: rect.minY + inset - height, width: rect.width * 1.44, height: height * 2))
            .intersection(Path(rect))
            .union(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: inset)))
    }
}

/// The patterned band with the round picture on it.
struct DrawnPictureTop: View {
    @Environment(\.theme) private var theme
    let picture: DrawnPicture?
    let layout: DrawnLayout
    var editor = false
    /// The status bar's height: the band goes up behind it.
    var inset: CGFloat = 0

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if let picture { DrawnBanner(picture: picture) } else { theme.surfaceStrong }
            }
            .frame(height: layout.band + inset)
            .clipShape(BandShape(inset: inset))
            .padding(.top, -inset)
            Group {
                if let picture {
                    DrawnPictureFill(picture: picture)
                } else {
                    RefinedIcon(.userRound, size: 56, lineWidth: 1.5).foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.surfaceStrong)
                }
            }
            .clipShape(Circle())
            .padding(6)
            .frame(width: layout.round(editor), height: layout.round(editor))
            .background(Circle().fill(theme.page))
            .padding(.top, layout.roundTop(editor))
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(picture.flatMap { DrawnArt.bundled?.name($0) } ?? "")
            .accessibilityHidden(picture == nil)
            .accessibilityIdentifier("drawn-picture")
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.top, alignment: .top)
    }
}

extension View {
    /// The ring around what is chosen (web: 3px page, 3px accent).
    func drawnRing(_ on: Bool, radius: CGFloat?, theme: Theme) -> some View {
        overlay {
            if on {
                RoundedRectangle(cornerRadius: radius.map { $0 + 4.5 } ?? 1000, style: .continuous)
                    .stroke(theme.accent, lineWidth: 3).padding(-4.5).allowsHitTesting(false)
            }
        }
    }
}

struct DrawnPicturePicker: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    /// The person just met, who will see it; nobody in the profile.
    var seenBy: String?
    /// Lockdown is not on yet: say that using a drawing turns it on.
    var turnsOnLockdown: Bool
    var lockdownInfo: () -> Void
    /// Saves the choice; false when that failed.
    var use: (DrawnPicture) async -> Bool
    /// Back to the normal way, with a picture of the face and without Lockdown.
    var addPicture: () -> Void
    @State private var choice: DrawnPictureChoice
    @State private var editing: DrawnPerson?
    @State private var busy = false
    @State private var failed = false
    @AccessibilityFocusState private var changeFocused: Bool

    /// `order` instead of a new order every time (tests and previews).
    init(saved: DrawnPicture? = nil, seenBy: String? = nil, turnsOnLockdown: Bool = false, order: (things: [DrawnPicture], people: [DrawnPicture])? = nil,
         lockdownInfo: @escaping () -> Void = {}, use: @escaping (DrawnPicture) async -> Bool, addPicture: @escaping () -> Void) {
        let order = order ?? ((DrawnArt.bundled?.thingChoices ?? []).shuffled(), (DrawnArt.bundled?.peopleChoices ?? []).shuffled())
        _choice = State(initialValue: DrawnPictureChoice(things: order.things, people: order.people, saved: saved))
        self.seenBy = seenBy
        self.turnsOnLockdown = turnsOnLockdown
        self.lockdownInfo = lockdownInfo
        self.use = use
        self.addPicture = addPicture
    }

    var body: some View {
        if let editing {
            DrawnPersonEditor(person: editing) { person in
                choice.choose(.person(person))
                self.editing = nil
                changeFocused = true
            }
        } else {
            GeometryReader { space in
                let layout = DrawnLayout(width: space.size.width)
                ScrollView {
                    VStack(spacing: 0) {
                        DrawnPictureTop(picture: choice.picture, layout: layout, inset: space.safeAreaInsets.top)
                        words
                        controls.frame(maxWidth: layout.column)
                        if layout == .phone { Spacer(minLength: 0) }
                        foot.frame(maxWidth: layout.column)
                    }
                    .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(theme.page.ignoresSafeArea())
            .foregroundStyle(theme.ink)
            .disabled(busy)
            .accessibilityElement(children: .contain).accessibilityIdentifier("drawn-picker")
        }
    }

    private var words: some View {
        VStack(spacing: 3) {
            Text(choice.picture.map(DrawnArt.chosenTitle) ?? L10n.Drawings.peopleTitle)
                .font(.lexend(28, .bold, relativeTo: .title)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("drawn-title")
            Text(choice.tab == .people ? L10n.Drawings.peopleNote : seenBy.map { L10n.Drawings.seenBy(name: $0) } ?? L10n.Drawings.seenByPeople)
                .font(.lexend(16)).foregroundStyle(theme.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20).padding(.top, 14)
    }

    private var controls: some View {
        VStack(spacing: 16) {
            HStack(spacing: 4) {
                tab(.things, L10n.Drawings.tabThings)
                tab(.people, L10n.Drawings.tabPeople)
            }
            .padding(4)
            .background(theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityElement(children: .contain).accessibilityLabel(L10n.Drawings.kinds)
            HStack(spacing: 14) {
                ForEach(Array(choice.four.enumerated()), id: \.element) { index, offer in
                    Button { choice.choose(offer) } label: {
                        DrawnPictureFill(picture: offer).aspectRatio(1, contentMode: .fit).clipShape(Circle())
                            .drawnRing(choice.picture == offer, radius: nil, theme: theme)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(DrawnArt.bundled?.name(offer) ?? "")
                    .accessibilityAddTraits(choice.picture == offer ? .isSelected : [])
                    .accessibilityIdentifier("drawn-offer-\(index)")
                }
            }
            .padding(.horizontal, 4).padding(.top, 4)
            let more = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            more {
                small(.shuffle, L10n.Drawings.showOthers, "drawn-others") { choice.showOthers() }
                if choice.tab == .people {
                    small(.palette, L10n.Drawings.changeIt, "drawn-change") { editing = choice.picture?.person }
                        .disabled(choice.picture == nil).opacity(choice.picture == nil ? 0.5 : 1)
                        .accessibilityFocused($changeFocused)
                }
            }
            if turnsOnLockdown { lockdownCard }
        }
        .padding(.horizontal, 20).padding(.top, 18)
    }

    private func tab(_ tab: DrawnPictureChoice.Tab, _ title: String) -> some View {
        let on = choice.tab == tab
        return Button { choice.tab = tab } label: {
            Text(title).font(.lexend(15, .semibold)).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 4)
                .foregroundStyle(on ? theme.inverse : theme.ink)
                .background(on ? theme.accent : .clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("drawn-tab-\(tab.rawValue)")
    }

    private func small(_ icon: LucideIcon, _ title: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) { RefinedIcon(icon, size: 19); Text(title).font(.lexend(15, .semibold)) }
                .padding(.leading, 16).padding(.trailing, 20).padding(.vertical, 6).frame(minHeight: 46)
                .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(identifier)
    }

    private var lockdownCard: some View {
        Button(action: lockdownInfo) {
            HStack(spacing: 13) {
                RefinedIcon(.shield, size: 24).foregroundStyle(Color.hex(0xf6b18e))
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.Drawings.lockdownTitle).font(.lexend(16, .semibold)).foregroundStyle(Color.hex(0xfff1e7))
                    Text(L10n.Drawings.lockdownNote).font(.lexend(14)).foregroundStyle(Color.hex(0xd5e4e6))
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                RefinedIcon(.chevronRight, size: 20).foregroundStyle(Color.hex(0xd5e4e6))
            }
            .padding(.vertical, 16).padding(.horizontal, 17)
            .background(LinearGradient(colors: [.hex(0x24505c), .hex(0x16303a)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("drawn-lockdown")
    }

    private var foot: some View {
        VStack(spacing: 8) {
            if failed { Text(L10n.Drawings.saveFailed).font(.lexend(15)).foregroundStyle(theme.error).multilineTextAlignment(.center).accessibilityIdentifier("drawn-failed") }
            RefinedMainButton(title: choice.picture.map(DrawnArt.useLabel) ?? L10n.Drawings.useThis, icon: .shield, minWidth: 0, maxWidth: .infinity, height: 56, identifier: "drawn-use", action: save)
                .disabled(choice.picture == nil)
            Button(action: addPicture) {
                HStack(spacing: 8) {
                    RefinedIcon(.camera, size: 20).foregroundStyle(theme.accent)
                    Text(L10n.Drawings.addPicture).font(.lexend(15, .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("drawn-add-picture")
        }
        .padding(.horizontal, 20).padding(.vertical, 24)
    }

    private func save() {
        guard let picture = choice.picture, !busy else { return }
        busy = true
        failed = false
        Task {
            failed = !(await use(picture))
            busy = false
        }
    }
}
