// What Home's page is laid out with: its columns, its grid and one part with its heading.
//
// Web counterparts: frontend/src/lib/components/HomeSection.tsx, frontend/src/lib/pages/HomePage.css
import SwiftUI
import SocialHubKit

/// One column on a phone and in the narrow list beside an open item, two on an iPad upright, three on a laptop.
struct HomeLook: Equatable {
    let columns: Int

    init(width: CGFloat) { columns = width >= 1080 ? 3 : width >= 660 ? 2 : 1 }

    var wide: Bool { columns > 1 }
    var gutter: CGFloat { columns == 3 ? 80 : columns == 2 ? 24 : 16 }
    var card: CGFloat { columns == 3 ? 320 : 290 }
    var tile: CGFloat { wide ? card : 190 }

    // The browns and the blue-green stay as they are in both themes, so the words on them are always light.
    static let onBrown = Color.hex(0xfff1e7)
    static let onBrownSoft = Color.hex(0xf0e0d4)
    static let peach = Color.hex(0xf6b18e)
    static let onPeach = Color.hex(0x2a1710)
    static let warm = [Color.hex(0x8a4a32), Color.hex(0x4d2d1c)]
    static let calm = [Color.hex(0x24505c), Color.hex(0x16303a)]
    static let deep = [Color.hex(0x6b3a28), Color.hex(0x3a2219)]
    static func shade(_ colours: [Color]) -> LinearGradient { LinearGradient(colors: colours, startPoint: .top, endPoint: .bottom) }
}

private struct HomeLookKey: EnvironmentKey { static let defaultValue = HomeLook(width: 390) }
private struct HomeNowKey: EnvironmentKey { static let defaultValue = Date() }
extension EnvironmentValues {
    var homeLook: HomeLook {
        get { self[HomeLookKey.self] }
        set { self[HomeLookKey.self] = newValue }
    }
    var homeNow: Date {
        get { self[HomeNowKey.self] }
        set { self[HomeNowKey.self] = newValue }
    }
}

/// A part with two cards takes two columns; the next part that fits fills the row.
struct HomeGrid: Layout {
    let columns: Int
    var gap: CGFloat = 20
    var rowGap: CGFloat

    struct Span: LayoutValueKey { static let defaultValue = 1 }

    private struct Place { var row: Int; var column: Int; var span: Int }

    private func places(_ subviews: Subviews) -> [Place] {
        var taken: [[Bool]] = []
        return subviews.map { view in
            let span = min(max(1, view[Span.self]), columns)
            var row = 0
            while true {
                if row == taken.count { taken.append(Array(repeating: false, count: columns)) }
                if let column = (0...(columns - span)).first(where: { start in !taken[row][start..<(start + span)].contains(true) }) {
                    for index in column..<(column + span) { taken[row][index] = true }
                    return Place(row: row, column: column, span: span)
                }
                row += 1
            }
        }
    }

    private func width(_ total: CGFloat, span: Int) -> CGFloat {
        let one = max(0, (total - gap * CGFloat(columns - 1)) / CGFloat(columns))
        return one * CGFloat(span) + gap * CGFloat(span - 1)
    }

    private func heights(_ places: [Place], _ subviews: Subviews, total: CGFloat) -> [CGFloat] {
        var heights = Array(repeating: CGFloat(0), count: (places.map(\.row).max() ?? -1) + 1)
        for (place, view) in zip(places, subviews) {
            let size = view.sizeThatFits(ProposedViewSize(width: width(total, span: place.span), height: nil))
            heights[place.row] = max(heights[place.row], size.height)
        }
        return heights
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 390, height: 0)).width
        let heights = heights(places(subviews), subviews, total: total)
        return CGSize(width: total, height: heights.reduce(0, +) + rowGap * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let places = places(subviews)
        let heights = heights(places, subviews, total: bounds.width)
        let tops = heights.indices.map { row in heights[..<row].reduce(0, +) + rowGap * CGFloat(row) }
        for (place, view) in zip(places, subviews) {
            let x = (width(bounds.width, span: 1) + gap) * CGFloat(place.column)
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + tops[place.row]), anchor: .topLeading,
                       proposal: ProposedViewSize(width: width(bounds.width, span: place.span), height: nil))
        }
    }
}

/// One part of Home: round icon, heading, and its cards across `span` of the page's columns.
struct HomeSection<Content: View>: View {
    @Environment(\.homeLook) private var look
    let icon: LucideIcon
    let title: String
    var span = 1
    /// Lines under each other.
    var rows = false
    /// Two beside each other on a phone.
    var pair = false
    var identifier = ""
    @ViewBuilder let content: () -> Content

    private var across: Int { min(max(1, span), look.columns) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RefinedSectionHeader(icon: icon, title: title)
            if rows {
                VStack(spacing: 8) { content() }
            } else {
                HomeGrid(columns: pair && !look.wide ? 2 : across, gap: look.wide ? 20 : 10, rowGap: look.wide ? 20 : 10) { content() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .layoutValue(key: HomeGrid.Span.self, value: across)
    }
}

/// Peach, or quiet beside the peach one.
struct HomeButton: View {
    enum Tone { case primary, soft, chosen, onPicture, onPictureSoft }
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let title: String
    var tone = Tone.primary
    var fills = false
    var name: String? = nil
    var identifier = ""
    let action: () -> Void

    private var colours: (ink: Color, ground: Color) {
        switch tone {
        case .primary: (theme.inverse, theme.accent)
        case .soft: (theme.ink, theme.accentSoft)
        case .chosen: (theme.accent, theme.accentSoft)
        case .onPicture: (HomeLook.onPeach, HomeLook.peach)
        case .onPictureSoft: (HomeLook.onBrown, Color.hex(0x4a2c20))
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                RefinedIcon(icon, size: 19, lineWidth: 2.2)
                Text(title).font(.lexend(15, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(colours.ink)
            .padding(.horizontal, fills ? 8 : 14)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 48)
            .background(colours.ground, in: Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(name ?? title)
        .accessibilityIdentifier(identifier)
    }
}
