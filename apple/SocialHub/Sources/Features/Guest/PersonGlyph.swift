// The generic "your profile" glyph shown when there is no profile photo: a head and shoulders
// silhouette drawn for SocialHub in code (original artwork, no external media). Same drawing as
// the web: circle cx 32 cy 24 r 11 plus the shoulders path in a 64×64 box.
//
// Web counterparts: frontend/src/lib/components/PersonIcon.tsx, AppShell.css (.profile-icon),
// ProfileHeader.css (.person-glyph), ShareProfile.css (.portrait-icon), PendingRequests.css
import SwiftUI
import SocialHubKit

struct PersonGlyphShape: Shape {
    private static let shoulders = SVGPath.parse("M12 54c1.8-10.6 10.2-17 20-17s18.2 6.4 20 17c.3 1.7-1 3-2.7 3H14.7c-1.7 0-3-1.3-2.7-3Z") // i18n-ignore

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 64
        let origin = CGPoint(x: rect.midX - 32 * scale, y: rect.midY - 32 * scale)
        func point(_ p: SVGPoint) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
        var path = Path()
        path.addEllipse(in: CGRect(x: origin.x + 21 * scale, y: origin.y + 13 * scale, width: 22 * scale, height: 22 * scale))
        for command in Self.shoulders {
            switch command {
            case .move(let p): path.move(to: point(p))
            case .line(let p): path.addLine(to: point(p))
            case .cubic(let c1, let c2, let p): path.addCurve(to: point(p), control1: point(c1), control2: point(c2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

/// The glyph in a round accent-soft badge. `inset` is the web's margin-top share that moves the
/// silhouette down so the shoulders meet the circle's edge (14% in the header, 18% in portraits).
struct PersonGlyphCircle: View {
    @Environment(\.theme) private var theme
    var size: CGFloat
    var ring: CGFloat = 0
    var scale: CGFloat = 0.72
    var inset: CGFloat = 0.14

    var body: some View {
        Circle()
            .fill(theme.accentSoft)
            .overlay {
                PersonGlyphShape()
                    .fill(theme.accent)
                    .frame(width: size * scale, height: size * scale)
                    .offset(y: size * inset / 2)
            }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(theme.surface, lineWidth: ring).opacity(ring > 0 ? 1 : 0))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A person's round photo or generated avatar; the glyph without a person, or for your own
/// profile before this device has an identity (banners, own profile).
struct PersonPhotoOrGlyph: View {
    let person: Person?
    var size: CGFloat
    var ring: CGFloat = 0

    var body: some View {
        if let person, !person.avatar.isEmpty || GeneratedAvatars.shows(person.id) {
            PersonPhoto(person: person, size: size, ring: ring)
        } else {
            PersonGlyphCircle(size: size, ring: ring, scale: 0.74, inset: 0)
        }
    }
}
