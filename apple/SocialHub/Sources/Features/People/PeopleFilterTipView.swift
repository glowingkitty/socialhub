// The one-time tip beside the round filter button (bottom left): "Tap here to find people who
// share your interests" (PeopleDiscoveryStore decides when). Dismissed with the button or by
// opening the filters. Web counterpart: frontend/src/lib/components/PeopleFilterTip.tsx and .css.
import SwiftUI
import SocialHubKit

struct PeopleFilterTipView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            TipArrow()
                .fill(theme.surfaceStrong)
                .overlay(TipArrow().stroke(theme.line, lineWidth: 1))
                .frame(width: 8, height: 14)
            VStack(alignment: .trailing, spacing: 6) {
                Text(L10n.People.filterTip)
                    .font(.lexend(14))
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: dismiss) {
                    Text(L10n.People.filterTipDismiss)
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("people-filter-tip-dismiss")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(theme.surfaceStrong))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .frame(maxWidth: 248)
        .fixedSize(horizontal: false, vertical: true)
        .transition(reduced ? .opacity : .opacity.combined(with: .move(edge: .leading)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("people-filter-tip")
    }

    /// A small left-pointing triangle joining the bubble to the button.
    private struct TipArrow: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            return path
        }
    }
}
