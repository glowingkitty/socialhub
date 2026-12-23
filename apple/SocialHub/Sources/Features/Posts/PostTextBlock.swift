// The text of a post card: whole lines only, never an inner scroll view. A long text is cut after
// `PostTextBlock.collapsedLines` lines with "…" and a "Show more" button that grows the card to
// the full text ("Show less" folds it again). The post detail page shows the full text.
//
// Web counterpart: frontend/src/lib/components/PostCard.tsx (`post-text`, `post-text-toggle`).
import SwiftUI
import SocialHubKit

struct PostTextBlock: View {
    /// Shared by web (`POST_TEXT_LINES` in PostCard.tsx) and the Apple apps.
    static let collapsedLines = 6

    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let id: String
    let text: AttributedString
    var showsAll = false

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0

    /// The text needs the button only when six lines are not enough (measured, so Dynamic Type
    /// and narrow widths decide, not the character count).
    private var needsToggle: Bool { !showsAll && collapsedHeight > 0 && fullHeight > collapsedHeight + 1 }
    private var open: Bool { showsAll || expanded }

    private func body(_ lines: Int?) -> some View {
        Text(text)
            .font(.lexend(DesignTokens.fontBody, .medium))
            .lineSpacing(metrics.wide ? 6 : 0)
            .foregroundStyle(theme.ink)
            .lineLimit(lines)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            body(open ? nil : Self.collapsedLines)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !open { collapsedHeight = $0 } }
                // The full text, measured but never shown or read.
                .background(alignment: .top) {
                    body(nil).fixedSize(horizontal: false, vertical: true)
                        .hidden().accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                }
                .frame(height: needsToggle ? (open ? fullHeight : collapsedHeight) : nil, alignment: .top)
                .clipped()
                .accessibilityIdentifier("post-text-\(id)")
            if needsToggle {
                Button {
                    withAnimation(reduced ? nil : .easeInOut(duration: 0.25)) { expanded.toggle() }
                } label: {
                    Text(open ? L10n.Posts.showLessText : L10n.Posts.showMoreText)
                        .font(.lexend(14, .semibold))
                        .foregroundStyle(theme.muted)
                        .frame(minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("post-text-toggle-\(id)")
            }
        }
    }
}
