// The one section heading: an accent-soft 36 pt circle with a stroke glyph and a bold 20 pt title
// (owner rule: every section heading has an icon). Used by the profile's About rows, the empty
// tab states and the Edit contact form. `large`: a 56 pt circle with a 30 pt glyph and a 28 pt
// title, for landing-style pages (Learn more; web `size="large"`).
//
// Web counterpart: frontend/src/lib/components/SectionHeader.tsx
import SwiftUI
import SocialHubKit

struct SectionHeader: View {
    @Environment(\.theme) private var theme
    /// A 24-box SVG stroke path (`ActionGlyph.home` and friends).
    let glyph: String
    let title: String
    var large = false

    var body: some View {
        HStack(spacing: large ? 14 : 10) {
            ActionGlyph(path: glyph, color: theme.accent, size: large ? 30 : 20)
                .frame(width: large ? 56 : 36, height: large ? 56 : 36)
                .background(Circle().fill(theme.accentSoft))
                .accessibilityHidden(true)
            Text(title)
                .font(.lexend(large ? 28 : 20, .bold))
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
