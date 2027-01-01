// "Where you met" in the refined design: the place's picture, when, the last places as tiles, and the place
// picker behind the search field. Saved only with "Save", for you.
//
// Web counterparts: frontend/src/lib/components/MetSheet.tsx, MetSheet.css
import SwiftUI
import SocialHubKit

struct MetSheet: View {
    private enum Picking { case list, map }

    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let name: String
    /// Where you are meeting now (the code screen): for whoever scans your code, so without a date.
    let own: Bool
    let store: (MeetingPlace) -> Void
    /// Takes the place away.
    let remove: (() -> Void)?
    let close: () -> Void
    @State private var place: MeetingPlace?
    @State private var date: String?
    @State private var tiles: [MeetingPlace] = []
    @State private var dating = false
    @State private var picking: Picking?
    @State private var look: PictureLook?

    /// `name`: the first name of the person or contact.
    init(name: String = "", own: Bool = false, place: MeetingPlace?, save: @escaping (MeetingPlace) -> Void, remove: (() -> Void)? = nil,
         close: @escaping () -> Void) {
        self.name = name
        self.own = own
        store = save
        self.remove = remove
        self.close = close
        _place = State(initialValue: place)
        _date = State(initialValue: place?.date)
    }

    private var pictured: Bool { place.flatMap { model.metPictures($0) } != nil }
    /// The real map instead of the drawing, only here.
    private var point: GeoPoint? { pictured ? nil : place?.point }
    private var note: String {
        if own { return L10n.Profile.meetingNote }
        if let address = place?.address, !address.isEmpty, !pictured { return L10n.People.metWhereAddress(name: name, address: address) }
        return L10n.People.metWhere(name: name)
    }
    private var tint: Color? {
        guard let place else { return nil }
        if pictured { return look?.tint.map { .hex($0) } }
        return .hex(point == nil ? PlacePictures.look(place.category).ground : 0x26383d)
    }

    var body: some View {
        if let picking {
            PlaceChooser(purpose: .met, allow: PlaceChoiceKind.standard, city: city, startMap: picking == .map,
                         onPick: choose, close: { self.picking = nil })
        } else {
            sheet
        }
    }

    private var city: MeetingPlace? {
        let name = model.state.me.location
        return name.isEmpty ? nil : MeetingPlace(name: name, city: name)
    }

    private var sheet: some View {
        RefinedSheet(title: place?.name ?? (own ? L10n.Profile.meetingWhere : L10n.People.metPlaceNone), note: note, picture: place.map { AnyView(picture($0)) }, pictureHeight: 214,
                     tint: tint, footer: AnyView(buttons), identifier: "met-sheet", close: close) {
            VStack(spacing: 18) {
                if !own { when }
                if dating { MeetingDateField(value: $date).padding(14).modifier(MetField(radius: 22)) }
                if !tiles.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(tiles, id: \.self) { tile($0) }
                        // Always thirds, like the web.
                        ForEach(0..<max(0, 3 - tiles.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 72) }
                    }
                }
                search
            }
        }
        .onAppear { if tiles.isEmpty { tiles = model.metSuggestions(place) } }
    }

    @ViewBuilder private func picture(_ place: MeetingPlace) -> some View {
        if let point {
            MapPreviewView(point: point, fills: true).id(point)
        } else {
            MetPicture(place: place, disc: 72) { look = $0 }
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if let remove {
                Button(action: remove) {
                    Text(L10n.Places.remove).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 18).frame(minHeight: 56)
                        .modifier(MetField(radius: 28))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("met-remove")
            }
            save
        }
    }

    private var save: some View {
        RefinedMainButton(title: L10n.Common.save, icon: .check, identifier: "met-save") {
            guard var next = place else { return }
            next.date = date
            store(next)
            Haptics.success()
            close()
        }
        .disabled(place == nil)
    }

    private var when: some View {
        let text = MeetingDate.precision(date) == .exact ? MeetingDate.detail(date) : MeetingDate.when(date)?.text
        return Button { withAnimation(Motion.small) { dating.toggle() } } label: {
            HStack(spacing: 8) {
                RefinedIcon(.calendar, size: 18).foregroundStyle(theme.accent)
                Text(text ?? L10n.People.metWhenAdd).font(.lexend(15, .semibold))
                RefinedIcon(dating ? .chevronUp : .chevronDown, size: 16)
            }
            .foregroundStyle(theme.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .modifier(MetField(radius: 22))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityValue(dating ? L10n.Common.on : L10n.Common.off)
        .accessibilityIdentifier("met-when")
    }

    private func tile(_ item: MeetingPlace) -> some View {
        let on = place.map { MetSuggestions.same($0, item) } ?? false
        return Button { place = item } label: {
            VStack(spacing: 6) {
                MetPicture(place: item, disc: 38)
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(theme.accent, lineWidth: on ? 3 : 0).padding(-1.5) }
                Text(item.name).font(.lexend(14, on ? .semibold : .medium)).foregroundStyle(on ? theme.accent : theme.ink).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { place = item }
        .accessibilityIdentifier("met-tile-\(item.name)")
    }

    private var search: some View {
        HStack(spacing: 0) {
            Button { picking = .list } label: {
                HStack(spacing: 10) {
                    RefinedIcon(.search, size: 20)
                    Text(L10n.People.metSearchPlace).font(RefinedText.body)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(theme.ink.opacity(0.82))
                .padding(.horizontal, 18)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("met-search")
            RefinedRoundButton(icon: .map, label: L10n.Places.pickerMap, size: 40, iconSize: 20, identifier: "met-map") { picking = .map }
                .padding(.trailing, 6)
        }
        .modifier(MetField(radius: 26))
    }

    private func choose(_ choice: PlaceChoice) {
        picking = nil
        guard let next = model.metPlace(from: choice) else { return }
        place = next
        if !tiles.contains(where: { MetSuggestions.same($0, next) }) { tiles = Array(([next] + tiles).prefix(3)) }
    }
}

private struct MetField: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.background(field ?? theme.surfaceStrong, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
