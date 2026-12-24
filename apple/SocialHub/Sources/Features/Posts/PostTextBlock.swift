// The text of a post card: always the whole text (owner, 24 Dec 2026). Never a scroll view, a line
// limit or a "Show more" inside a card.
//
// Web counterpart: frontend/src/lib/components/PostCard.tsx (`post-text`).
import SwiftUI
import SocialHubKit

struct PostTextBlock: View {
    @Environment(\.theme) private var theme
    @Environment(\.shellMetrics) private var metrics
    let id: String
    let text: AttributedString

    var body: some View {
        Text(text)
            .font(.lexend(DesignTokens.fontBody, .medium))
            .lineSpacing(metrics.wide ? 6 : 0)
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("post-text-\(id)")
    }
}
