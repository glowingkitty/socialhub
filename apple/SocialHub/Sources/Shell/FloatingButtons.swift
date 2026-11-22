// Floating controls above the bottom bar: map/list toggle (48pt) and search/filter (48pt) on
// the left, the 67pt add button on the right. They scale out (0.6, fade) when hidden.
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx (.view-fab, .filter-fab, .add-fab),
// AppShell.css, frontend/src/lib/components/FilterPanel.css (positions)
import SwiftUI
import SocialHubKit

struct FloatingButtons: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(AppModel.self) private var model
    let section: AppSection
    let visible: Bool
    var onAdd: () -> Void

    private var showsMapToggle: Bool { [.people, .posts, .events, .spaces].contains(section) }
    private var mapOn: Bool { model.mapMode.contains(section) }
    private var filterActive: Bool {
        !(model.searches[section] ?? "").trimmingCharacters(in: .whitespaces).isEmpty || (model.sorts[section] ?? .nearby) != .nearby
    }

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(spacing: 12) {
                if showsMapToggle {
                    Button {
                        animate(reduced, Motion.page(reduced:)) {
                            if mapOn { model.mapMode.remove(section) } else { model.mapMode.insert(section) }
                        }
                    } label: {
                        UtilityCircle { mapOn ? AnyView(ListGlyph()) : AnyView(MapGlyph()) }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(mapOn ? "Show list" : "Show map")
                    .accessibilityIdentifier("toggle-map")
                    .fabVisibility(visible && model.overlay != .filter)
                }
                Button {
                    animate(reduced, Motion.page(reduced:)) { model.overlay = model.overlay == .filter ? .none : .filter }
                } label: {
                    UtilityCircle { IconView(.filter, size: 28) }
                        .overlay(alignment: .topTrailing) {
                            if filterActive { Circle().fill(theme.accent).frame(width: 10, height: 10).offset(x: -4, y: 4) }
                        }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Search and filter")
                .accessibilityIdentifier("open-filter")
                .fabVisibility(visible)
            }
            .padding(.leading, 10)
            Spacer(minLength: 0)
            Button(action: onAdd) {
                Text("+")
                    .font(.lexendFixed(49.6, .regular))
                    .foregroundStyle(theme.inverse)
                    .offset(y: -2)
                    .frame(width: 67, height: 67)
                    .background(Circle().fill(theme.accent))
                    .shadow(color: theme.accent.opacity(0.26), radius: 9, x: 0, y: 5)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(addLabel)
            .accessibilityIdentifier("add-fab")
            .padding(.trailing, 12)
            .fabVisibility(visible)
        }
        .animation(Motion.small(reduced: reduced), value: visible)
    }

    private var addLabel: String {
        switch section {
        case .people: "Add a contact"
        case .posts: "Write a post"
        case .events: "Add event"
        case .spaces: "Add space"
        case .chats: "Start a chat"
        default: "Add"
        }
    }
}

private extension View {
    func fabVisibility(_ visible: Bool) -> some View {
        self.opacity(visible ? 1 : 0)
            .scaleEffect(visible ? 1 : 0.6)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }
}

/// Folded-map glyph (web inline SVG in AppShell.tsx `.map-icon`, 24×24, stroke 2.2).
struct MapGlyph: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width / 24
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            var path = Path()
            path.addLines([p(2.5, 5.5), p(8.5, 3), p(15.5, 5.5), p(21.5, 3), p(21.5, 18.5), p(15.5, 21), p(8.5, 18.5), p(2.5, 21)])
            path.closeSubpath()
            path.move(to: p(8.5, 3)); path.addLine(to: p(8.5, 18.5))
            path.move(to: p(15.5, 5.5)); path.addLine(to: p(15.5, 21))
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2.2 * s, lineJoin: .round))
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// List glyph with bullets (web `.list-icon`).
struct ListGlyph: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width / 24
            var lines = Path()
            for y in [6.0, 12.0, 18.0] {
                lines.move(to: CGPoint(x: 8.5 * s, y: y * s))
                lines.addLine(to: CGPoint(x: 20.5 * s, y: y * s))
                context.fill(Path(ellipseIn: CGRect(x: (4 - 1.3) * s, y: (y - 1.3) * s, width: 2.6 * s, height: 2.6 * s)), with: .foreground)
            }
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 2.2 * s, lineCap: .round))
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
