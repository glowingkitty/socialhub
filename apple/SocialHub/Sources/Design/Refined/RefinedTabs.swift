// The way back from an opened page, and the titles of its sections. `Breadcrumb` and `ProfileSections` draw
// these with the switch on; nothing else needs to call them.
//
// Web counterparts: frontend/src/lib/refined.css (`.back`, `.pane-close`), frontend/src/lib/components/
// ProfileSections.tsx and .css (refined), PaneClose.tsx
import SwiftUI
import SocialHubKit

/// A pill named after the section it goes to; beside the list a round close button.
struct RefinedBackPill: View {
    @Environment(\.theme) private var theme
    @Environment(\.inContextPane) private var beside
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if beside {
                RefinedIcon(.x, size: 22)
                    .foregroundStyle(theme.ink)
                    .frame(width: 44, height: 44)
                    .background(theme.surface, in: Circle())
            } else {
                HStack(spacing: 4) {
                    RefinedIcon(.chevronLeft, size: 22, lineWidth: 2.6)
                    Text(title).font(.lexend(15, .semibold)).lineLimit(1)
                }
                .foregroundStyle(theme.ink)
                .padding(.leading, 10)
                .padding(.trailing, 18)
                .frame(minHeight: 44)
                .background(theme.surface, in: Capsule())
            }
        }
        .buttonStyle(.pressableFlat)
    }
}

/// One section's title, with its icon above. `distance` is how far the open page is from this one: 0 is
/// open, 1 or more is closed. Between them the accent colour moves through the word with the swipe.
struct RefinedTabLabel: View {
    /// The space on both sides of the word.
    static let space: CGFloat = 24

    @Environment(\.theme) private var theme
    let title: String
    var icon: LucideIcon? = nil
    let distance: CGFloat
    @State private var width: CGFloat = 0

    private var shift: CGFloat { max(-1, min(1, distance)) * width }

    var body: some View {
        VStack(spacing: 5) {
            if let icon {
                RefinedIcon(icon, size: 24, lineWidth: 2.2)
                    .foregroundStyle(abs(distance) < 0.5 ? theme.accent : theme.ink)
            }
            Text(title)
                .foregroundStyle(theme.ink)
                .overlay {
                    Text(title)
                        .foregroundStyle(theme.accent)
                        .mask { Rectangle().offset(x: shift) }
                        .accessibilityHidden(true)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .font(RefinedText.choiceOn)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, Self.space)
        .frame(minHeight: icon == nil ? 46 : 70)
        .contentShape(Rectangle())
    }
}

/// The line under the open title. It is as long as the word and stretches a little on its way.
struct RefinedTabLine: View {
    @Environment(\.theme) private var theme
    let page: CGFloat
    let widths: [CGFloat]
    let centre: CGFloat

    private var length: CGFloat {
        guard !widths.isEmpty else { return 0 }
        let left = max(0, min(widths.count - 1, Int(page.rounded(.down))))
        let right = min(widths.count - 1, left + 1)
        let part = max(0, min(1, page - CGFloat(left)))
        let between = widths[left] + (widths[right] - widths[left]) * part
        return max(0, between - 2 * RefinedTabLabel.space + sin(.pi * part) * 40)
    }

    var body: some View {
        Capsule()
            .fill(theme.accent)
            .frame(width: length, height: 4)
            .offset(x: centre - length / 2)
            .accessibilityHidden(true)
    }
}
