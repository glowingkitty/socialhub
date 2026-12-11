// The subtle "verified profile" badge: a seal with a check (original shape, drawn in SwiftUI),
// next to the name where the private photo is shown (yourself and people you've met), never on
// public profiles.
//
// Web counterparts: frontend/src/lib/components/VerifiedBadge.tsx, VerifiedBadge.css
import SwiftUI
import SocialHubKit

struct VerifiedBadgeView: View {
    @Environment(\.theme) private var theme
    var at: Date? = nil
    var size: CGFloat = 20

    var body: some View {
        VerifiedMarkView(size: size)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("verified-badge")
        .help(label)
    }

    private var label: String {
        at.map { L10n.Verification.badgeConfirmedOn(date: L10nFormat.date($0, style: .long)) } ?? L10n.Verification.badge
    }
}

/// The check mark itself (also on the "Verify your profile" card; web `VerifiedMark`).
struct VerifiedMarkView: View {
    @Environment(\.theme) private var theme
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            SealShape().fill(theme.accent)
            CheckShape().stroke(theme.inverse, style: StrokeStyle(lineWidth: size * 0.095, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// A 12-point seal (the web SVG path, in a 20×20 box).
private struct SealShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let outer = rect.width / 2 * 0.95, inner = outer * 0.84
        var p = Path()
        for i in 0..<24 {
            let r = i.isMultiple(of: 2) ? outer : inner
            let a = Double(i) * .pi / 12 - .pi / 2
            let point = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }
}

private struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 20
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 6.2 * s, y: rect.minY + 10.3 * s))
        p.addLine(to: CGPoint(x: rect.minX + 8.7 * s, y: rect.minY + 12.8 * s))
        p.addLine(to: CGPoint(x: rect.minX + 13.8 * s, y: rect.minY + 7.5 * s))
        return p
    }
}
