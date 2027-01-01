// "Change it": the drawn person's hair or head covering, hair colour, skin, extras and background
// (docs/specs/drawn-pictures.md). Every tile shows the person with that one part changed.
//
// Web counterpart: frontend/src/lib/components/DrawnPersonEditor.tsx
import SwiftUI
import SocialHubKit

struct DrawnPersonEditor: View {
    @Environment(\.theme) private var theme
    @State var person: DrawnPerson
    let done: (DrawnPerson) -> Void
    @AccessibilityFocusState private var titleFocused: Bool

    private struct Tile: Identifiable { var id: String; var name: String; var person: DrawnPerson; var on: Bool; var choose: () -> Void }

    var body: some View {
        GeometryReader { space in
            let layout = DrawnLayout(width: space.size.width)
            ScrollView {
                VStack(spacing: 0) {
                    DrawnPictureTop(picture: .person(person), layout: layout, editor: true, inset: space.safeAreaInsets.top)
                    Text(L10n.Drawings.editTitle).font(.lexend(28, .bold, relativeTo: .title)).multilineTextAlignment(.center)
                        .padding(.horizontal, 20).padding(.top, 14)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocused).accessibilityIdentifier("drawn-editor-title")
                    if let art = DrawnArt.bundled { rows(art, layout).frame(maxWidth: layout.column) }
                    if layout == .phone { Spacer(minLength: 0) }
                    RefinedMainButton(title: L10n.Common.done, icon: .check, minWidth: 0, maxWidth: .infinity, height: 56, identifier: "drawn-done") { done(person) }
                        .frame(maxWidth: layout.column).padding(.horizontal, 20).padding(.vertical, 24)
                }
                .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(theme.page.ignoresSafeArea())
        .foregroundStyle(theme.ink)
        .onAppear { titleFocused = true }
        .accessibilityElement(children: .contain).accessibilityIdentifier("drawn-editor")
    }

    private func rows(_ art: DrawnArt, _ layout: DrawnLayout) -> some View {
        let rows = art.people.rows
        return VStack(alignment: .leading, spacing: 12) {
            row(L10n.Drawings.rowStyle) {
                tiles(layout, rows.style.map { id in
                    Tile(id: id, name: DrawnArt.styleName(id), person: changed { $0.style = id }, on: person.style == id) { person.style = id }
                })
            }
            row(L10n.Drawings.rowHair) { colours(rows.hair, chosen: person.hair, name: { id, _ in DrawnArt.hairName(id) }, hex: { art.colours.hair[$0] }) { person.hair = $0 } }
            row(L10n.Drawings.rowSkin) {
                colours(rows.skin, chosen: person.skin, name: { _, index in L10n.Drawings.skinTone(n: index + 1, total: rows.skin.count) }, hex: { art.colours.skin[$0] }) { person.skin = $0 }
            }
            row(L10n.Drawings.rowExtras) {
                tiles(layout, rows.extras.map { id in
                    Tile(id: id, name: DrawnArt.extraName(id), person: changed { $0.extras = [id] }, on: person.extras.contains(id)) {
                        if person.extras.contains(id) { person.extras.removeAll { $0 == id } } else { person.extras.append(id) }
                    }
                })
            }
            row(L10n.Drawings.rowBackground) { colours(rows.background, chosen: person.background, name: { id, _ in DrawnArt.backgroundName(id) }, hex: { art.colours.background[$0]?.plain }) { person.background = $0 } }
        }
        .padding(.top, 12)
    }

    private func changed(_ change: (inout DrawnPerson) -> Void) -> DrawnPerson {
        var copy = person
        change(&copy)
        return copy
    }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.lexend(15, .semibold)).padding(.horizontal, 24).accessibilityAddTraits(.isHeader)
            content().accessibilityElement(children: .contain).accessibilityLabel(title)
        }
    }

    /// One row that moves sideways on a phone; all of them where there is room.
    @ViewBuilder private func tiles(_ layout: DrawnLayout, _ all: [Tile]) -> some View {
        if layout == .phone {
            ScrollView(.horizontal) {
                HStack(spacing: 11) { ForEach(all) { tile($0).containerRelativeFrame(.horizontal) { width, _ in max(44, (width - 48 - 44) / 5.35) } } }
                    .padding(.horizontal, 24).padding(.vertical, 7)
            }
            .scrollIndicators(.hidden)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 11), count: 5), spacing: 11) { ForEach(all) { tile($0) } }
                .padding(.horizontal, 24).padding(.vertical, 7)
        }
    }

    private func tile(_ tile: Tile) -> some View {
        Button(action: tile.choose) {
            DrawnPictureFill(picture: .person(tile.person)).aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .drawnRing(tile.on, radius: 16, theme: theme)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(tile.name)
        .accessibilityAddTraits(tile.on ? .isSelected : [])
        .accessibilityIdentifier("drawn-part-\(tile.id)")
    }

    private func colours(_ ids: [String], chosen: String?, name: @escaping (String, Int) -> String, hex: @escaping (String) -> String?, choose: @escaping (String) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                if index > 0 { Spacer(minLength: 0) }
                Button { choose(id) } label: {
                    Circle().fill(DrawnShapes.colour(hex(id) ?? "#000000")).frame(width: 33, height: 33)
                        // The darkest and lightest stay visible on the page.
                        .overlay(Circle().strokeBorder(theme.ink.opacity(0.28), lineWidth: 1))
                        .drawnRing(chosen == id, radius: nil, theme: theme)
                        .padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(name(id, index))
                .accessibilityAddTraits(chosen == id ? .isSelected : [])
            }
        }
        .padding(.horizontal, 24)
    }
}
