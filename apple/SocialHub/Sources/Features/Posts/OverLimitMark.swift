// The part of a post a Buffer account would refuse, marked inside the text field while typing
// (owner, 23 Dec 2026), with "Bluesky (ada.example.org): 88 characters too many" under it.
// The mark is a tint plus a dotted underline, not colour alone, and the note is read out by
// VoiceOver as it changes. Counting is the core's (SocialHubKit TextOverflow).
//
// Usage: put `OverLimitBackdrop` behind the field in a ZStack with the field's font and padding
// (the field's own background clear), and `OverLimitNote` under it.
//
// Web counterparts: frontend/src/lib/components/OverLimitMark.tsx, OverLimitMark.css.
import SwiftUI
import SocialHubKit

struct OverLimitBackdrop: View {
    @Environment(\.theme) private var theme
    let text: String
    /// UTF-16 offset where the text is too long (a network's limit or the post's own).
    let from: Int?
    var font: Font = .lexend(16)
    var lineSpacing: CGFloat = 0

    var body: some View {
        if let from {
            Text(marked(from))
                .font(font)
                .lineSpacing(lineSpacing)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .accessibilityIdentifier("over-limit-mark")
        }
    }

    private func marked(_ from: Int) -> AttributedString {
        let parts = TextOverflow.split(text, at: from)
        var kept = AttributedString(parts.kept)
        kept.foregroundColor = .clear
        var over = AttributedString(parts.over)
        // The field draws the letters on top; the backdrop only draws the mark under them.
        over.foregroundColor = .clear
        over.backgroundColor = Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A).opacity(theme.isDark ? 0.28 : 0.16)
        over.underlineStyle = Text.LineStyle(pattern: .dot, color: Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A))
        return kept + over
    }
}

/// "Bluesky (ada.example.org): 88 characters too many".
struct OverLimitNote: View {
    @Environment(\.theme) private var theme
    let overflow: TextOverflow?

    var body: some View {
        if let overflow {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12))
                    .accessibilityHidden(true)
                Text(overflow.note).font(.lexend(12.8, .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.hex(theme.isDark ? 0xFF9C8F : 0xA52A2A))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("over-limit-note")
            .onChange(of: overflow.overBy) { _, _ in announce(overflow.note) }
            .onAppear { announce(overflow.note) }
        }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
