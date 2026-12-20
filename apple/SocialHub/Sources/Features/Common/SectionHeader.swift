// The one section heading: an accent-soft 36 pt circle with a stroke glyph and a bold 20 pt title
// (owner rule: every section heading has an icon). Used by the profile's About rows, the empty
// tab states and the Edit contact form.
//
// Web counterpart: frontend/src/lib/components/SectionHeader.tsx
import SwiftUI
import SocialHubKit

struct SectionHeader: View {
    @Environment(\.theme) private var theme
    /// A 24-box SVG stroke path (`ActionGlyph.home` and friends).
    let glyph: String
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            ActionGlyph(path: glyph, color: theme.accent, size: 20)
                .frame(width: 36, height: 36)
                .background(Circle().fill(theme.accentSoft))
                .accessibilityHidden(true)
            Text(title)
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
